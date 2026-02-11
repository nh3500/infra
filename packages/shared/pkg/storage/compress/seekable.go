package compress

import (
	"encoding/binary"
	"fmt"
	"io"
	"runtime"
	"sort"
	"sync"
)

// Seekable format:
//
//	[frame0][frame1]...[frameN][seek_table][footer]
//
// seek_table: N × 32 bytes (compressed_offset, compressed_size, uncompressed_offset, uncompressed_size — all uint64)
// footer: 13 bytes (num_frames uint32, codec_id uint8, magic [4]byte, reserved uint32)

var seekMagic = [4]byte{'E', '2', 'B', 'S'}

const (
	entrySize  = 32 // 8+8+8+8
	footerSize = 13 // 4+1+4+4
)

type entry struct {
	compOff   uint64
	compSize  uint64
	uncompOff uint64
	uncompSz  uint64
}

// writeFrames compresses frames in parallel and writes them in order.
// Returns the frame entries (seek table). Does NOT write the footer.
func writeFrames(dst io.Writer, codec *zstdCodec, frameSrc func() ([]byte, error), concurrency int) ([]entry, error) {
	if concurrency <= 0 {
		concurrency = runtime.NumCPU()
	}

	type slot struct {
		uncompSz   int
		compressed []byte
		ready      bool
	}

	var (
		mu       sync.Mutex
		cond     = sync.NewCond(&mu)
		slots    []slot
		nSlots   int
		readDone bool
		firstErr error
	)

	sem := make(chan struct{}, concurrency)

	go func() {
		defer func() {
			mu.Lock()
			readDone = true
			cond.Broadcast()
			mu.Unlock()
		}()

		for i := 0; ; i++ {
			frame, err := frameSrc()
			if err != nil {
				mu.Lock()
				if firstErr == nil {
					firstErr = fmt.Errorf("read frame: %w", err)
				}
				mu.Unlock()
				return
			}
			if frame == nil {
				return
			}

			idx := i
			mu.Lock()
			slots = append(slots, slot{uncompSz: len(frame)})
			nSlots = i + 1
			mu.Unlock()

			sem <- struct{}{}
			go func() {
				defer func() { <-sem }()
				c, err := codec.CompressBlock(frame)
				mu.Lock()
				if err != nil && firstErr == nil {
					firstErr = fmt.Errorf("compress frame %d: %w", idx, err)
				} else {
					slots[idx].compressed = c
				}
				slots[idx].ready = true
				cond.Broadcast()
				mu.Unlock()
			}()
		}
	}()

	var entries []entry
	var compOff, uncompOff uint64
	next := 0

	for {
		mu.Lock()
		for {
			if firstErr != nil {
				err := firstErr
				mu.Unlock()
				return nil, err
			}
			if next < nSlots && slots[next].ready {
				break
			}
			if readDone && next >= nSlots {
				mu.Unlock()
				return entries, nil
			}
			cond.Wait()
		}
		s := slots[next]
		slots[next].compressed = nil // free early
		mu.Unlock()

		n, err := dst.Write(s.compressed)
		if err != nil {
			return nil, fmt.Errorf("write frame %d: %w", next, err)
		}

		entries = append(entries, entry{
			compOff:   compOff,
			compSize:  uint64(n),
			uncompOff: uncompOff,
			uncompSz:  uint64(s.uncompSz),
		})
		compOff += uint64(n)
		uncompOff += uint64(s.uncompSz)
		next++
	}
}

func writeSeekFooter(dst io.Writer, entries []entry, codecID byte) error {
	for _, e := range entries {
		for _, v := range []any{e.compOff, e.compSize, e.uncompOff, e.uncompSz} {
			if err := binary.Write(dst, binary.LittleEndian, v); err != nil {
				return err
			}
		}
	}
	for _, v := range []any{uint32(len(entries)), codecID} {
		if err := binary.Write(dst, binary.LittleEndian, v); err != nil {
			return err
		}
	}
	if _, err := dst.Write(seekMagic[:]); err != nil {
		return err
	}
	return binary.Write(dst, binary.LittleEndian, uint32(0))
}

