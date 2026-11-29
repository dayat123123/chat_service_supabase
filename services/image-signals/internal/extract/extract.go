package extract

import (
	"context"
	"errors"
	"fmt"
	"os"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"
)

const (
	MaxText      = 4000
	MaxCodes     = 10
	MaxCode      = 1000
	zbarNoSymbol = 4
	checkTimeout = 15 * time.Second
	defaultPath  = "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
)

var ErrFailed = errors.New("command failed")

type Tools struct {
	Runner     Runner
	Tesseract  string
	Zbar       string
	Languages  string
	TempDir    string
	QRTimeout  time.Duration
	OCRTimeout time.Duration
}

func (t Tools) Check(ctx context.Context) error {
	ctx, cancel := context.WithTimeout(ctx, checkTimeout)
	defer cancel()
	dir, err := os.MkdirTemp(t.TempDir, "check-")
	if err != nil {
		return err
	}
	defer os.RemoveAll(dir)
	zbar, err := t.Runner.Run(ctx, Command{Path: t.Zbar, Args: []string{"--version"}, Env: env(dir), Dir: dir})
	if err != nil || zbar.ExitCode != 0 {
		return fmt.Errorf("%s --version failed: %v (exit %d)", t.Zbar, err, zbar.ExitCode)
	}
	langs, err := t.Runner.Run(ctx, Command{Path: t.Tesseract, Args: []string{"--list-langs"}, Env: env(dir), Dir: dir})
	if err != nil || langs.ExitCode != 0 {
		return fmt.Errorf("%s --list-langs failed: %v (exit %d)", t.Tesseract, err, langs.ExitCode)
	}
	have := map[string]bool{}
	for _, line := range strings.Split(string(langs.Stdout), "\n") {
		have[strings.TrimSpace(line)] = true
	}
	var missing []string
	for _, lang := range strings.Split(t.Languages, "+") {
		if !have[lang] {
			missing = append(missing, lang)
		}
	}
	if len(missing) > 0 {
		return fmt.Errorf("tesseract language data missing: %s", strings.Join(missing, ", "))
	}
	return nil
}

func (t Tools) QR(ctx context.Context, png, dir string) ([]string, error) {
	ctx, cancel := context.WithTimeout(ctx, t.QRTimeout)
	defer cancel()
	out, err := t.Runner.Run(ctx, Command{
		Path: t.Zbar,
		Args: []string{"--quiet", "--raw", "-Sdisable", "-Sqrcode.enable", png},
		Env:  env(dir),
		Dir:  dir,
	})
	if err != nil {
		return nil, err
	}
	switch out.ExitCode {
	case 0:
		return Codes(out.Stdout), nil
	case zbarNoSymbol:
		return []string{}, nil
	}
	return nil, fmt.Errorf("%w: zbarimg exit %d", ErrFailed, out.ExitCode)
}

func (t Tools) OCR(ctx context.Context, png, dir string) (string, error) {
	ctx, cancel := context.WithTimeout(ctx, t.OCRTimeout)
	defer cancel()
	out, err := t.Runner.Run(ctx, Command{
		Path: t.Tesseract,
		Args: []string{png, "stdout", "-l", t.Languages, "--psm", "3"},
		Env:  env(dir),
		Dir:  dir,
	})
	if err != nil {
		return "", err
	}
	if out.ExitCode != 0 {
		return "", fmt.Errorf("%w: tesseract exit %d", ErrFailed, out.ExitCode)
	}
	return Text(out.Stdout), nil
}

func env(dir string) []string {
	path := os.Getenv("PATH")
	if path == "" {
		path = defaultPath
	}
	return []string{
		"PATH=" + path,
		"HOME=" + dir,
		"TMPDIR=" + dir,
		"LC_ALL=C.UTF-8",
		"OMP_THREAD_LIMIT=1",
		"MAGICK_THREAD_LIMIT=1",
	}
}

func Codes(raw []byte) []string {
	codes := []string{}
	for _, line := range strings.Split(clean(raw), "\n") {
		line = strings.TrimSpace(line)
		if line == "" {
			continue
		}
		codes = append(codes, clip(line, MaxCode))
		if len(codes) == MaxCodes {
			break
		}
	}
	return codes
}

func Text(raw []byte) string {
	lines := strings.Split(clean(raw), "\n")
	var b strings.Builder
	blank := false
	for _, line := range lines {
		line = strings.Join(strings.Fields(line), " ")
		if line == "" {
			blank = b.Len() > 0
			continue
		}
		if b.Len() > 0 {
			if blank {
				b.WriteString("\n\n")
			} else {
				b.WriteByte('\n')
			}
		}
		blank = false
		b.WriteString(line)
	}
	return clip(b.String(), MaxText)
}

func clean(raw []byte) string {
	s := strings.ToValidUTF8(string(raw), "")
	s = strings.ReplaceAll(s, "\r\n", "\n")
	return strings.Map(func(r rune) rune {
		switch {
		case r == '\n' || r == '\t':
			return r
		case r == '\r' || r == '\f' || r == '\v':
			return '\n'
		case unicode.IsControl(r) || r == utf8.RuneError || r == 0xFEFF:
			return -1
		}
		return r
	}, s)
}

func clip(s string, n int) string {
	if utf8.RuneCountInString(s) <= n {
		return s
	}
	return strings.TrimSpace(string([]rune(s)[:n]))
}
