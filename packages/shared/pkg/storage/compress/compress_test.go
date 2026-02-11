package compress

import (
	"bytes"
	"context"
	"crypto/rand"
	"io"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestFrameSizeMatchesHugepage(t *testing.T) {
	assert.Equal(t, 2*1024*1024, FrameSize)
	assert.Equal(t, FrameSize, MaxFrameData)
}

func TestCompressRoundtrip(t *testing.T) {
	// 10 MB of mixed data: ~60% zeros (sparse VM pages), ~40% random (code/data).
	const size = 10 * 1024 * 1024
	data := make([]byte, size)
	rand.Read(data[0 : size*4/10]) // first 4MB random
	// rest is zeros

	var compressed bytes.Buffer
	cfg := DefaultConfig()
	err := Compress(context.Background(), bytes.NewReader(data), &compressed, cfg)
	require.NoError(t, err)

	compSize := compressed.Len()
	ratio := float64(size) / float64(compSize)
	t.Logf("compressed %d → %d bytes (%.1f:1)", size, compSize, ratio)

	// Verify decompression roundtrip.
	reader, err := NewSeekableReader(bytes.NewReader(compressed.Bytes()))
	require.NoError(t, err)

	// Full read.
	got := make([]byte, size)
	n, err := reader.ReadAt(got, 0)
	require.NoError(t, err)
	assert.Equal(t, size, n)
	assert.Equal(t, data, got)

	// Seek to get uncompressed size.
	uncompSize, err := reader.Seek(0, io.SeekEnd)
	require.NoError(t, err)
	assert.Equal(t, int64(size), uncompSize)

	// Random access into the middle (frame boundary crossing).
	mid := make([]byte, 4096)
	n, err = reader.ReadAt(mid, FrameSize+1024)
	require.NoError(t, err)
	assert.Equal(t, 4096, n)
	assert.Equal(t, data[FrameSize+1024:FrameSize+1024+4096], mid)
}

func TestCompressRatio(t *testing.T) {
	tests := []struct {
		name     string
		gen      func([]byte)
		minRatio float64
	}{
		{"zeros", func(b []byte) {}, 100.0},          // pure zeros
		{"random", func(b []byte) { rand.Read(b) }, 0.9}, // incompressible
		{"vm-like", func(b []byte) {
			// Simulate VM memory: ~80% zeros, ~20% random data scattered
			for i := 0; i < len(b)/5; i++ {
				off := i * 5
				rand.Read(b[off : off+1])
			}
		}, 2.0},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			const size = 8 * 1024 * 1024
			data := make([]byte, size)
			tt.gen(data)

			var compressed bytes.Buffer
			err := Compress(context.Background(), bytes.NewReader(data), &compressed, DefaultConfig())
			require.NoError(t, err)

			ratio := float64(size) / float64(compressed.Len())
			t.Logf("%s: %d → %d bytes (%.1f:1)", tt.name, size, compressed.Len(), ratio)
			assert.GreaterOrEqual(t, ratio, tt.minRatio)
		})
	}
}
