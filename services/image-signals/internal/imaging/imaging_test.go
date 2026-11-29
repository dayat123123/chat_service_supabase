package imaging

import (
	"bytes"
	"encoding/base64"
	"encoding/binary"
	"errors"
	"hash/crc32"
	"image"
	"image/color"
	"image/gif"
	"image/jpeg"
	"image/png"
	"math"
	"math/bits"
	"math/rand/v2"
	"testing"

	"golang.org/x/image/draw"
)

const (
	webpLosslessRed   = "UklGRhwAAABXRUJQVlA4TA8AAAAvA4AAAAcQ/Y/+ByKi/wEA"
	webpLossyAlpha    = "UklGRmgAAABXRUJQVlA4WAoAAAAQAAAADwAADwAAQUxQSA8AAAABEBIQ/p+WZDUiJsAkfwEAVlA4IDIAAADwAQCdASoQABAAAMASJaACdLoB+AAETAAA/v5mof/60c/XRP9aOf+tHP/lKotU24oAAA=="
	webpAnimatedRedBl = "UklGRoQAAABXRUJQVlA4WAoAAAACAAAAAwAAAwAAQU5JTQYAAAAAAAAAAABBTk1GKAAAAAAAAAAAAAMAAAMAAGQAAAJWUDhMDwAAAC8DwAAABxD9j/4HIqL/AQBBTk1GKAAAAAAAAAAAAAMAAAMAAGQAAABWUDhMDwAAAC8DwAAABxDR//4HIqL/AQA="
)

func b64(t *testing.T, s string) []byte {
	t.Helper()
	b, err := base64.StdEncoding.DecodeString(s)
	if err != nil {
		t.Fatal(err)
	}
	return b
}

func encodePNG(t *testing.T, img image.Image) []byte {
	t.Helper()
	var buf bytes.Buffer
	if err := png.Encode(&buf, img); err != nil {
		t.Fatal(err)
	}
	return buf.Bytes()
}

func encodeJPEG(t *testing.T, img image.Image, quality int) []byte {
	t.Helper()
	var buf bytes.Buffer
	if err := jpeg.Encode(&buf, img, &jpeg.Options{Quality: quality}); err != nil {
		t.Fatal(err)
	}
	return buf.Bytes()
}

func solid(w, h int, c color.Color) *image.NRGBA {
	img := image.NewNRGBA(image.Rect(0, 0, w, h))
	draw.Draw(img, img.Bounds(), image.NewUniform(c), image.Point{}, draw.Src)
	return img
}

func hashOf(t *testing.T, data []byte) uint64 {
	t.Helper()
	img, _, err := Decode(data)
	if err != nil {
		t.Fatal(err)
	}
	return DHash(Grayscale(img))
}

func blocky(seed uint64, w, h int) *image.RGBA {
	rng := rand.New(rand.NewPCG(seed, seed^0x9e3779b97f4a7c15))
	var levels [8][9]uint8
	for y := range levels {
		for x := range levels[y] {
			for {
				v := uint8(rng.IntN(256))
				if x == 0 || absDiff(v, levels[y][x-1]) >= 50 {
					levels[y][x] = v
					break
				}
			}
		}
	}
	img := image.NewRGBA(image.Rect(0, 0, w, h))
	for y := 0; y < h; y++ {
		for x := 0; x < w; x++ {
			v := levels[y*8/h][x*9/w]
			img.Set(x, y, color.RGBA{R: v, G: uint8(255 - int(v)/2), B: v / 2, A: 255})
		}
	}
	return img
}

func waves(phase float64, w, h int) *image.RGBA {
	img := image.NewRGBA(image.Rect(0, 0, w, h))
	for y := 0; y < h; y++ {
		for x := 0; x < w; x++ {
			v := 128 + 110*math.Sin(float64(x)/31+phase)*math.Cos(float64(y)/23-phase)
			img.Set(x, y, color.RGBA{R: uint8(v), G: uint8(v * 0.8), B: uint8(255 - v), A: 255})
		}
	}
	return img
}

func absDiff(a, b uint8) uint8 {
	if a > b {
		return a - b
	}
	return b - a
}

func resized(src image.Image, w, h int) *image.RGBA {
	dst := image.NewRGBA(image.Rect(0, 0, w, h))
	draw.CatmullRom.Scale(dst, dst.Bounds(), src, src.Bounds(), draw.Src, nil)
	return dst
}

