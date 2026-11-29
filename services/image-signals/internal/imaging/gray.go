package imaging

import (
	"image"
	"image/color"
)

func Grayscale(img image.Image) *image.Gray {
	b := img.Bounds()
	w, h := b.Dx(), b.Dy()
	out := image.NewGray(image.Rect(0, 0, w, h))
	switch src := img.(type) {
	case *image.Gray:
		for y := 0; y < h; y++ {
			copy(out.Pix[y*out.Stride:y*out.Stride+w], src.Pix[src.PixOffset(b.Min.X, b.Min.Y+y):])
		}
	case *image.YCbCr:
		for y := 0; y < h; y++ {
			copy(out.Pix[y*out.Stride:y*out.Stride+w], src.Y[src.YOffset(b.Min.X, b.Min.Y+y):])
		}
	case *image.NYCbCrA:
		for y := 0; y < h; y++ {
			row := out.Pix[y*out.Stride : y*out.Stride+w]
			for x := range row {
				luma := uint32(src.Y[src.YOffset(b.Min.X+x, b.Min.Y+y)])
				row[x] = overWhite(luma, uint32(src.A[src.AOffset(b.Min.X+x, b.Min.Y+y)]))
			}
		}
	case *image.RGBA:
		for y := 0; y < h; y++ {
			p := src.Pix[src.PixOffset(b.Min.X, b.Min.Y+y):]
			row := out.Pix[y*out.Stride : y*out.Stride+w]
			for x := range row {
				r, g, bl, a := uint32(p[4*x]), uint32(p[4*x+1]), uint32(p[4*x+2]), uint32(p[4*x+3])
				white := 255 - a
				row[x] = luma8(r+white, g+white, bl+white)
			}
		}
	case *image.NRGBA:
		for y := 0; y < h; y++ {
			p := src.Pix[src.PixOffset(b.Min.X, b.Min.Y+y):]
			row := out.Pix[y*out.Stride : y*out.Stride+w]
			for x := range row {
				r, g, bl, a := uint32(p[4*x]), uint32(p[4*x+1]), uint32(p[4*x+2]), uint32(p[4*x+3])
				row[x] = overWhite(uint32(luma8(r, g, bl)), a)
			}
		}
	case *image.Paletted:
		lut := make([]uint8, len(src.Palette))
		for i, c := range src.Palette {
			lut[i] = composite(c)
		}
		for y := 0; y < h; y++ {
			p := src.Pix[src.PixOffset(b.Min.X, b.Min.Y+y):]
			row := out.Pix[y*out.Stride : y*out.Stride+w]
			for x := range row {
				if int(p[x]) < len(lut) {
					row[x] = lut[p[x]]
				} else {
					row[x] = 255
				}
			}
		}
	default:
		for y := 0; y < h; y++ {
			row := out.Pix[y*out.Stride : y*out.Stride+w]
			for x := range row {
				row[x] = composite(img.At(b.Min.X+x, b.Min.Y+y))
			}
		}
	}
	return out
}

func composite(c color.Color) uint8 {
	r, g, b, a := c.RGBA()
	white := 0xffff - a
	return uint8((19595*(r+white) + 38470*(g+white) + 7471*(b+white) + 1<<15) >> 24)
}

func luma8(r, g, b uint32) uint8 {
	return uint8((19595*r + 38470*g + 7471*b + 1<<15) >> 16)
}

func overWhite(v, a uint32) uint8 {
	return uint8((v*a + 255*(255-a) + 127) / 255)
}
