package imaging

import (
	"bytes"
	"errors"
	"fmt"
	"image"
	"image/gif"
	"image/jpeg"
	"image/png"

	"golang.org/x/image/webp"
)

const (
	MaxSide   = 10000
	MaxPixels = 40_000_000
)

var (
	ErrUnsupported = errors.New("unsupported image type")
	ErrTooLarge    = errors.New("image too large")
	ErrInvalid     = errors.New("invalid image")
)

type Kind string

const (
	JPEG Kind = "jpeg"
	PNG  Kind = "png"
	GIF  Kind = "gif"
	WebP Kind = "webp"
)

func Detect(data []byte) Kind {
	switch {
	case len(data) >= 3 && data[0] == 0xFF && data[1] == 0xD8 && data[2] == 0xFF:
		return JPEG
	case bytes.HasPrefix(data, []byte("\x89PNG\r\n\x1a\n")):
		return PNG
	case bytes.HasPrefix(data, []byte("GIF87a")) || bytes.HasPrefix(data, []byte("GIF89a")):
		return GIF
	case len(data) >= 12 && string(data[:4]) == "RIFF" && string(data[8:12]) == "WEBP":
		return WebP
	}
	return ""
}

func Decode(data []byte) (img image.Image, kind Kind, err error) {
	defer func() {
		if r := recover(); r != nil {
			img, err = nil, fmt.Errorf("%w: decoder panic", ErrInvalid)
		}
	}()
	kind = Detect(data)
	if kind == "" {
		return nil, "", ErrUnsupported
	}
	if kind == WebP {
		if data, err = firstWebPFrame(data); err != nil {
			return nil, kind, err
		}
	}
	decodeConfig, decode := codec(kind)
	cfg, err := decodeConfig(bytes.NewReader(data))
	if err != nil {
		return nil, kind, fmt.Errorf("%w: %v", ErrInvalid, err)
	}
	if err := checkSize(cfg.Width, cfg.Height); err != nil {
		return nil, kind, err
	}
	img, err = decode(bytes.NewReader(data))
	if err != nil {
		return nil, kind, fmt.Errorf("%w: %v", ErrInvalid, err)
	}
	b := img.Bounds()
	if b.Empty() {
		return nil, kind, fmt.Errorf("%w: empty image", ErrInvalid)
	}
	if err := checkSize(b.Dx(), b.Dy()); err != nil {
		return nil, kind, err
	}
	return img, kind, nil
}

type configFunc func(r *bytes.Reader) (image.Config, error)

type decodeFunc func(r *bytes.Reader) (image.Image, error)

func codec(kind Kind) (configFunc, decodeFunc) {
	switch kind {
	case JPEG:
		return func(r *bytes.Reader) (image.Config, error) { return jpeg.DecodeConfig(r) },
			func(r *bytes.Reader) (image.Image, error) { return jpeg.Decode(r) }
	case PNG:
		return func(r *bytes.Reader) (image.Config, error) { return png.DecodeConfig(r) },
			func(r *bytes.Reader) (image.Image, error) { return png.Decode(r) }
	case GIF:
		return func(r *bytes.Reader) (image.Config, error) { return gif.DecodeConfig(r) },
			func(r *bytes.Reader) (image.Image, error) { return gif.Decode(r) }
	}
	return func(r *bytes.Reader) (image.Config, error) { return webp.DecodeConfig(r) },
		func(r *bytes.Reader) (image.Image, error) { return webp.Decode(r) }
}

func checkSize(w, h int) error {
	switch {
	case w < 1 || h < 1:
		return fmt.Errorf("%w: zero dimension", ErrInvalid)
	case w > MaxSide || h > MaxSide || w*h > MaxPixels:
		return fmt.Errorf("%w: %dx%d", ErrTooLarge, w, h)
	}
	return nil
}
