package build

import (
	"context"
	"fmt"
	"io"

	"github.com/e2b-dev/infra/packages/shared/pkg/storage"
	"github.com/e2b-dev/infra/packages/shared/pkg/storage/compress"
	"github.com/e2b-dev/infra/packages/shared/pkg/storage/header"
)

// compressedSeekable wraps a raw storage object and decompresses reads using
// a frame table from the header. Implements storage.SeekableReader.
type compressedSeekable struct {
	raw    storage.Seekable
	reader compress.SeekableReader
	size   int64
}

func newCompressedSeekable(raw storage.Seekable, ft *header.FrameTable) (*compressedSeekable, error) {
	rawSize, err := raw.Size(context.Background())
	if err != nil {
		return nil, fmt.Errorf("get raw size: %w", err)
	}

	ra := &storageReaderAt{raw: raw}
	sr := io.NewSectionReader(ra, 0, rawSize)

	reader, err := compress.NewReaderFromFrames(sr, ft.ToFrameInfo())
	if err != nil {
		return nil, fmt.Errorf("create frame reader: %w", err)
	}

	return &compressedSeekable{raw: raw, reader: reader, size: int64(ft.UncompressedSize)}, nil
}

func (c *compressedSeekable) ReadAt(_ context.Context, buf []byte, off int64) (int, error) {
	return c.reader.ReadAt(buf, off)
}

func (c *compressedSeekable) Size(_ context.Context) (int64, error) {
	return c.size, nil
}

// storageReaderAt adapts storage.Seekable (ctx-based) to io.ReaderAt.
type storageReaderAt struct {
	raw storage.Seekable
}

func (s *storageReaderAt) ReadAt(p []byte, off int64) (int, error) {
	return s.raw.ReadAt(context.Background(), p, off)
}
