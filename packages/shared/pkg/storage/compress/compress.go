package compress

import (
	"context"
	"errors"
	"fmt"
	"io"

	seekable "github.com/SaveTheRbtz/zstd-seekable-format-go/pkg"
	"github.com/klauspost/compress/zstd"
)

type SeekableReader interface {
	ReadAt(p []byte, off int64) (n int, err error)
	Seek(offset int64, whence int) (int64, error)
}

// FrameInfo describes one compressed frame's location in the output.
type FrameInfo struct {
	Index            uint32 // frame index (= uncompressed_offset / FrameSize)
	CompressedOffset uint64
	CompressedSize   uint32
	UncompressedSize uint32
}

// Compress writes compressed frames + seek table + footer to dst (standalone file).
func Compress(ctx context.Context, src io.Reader, dst io.Writer, cfg *Config) error {
	_, err := compressImpl(ctx, src, dst, cfg, true)
	return err
}

// CompressData writes only compressed frames to dst (no seek table or footer).
// Returns the frame table so the caller can store it externally (e.g. in a header).
func CompressData(ctx context.Context, src io.Reader, dst io.Writer, cfg *Config) ([]FrameInfo, error) {
	return compressImpl(ctx, src, dst, cfg, false)
}

func compressImpl(ctx context.Context, src io.Reader, dst io.Writer, cfg *Config, writeFooter bool) ([]FrameInfo, error) {
	if cfg == nil {
		return nil, fmt.Errorf("compress: config is nil")
	}

	codec, err := newZstdCodec(cfg)
	if err != nil {
		return nil, err
	}

	frameSrc := func() ([]byte, error) {
		select {
		case <-ctx.Done():
			return nil, ctx.Err()
		default:
		}

		buf := make([]byte, FrameSize)
		n, err := io.ReadFull(src, buf)
		if n == 0 {
			if errors.Is(err, io.EOF) || errors.Is(err, io.ErrUnexpectedEOF) {
				return nil, nil
			}
			return nil, err
		}
		if err != nil && !errors.Is(err, io.ErrUnexpectedEOF) {
			return nil, err
		}
		return buf[:n], nil
	}

	entries, err := writeFrames(dst, codec, frameSrc, cfg.concurrency())
	if err != nil {
		return nil, err
	}

	if writeFooter {
		if err := writeSeekFooter(dst, entries, codec.ID()); err != nil {
			return nil, err
		}
	}

	frames := make([]FrameInfo, len(entries))
	for i, e := range entries {
		frames[i] = FrameInfo{
			Index:            uint32(i),
			CompressedOffset: e.compOff,
			CompressedSize:   uint32(e.compSize),
			UncompressedSize: uint32(e.uncompSz),
		}
	}
	return frames, nil
}

// NewSeekableReader auto-detects the seekable compression format.
func NewSeekableReader(src io.ReadSeeker) (SeekableReader, error) {
	if r, err := openSeekable(src); err == nil {
		return r, nil
	}

	if _, err := src.Seek(0, io.SeekStart); err != nil {
		return nil, err
	}
	dec, err := zstd.NewReader(nil)
	if err != nil {
		return nil, err
	}
	r, err := seekable.NewReader(src, dec)
	if err != nil {
		dec.Close()
		return nil, err
	}
	return r, nil
}

// NewReaderFromFrames creates a SeekableReader using an externally-provided
// frame table (e.g. from the build header) instead of reading it from the
// data file footer. The src should be the raw compressed frames only.
func NewReaderFromFrames(src io.ReadSeeker, frames []FrameInfo) (SeekableReader, error) {
	codec, err := newZstdCodec(DefaultConfig())
	if err != nil {
		return nil, err
	}

	entries := make([]entry, len(frames))
	for i, f := range frames {
		entries[i] = entry{
			compOff:   f.CompressedOffset,
			compSize:  uint64(f.CompressedSize),
			uncompOff: uint64(f.Index) * uint64(FrameSize),
			uncompSz:  uint64(f.UncompressedSize),
		}
	}

	return &seekableReader{
		src:     src,
		codec:   codec,
		entries: entries,
		size:    -1, // size not used when created from external frames
	}, nil
}

const zstdCodecID byte = 1

type zstdCodec struct {
	enc *zstd.Encoder
	dec *zstd.Decoder
}

func newZstdCodec(cfg *Config) (*zstdCodec, error) {
	enc, err := zstd.NewWriter(nil, zstd.WithEncoderLevel(zstd.EncoderLevelFromZstd(cfg.level())))
	if err != nil {
		return nil, err
	}
	dec, err := zstd.NewReader(nil)
	if err != nil {
		enc.Close()
		return nil, err
	}
	return &zstdCodec{enc: enc, dec: dec}, nil
}

func (c *zstdCodec) ID() byte { return zstdCodecID }

func (c *zstdCodec) CompressBlock(src []byte) ([]byte, error) {
	return c.enc.EncodeAll(src, make([]byte, 0, len(src))), nil
}

func (c *zstdCodec) DecompressBlock(src []byte, uncompressedSize int) ([]byte, error) {
	return c.dec.DecodeAll(src, make([]byte, 0, uncompressedSize))
}
