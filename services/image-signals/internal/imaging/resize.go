package imaging

import (
	"fmt"
	"image"
	"math"
)

const (
	OCRMaxSide      = 2500
	OCRUpscaleBelow = 1000
	meanScale       = 64
)

func AreaResize(src *image.Gray, w, h int) *image.Gray {
	means := blockMeans(src, w, h)
	out := image.NewGray(image.Rect(0, 0, w, h))
	for y := 0; y < h; y++ {
		row := out.Pix[y*out.Stride : y*out.Stride+w]
		for x := range row {
			row[x] = uint8((means[y*w+x] + meanScale/2) / meanScale)
		}
	}
	return out
}

func blockMeans(src *image.Gray, w, h int) []uint32 {
	b := src.Bounds()
	sw, sh := b.Dx(), b.Dy()
	xs := spans(sw, w)
	ys := spans(sh, h)
	means := make([]uint32, w*h)
	for y := 0; y < h; y++ {
		y0, y1 := ys[y], ys[y+1]
		if y1 <= y0 {
			y1 = y0 + 1
		}
		for x := 0; x < w; x++ {
			x0, x1 := xs[x], xs[x+1]
			if x1 <= x0 {
				x1 = x0 + 1
			}
			var sum uint64
			for sy := y0; sy < y1; sy++ {
				row := src.Pix[src.PixOffset(b.Min.X+x0, b.Min.Y+sy):]
				for _, v := range row[:x1-x0] {
					sum += uint64(v)
				}
			}
			n := uint64((x1 - x0) * (y1 - y0))
			means[y*w+x] = uint32((sum*meanScale + n/2) / n)
		}
	}
	return means
}

func spans(from, to int) []int {
	edges := make([]int, to+1)
	for i := range edges {
		edges[i] = min(i*from/to, from-1)
	}
	edges[to] = from
	return edges
}

func Bilinear(src *image.Gray, w, h int) *image.Gray {
	b := src.Bounds()
	sw, sh := b.Dx(), b.Dy()
	out := image.NewGray(image.Rect(0, 0, w, h))
	sx := float64(sw) / float64(w)
	sy := float64(sh) / float64(h)
	at := func(x, y int) float64 {
		return float64(src.Pix[src.PixOffset(b.Min.X+x, b.Min.Y+y)])
	}
	for y := 0; y < h; y++ {
		fy := math.Max((float64(y)+0.5)*sy-0.5, 0)
		y0 := min(int(fy), sh-1)
		y1 := min(y0+1, sh-1)
		dy := fy - float64(y0)
		row := out.Pix[y*out.Stride : y*out.Stride+w]
		for x := range row {
			fx := math.Max((float64(x)+0.5)*sx-0.5, 0)
			x0 := min(int(fx), sw-1)
			x1 := min(x0+1, sw-1)
			dx := fx - float64(x0)
			top := at(x0, y0)*(1-dx) + at(x1, y0)*dx
			bottom := at(x0, y1)*(1-dx) + at(x1, y1)*dx
			row[x] = uint8(math.Round(top*(1-dy) + bottom*dy))
		}
	}
	return out
}

func PrepareOCR(src *image.Gray) *image.Gray {
	b := src.Bounds()
	w, h := b.Dx(), b.Dy()
	longest := max(w, h)
	switch {
	case longest > OCRMaxSide:
		scale := float64(OCRMaxSide) / float64(longest)
		return AreaResize(src, max(1, int(math.Round(float64(w)*scale))), max(1, int(math.Round(float64(h)*scale))))
	case longest < OCRUpscaleBelow:
		return Bilinear(src, w*2, h*2)
	}
	return src
}

func DHash(src *image.Gray) uint64 {
	means := blockMeans(src, 9, 8)
	var hash uint64
	for y := 0; y < 8; y++ {
		for x := 0; x < 8; x++ {
			hash <<= 1
			if means[y*9+x] > means[y*9+x+1] {
				hash |= 1
			}
		}
	}
	return hash
}

func FormatHash(hash uint64) string {
	return fmt.Sprintf("%016x", hash)
}