func TestDecodeSupportedFormats(t *testing.T) {
	still := solid(12, 7, color.NRGBA{R: 200, G: 10, B: 10, A: 255})
	var gifBuf bytes.Buffer
	if err := gif.Encode(&gifBuf, still, nil); err != nil {
		t.Fatal(err)
	}
	cases := map[string]struct {
		data []byte
		kind Kind
		w, h int
	}{
		"png":           {encodePNG(t, still), PNG, 12, 7},
		"jpeg":          {encodeJPEG(t, still, 90), JPEG, 12, 7},
		"gif":           {gifBuf.Bytes(), GIF, 12, 7},
		"webp lossless": {b64(t, webpLosslessRed), WebP, 4, 3},
		"webp alpha":    {b64(t, webpLossyAlpha), WebP, 16, 16},
		"webp animated": {b64(t, webpAnimatedRedBl), WebP, 4, 4},
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			img, kind, err := Decode(tc.data)
			if err != nil {
				t.Fatal(err)
			}
			if kind != tc.kind || img.Bounds().Dx() != tc.w || img.Bounds().Dy() != tc.h {
				t.Fatalf("kind = %s, bounds = %v", kind, img.Bounds())
			}
		})
	}
}

func TestDecodeUsesTheFirstGIFFrame(t *testing.T) {
	palette := color.Palette{color.White, color.Black}
	first := image.NewPaletted(image.Rect(0, 0, 4, 4), palette)
	second := image.NewPaletted(image.Rect(0, 0, 4, 4), palette)
	for i := range second.Pix {
		second.Pix[i] = 1
	}
	var buf bytes.Buffer
	if err := gif.EncodeAll(&buf, &gif.GIF{Image: []*image.Paletted{first, second}, Delay: []int{10, 10}}); err != nil {
		t.Fatal(err)
	}
	img, _, err := Decode(buf.Bytes())
	if err != nil {
		t.Fatal(err)
	}
	if g := Grayscale(img); g.Pix[0] != 255 {
		t.Fatalf("first frame pixel = %d, want white", g.Pix[0])
	}
}

func TestDecodeRejectsGarbageAndHugeImages(t *testing.T) {
	huge := pngSized(t, 7000, 7000)
	wide := pngSized(t, 10001, 1)
	vp8x := make([]byte, 10)
	vp8x[0] = 0x02
	cases := map[string]struct {
		data []byte
		want error
	}{
		"empty":           {nil, ErrUnsupported},
		"text":            {[]byte("hello, not an image"), ErrUnsupported},
		"truncated jpeg":  {encodeJPEG(t, solid(64, 64, color.White), 80)[:40], ErrInvalid},
		"truncated png":   {encodePNG(t, solid(64, 64, color.White))[:30], ErrInvalid},
		"forty megapixel": {huge, ErrTooLarge},
		"too wide":        {wide, ErrTooLarge},
		"webp no frames":  {riff(webpChunk("VP8X", vp8x), webpChunk("ANIM", make([]byte, 6))), ErrInvalid},
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			if _, _, err := Decode(tc.data); !errors.Is(err, tc.want) {
				t.Fatalf("err = %v, want %v", err, tc.want)
			}
		})
	}
}

func pngSized(t *testing.T, w, h uint32) []byte {
	t.Helper()
	data := encodePNG(t, image.NewGray(image.Rect(0, 0, 1, 1)))
	binary.BigEndian.PutUint32(data[16:], w)
	binary.BigEndian.PutUint32(data[20:], h)
	binary.BigEndian.PutUint32(data[29:], crc32.ChecksumIEEE(data[12:29]))
	return data
}

func webpChunk(id string, payload []byte) []byte {
	out := append([]byte(id), binary.LittleEndian.AppendUint32(nil, uint32(len(payload)))...)
	out = append(out, payload...)
	if len(payload)%2 == 1 {
		out = append(out, 0)
	}
	return out
}

func riff(chunks ...[]byte) []byte {
	body := []byte("WEBP")
	for _, c := range chunks {
		body = append(body, c...)
	}
	return append(append([]byte("RIFF"), binary.LittleEndian.AppendUint32(nil, uint32(len(body)))...), body...)
}

func TestGrayscaleCompositesTransparencyOverWhite(t *testing.T) {
	none := solid(2, 2, color.NRGBA{})
	half := solid(2, 2, color.NRGBA{A: 128})
	rgba := image.NewRGBA(image.Rect(0, 0, 2, 2))
	paletted := image.NewPaletted(image.Rect(0, 0, 2, 2), color.Palette{color.Transparent, color.Black})
	cases := map[string]struct {
		img  image.Image
		want uint8
	}{
		"transparent nrgba": {none, 255},
		"half black nrgba":  {half, 127},
		"transparent rgba":  {rgba, 255},
		"transparent index": {paletted, 255},
		"opaque black":      {solid(2, 2, color.Black), 0},
		"gray16":            {image.NewGray16(image.Rect(0, 0, 2, 2)), 0},
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			g := Grayscale(tc.img)
			if got := g.Pix[0]; absDiff(got, tc.want) > 1 {
				t.Fatalf("gray = %d, want %d", got, tc.want)
			}
		})
	}
}