type seekableReader struct {
	src     io.ReadSeeker
	codec   *zstdCodec
	entries []entry
	size    int64
}

func openSeekable(src io.ReadSeeker) (*seekableReader, error) {
	if _, err := src.Seek(-footerSize, io.SeekEnd); err != nil {
		return nil, fmt.Errorf("seek footer: %w", err)
	}
	var foot [footerSize]byte
	if _, err := io.ReadFull(src, foot[:]); err != nil {
		return nil, fmt.Errorf("read footer: %w", err)
	}

	nFrames := binary.LittleEndian.Uint32(foot[0:4])
	codecID := foot[4]
	magic := [4]byte(foot[5:9])
	if magic != seekMagic {
		return nil, fmt.Errorf("unrecognized seekable format (magic %x)", magic)
	}
	if codecID != zstdCodecID {
		return nil, fmt.Errorf("unknown codec %d", codecID)
	}

	codec, err := newZstdCodec(DefaultConfig())
	if err != nil {
		return nil, err
	}

	if nFrames == 0 {
		return &seekableReader{src: src, codec: codec}, nil
	}

	tableBytes := int64(nFrames) * entrySize
	if _, err := src.Seek(-footerSize-tableBytes, io.SeekEnd); err != nil {
		return nil, fmt.Errorf("seek table: %w", err)
	}

	entries := make([]entry, nFrames)
	for i := range entries {
		e := &entries[i]
		if err := binary.Read(src, binary.LittleEndian, &e.compOff); err != nil {
			return nil, err
		}
		if err := binary.Read(src, binary.LittleEndian, &e.compSize); err != nil {
			return nil, err
		}
		if err := binary.Read(src, binary.LittleEndian, &e.uncompOff); err != nil {
			return nil, err
		}
		if err := binary.Read(src, binary.LittleEndian, &e.uncompSz); err != nil {
			return nil, err
		}
	}

	last := entries[len(entries)-1]
	size := int64(last.uncompOff) + int64(last.uncompSz)

	return &seekableReader{src: src, codec: codec, entries: entries, size: size}, nil
}

func (r *seekableReader) Seek(offset int64, whence int) (int64, error) {
	switch whence {
	case io.SeekEnd:
		return r.size + offset, nil
	case io.SeekStart:
		return offset, nil
	default:
		return 0, fmt.Errorf("unsupported whence %d", whence)
	}
}

func (r *seekableReader) ReadAt(p []byte, off int64) (int, error) {
	if off >= r.size {
		return 0, io.EOF
	}

	n := 0
	for n < len(p) && off < r.size {
		idx := sort.Search(len(r.entries), func(i int) bool {
			e := r.entries[i]
			return int64(e.uncompOff)+int64(e.uncompSz) > off
		})
		if idx >= len(r.entries) {
			return n, io.EOF
		}

		e := r.entries[idx]
		data, err := r.decompress(e)
		if err != nil {
			return n, fmt.Errorf("frame %d: %w", idx, err)
		}

		skip := off - int64(e.uncompOff)
		copied := copy(p[n:], data[skip:])
		n += copied
		off += int64(copied)
	}

	if n < len(p) {
		return n, io.EOF
	}
	return n, nil
}

func (r *seekableReader) decompress(e entry) ([]byte, error) {
	if _, err := r.src.Seek(int64(e.compOff), io.SeekStart); err != nil {
		return nil, err
	}
	buf := make([]byte, e.compSize)
	if _, err := io.ReadFull(r.src, buf); err != nil {
		return nil, err
	}
	if e.compSize == e.uncompSz {
		return buf, nil // stored uncompressed
	}
	return r.codec.DecompressBlock(buf, int(e.uncompSz))
}