func TestGrayscaleUsesLumaForColorAndSubImages(t *testing.T) {
	img := solid(4, 4, color.NRGBA{R: 255, A: 255})
	sub := img.SubImage(image.Rect(1, 1, 3, 3))
	g := Grayscale(sub)
	if g.Bounds().Dx() != 2 || g.Pix[0] != 76 {
		t.Fatalf("bounds = %v, red luma = %d", g.Bounds(), g.Pix[0])
	}
	ycc := image.NewYCbCr(image.Rect(0, 0, 3, 3), image.YCbCrSubsampleRatio420)
	for i := range ycc.Y {
		ycc.Y[i] = 99
	}
	if Grayscale(ycc).Pix[8] != 99 {
		t.Fatal("YCbCr luma not copied")
	}
}

func TestDHashBitOrderIsRowMajorMostSignificantFirst(t *testing.T) {
	img := image.NewGray(image.Rect(0, 0, 9, 8))
	for x := 0; x < 9; x++ {
		img.Pix[x] = uint8(255 - x*20)
	}
	if got := DHash(img); got != 0xff00000000000000 {
		t.Fatalf("hash = %016x", got)
	}
	img = image.NewGray(image.Rect(0, 0, 9, 8))
	img.Pix[7*9+7] = 200
	if got := DHash(img); got != 0x1 {
		t.Fatalf("hash = %016x", got)
	}
	if FormatHash(0xab) != "00000000000000ab" || len(FormatHash(math.MaxUint64)) != 16 {
		t.Fatalf("format = %s", FormatHash(0xab))
	}
}

func TestDHashSurvivesResizeAndReencode(t *testing.T) {
	cases := map[string]struct {
		original, other image.Image
	}{
		"blocks": {blocky(1, 480, 360), blocky(2, 480, 360)},
		"waves":  {waves(0, 640, 480), waves(2.1, 640, 480)},
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			base := hashOf(t, encodePNG(t, tc.original))
			copies := map[string][]byte{
				"jpeg q95":             encodeJPEG(t, tc.original, 95),
				"jpeg q40":             encodeJPEG(t, tc.original, 40),
				"downscaled jpeg q60":  encodeJPEG(t, resized(tc.original, 301, 226), 60),
				"upscaled png":         encodePNG(t, resized(tc.original, 1000, 750)),
				"thumbnail jpeg q75":   encodeJPEG(t, resized(tc.original, 120, 90), 75),
				"stretched jpeg q85":   encodeJPEG(t, resized(tc.original, 500, 330), 85),
				"recompressed q50 q70": encodeJPEG(t, decodeJPEG(t, encodeJPEG(t, tc.original, 50)), 70),
			}
			for label, data := range copies {
				if d := bits.OnesCount64(base ^ hashOf(t, data)); d > 3 {
					t.Errorf("%s: distance %d, want <= 3", label, d)
				}
			}
			if d := bits.OnesCount64(base ^ hashOf(t, encodePNG(t, tc.other))); d < 16 {
				t.Errorf("different image: distance %d, want >= 16", d)
			}
		})
	}
}

func decodeJPEG(t *testing.T, data []byte) image.Image {
	t.Helper()
	img, err := jpeg.Decode(bytes.NewReader(data))
	if err != nil {
		t.Fatal(err)
	}
	return img
}

func TestAreaResizeAveragesBlocks(t *testing.T) {
	img := image.NewGray(image.Rect(0, 0, 4, 2))
	copy(img.Pix, []uint8{0, 100, 200, 200, 100, 0, 200, 100})
	out := AreaResize(img, 2, 1)
	if out.Pix[0] != 50 || out.Pix[1] != 175 {
		t.Fatalf("pix = %v", out.Pix)
	}
	tiny := AreaResize(image.NewGray(image.Rect(0, 0, 3, 2)), 9, 8)
	if tiny.Bounds().Dx() != 9 || tiny.Bounds().Dy() != 8 {
		t.Fatalf("upsampled bounds = %v", tiny.Bounds())
	}
}

func TestPrepareOCRScalesTowardTheTesseractRange(t *testing.T) {
	cases := map[string]struct {
		w, h, wantW, wantH int
	}{
		"small screenshot": {400, 300, 800, 600},
		"phone screenshot": {1080, 2400, 1080, 2400},
		"large photo":      {5000, 2500, 2500, 1250},
		"tall banner":      {800, 4000, 500, 2500},
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			out := PrepareOCR(image.NewGray(image.Rect(0, 0, tc.w, tc.h)))
			if out.Bounds().Dx() != tc.wantW || out.Bounds().Dy() != tc.wantH {
				t.Fatalf("bounds = %v", out.Bounds())
			}
		})
	}
}

func TestBilinearKeepsFlatAreasAndEdges(t *testing.T) {
	img := image.NewGray(image.Rect(0, 0, 2, 1))
	img.Pix[0], img.Pix[1] = 0, 255
	out := Bilinear(img, 4, 2)
	if out.Pix[0] != 0 || out.Pix[3] != 255 || out.Pix[1] >= out.Pix[2] {
		t.Fatalf("pix = %v", out.Pix)
	}
}
