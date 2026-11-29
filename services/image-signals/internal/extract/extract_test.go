package extract

import (
	"context"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"
	"unicode/utf8"
)

type call struct {
	cmd      Command
	deadline time.Duration
}

type fakeRunner struct {
	calls []call
	reply func(c Command) (Output, error)
}

func (f *fakeRunner) Run(ctx context.Context, c Command) (Output, error) {
	var left time.Duration
	if d, ok := ctx.Deadline(); ok {
		left = time.Until(d)
	}
	f.calls = append(f.calls, call{c, left})
	return f.reply(c)
}

func tools(r Runner) Tools {
	return Tools{Runner: r, Tesseract: "tesseract", Zbar: "zbarimg", Languages: "ind+eng",
		QRTimeout: 10 * time.Second, OCRTimeout: 20 * time.Second}
}

func reply(stdout string, code int) func(Command) (Output, error) {
	return func(Command) (Output, error) { return Output{Stdout: []byte(stdout), ExitCode: code}, nil }
}

func TestQRRunsZbarForQRCodesOnly(t *testing.T) {
	r := &fakeRunner{reply: reply("https://example.test/a\n\n  WIFI:S:x;;  \n", 0)}
	codes, err := tools(r).QR(context.Background(), "/tmp/j/image.png", "/tmp/j")
	if err != nil {
		t.Fatal(err)
	}
	if !reflect.DeepEqual(codes, []string{"https://example.test/a", "WIFI:S:x;;"}) {
		t.Fatalf("codes = %q", codes)
	}
	c := r.calls[0]
	want := []string{"--quiet", "--raw", "-Sdisable", "-Sqrcode.enable", "/tmp/j/image.png"}
	if c.cmd.Path != "zbarimg" || !reflect.DeepEqual(c.cmd.Args, want) || c.cmd.Dir != "/tmp/j" {
		t.Fatalf("command = %+v", c.cmd)
	}
	if c.deadline <= 9*time.Second || c.deadline > 10*time.Second {
		t.Fatalf("deadline = %s", c.deadline)
	}
}

func TestQRTreatsExitFourAsNoSymbol(t *testing.T) {
	codes, err := tools(&fakeRunner{reply: reply("", 4)}).QR(context.Background(), "a.png", "/tmp")
	if err != nil || codes == nil || len(codes) != 0 {
		t.Fatalf("codes = %v, err = %v", codes, err)
	}
}

func TestQRFailsOnOtherExitCodesAndTimeouts(t *testing.T) {
	if _, err := tools(&fakeRunner{reply: reply("", 2)}).QR(context.Background(), "a.png", "/tmp"); !errors.Is(err, ErrFailed) {
		t.Fatalf("err = %v", err)
	}
	timeout := func(Command) (Output, error) { return Output{}, ErrTimeout }
	if _, err := tools(&fakeRunner{reply: timeout}).QR(context.Background(), "a.png", "/tmp"); !errors.Is(err, ErrTimeout) {
		t.Fatalf("err = %v", err)
	}
}

func TestOCRRunsTesseractSingleThreaded(t *testing.T) {
	r := &fakeRunner{reply: reply("Transfer  ke\trekening\n\n\n\nBCA 123\f", 0)}
	text, err := tools(r).OCR(context.Background(), "/tmp/j/image.png", "/tmp/j")
	if err != nil {
		t.Fatal(err)
	}
	if text != "Transfer ke rekening\n\nBCA 123" {
		t.Fatalf("text = %q", text)
	}
	c := r.calls[0]
	want := []string{"/tmp/j/image.png", "stdout", "-l", "ind+eng", "--psm", "3"}
	if c.cmd.Path != "tesseract" || !reflect.DeepEqual(c.cmd.Args, want) {
		t.Fatalf("command = %+v", c.cmd)
	}
	for _, kv := range []string{"OMP_THREAD_LIMIT=1", "HOME=/tmp/j", "TMPDIR=/tmp/j"} {
		if !slices.Contains(c.cmd.Env, kv) {
			t.Fatalf("env %v lacks %s", c.cmd.Env, kv)
		}
	}
	for _, kv := range c.cmd.Env {
		if strings.HasPrefix(kv, "JWT_") {
			t.Fatalf("env leaks %s", kv)
		}
	}
	if c.deadline <= 19*time.Second || c.deadline > 20*time.Second {
		t.Fatalf("deadline = %s", c.deadline)
	}
	if _, err := tools(&fakeRunner{reply: reply("", 1)}).OCR(context.Background(), "a.png", "/tmp"); !errors.Is(err, ErrFailed) {
		t.Fatalf("err = %v", err)
	}
}

func TestTextDropsControlCharactersAndCapsLength(t *testing.T) {
	raw := "a\x00b\x1bc \xff\xfed\r\nline  two\xc2\xa0\xef\xbb\xbf"
	if got := Text([]byte(raw)); got != "abc d\nline two" {
		t.Fatalf("text = %q", got)
	}
	long := Text([]byte(strings.Repeat("kata ", 2000)))
	if n := utf8.RuneCountInString(long); n > MaxText || n < MaxText-5 {
		t.Fatalf("length = %d", n)
	}
	if Text([]byte("\n\n \f ")) != "" {
		t.Fatal("blank text not empty")
	}
}

func TestCodesLimitCountAndLength(t *testing.T) {
	var lines []string
	for i := 0; i < 15; i++ {
		lines = append(lines, strings.Repeat("x", 1200))
	}
	codes := Codes([]byte(strings.Join(lines, "\n")))
	if len(codes) != MaxCodes {
		t.Fatalf("codes = %d", len(codes))
	}
	for _, c := range codes {
		if utf8.RuneCountInString(c) != MaxCode {
			t.Fatalf("code length = %d", len(c))
		}
	}
	if got := Codes([]byte("ok\x00\n")); !reflect.DeepEqual(got, []string{"ok"}) {
		t.Fatalf("codes = %q", got)
	}
}

func TestCheckRequiresTheConfiguredLanguages(t *testing.T) {
	list := "List of available languages in \"/usr/share/tesseract-ocr/5/tessdata/\" (3):\neng\nind\nosd\n"
	ok := func(c Command) (Output, error) {
		if c.Path == "tesseract" {
			return Output{Stdout: []byte(list)}, nil
		}
		return Output{Stdout: []byte("0.23.93\n")}, nil
	}
	tl := tools(&fakeRunner{reply: ok})
	tl.TempDir = t.TempDir()
	if err := tl.Check(context.Background()); err != nil {
		t.Fatal(err)
	}
	tl.Languages = "ind+eng+jpn"
	if err := tl.Check(context.Background()); err == nil || !strings.Contains(err.Error(), "jpn") {
		t.Fatalf("err = %v", err)
	}
	missing := func(c Command) (Output, error) { return Output{}, exec.ErrNotFound }
	tl = tools(&fakeRunner{reply: missing})
	tl.TempDir = t.TempDir()
	if err := tl.Check(context.Background()); err == nil {
		t.Fatal("missing zbarimg accepted")
	}
	if entries, _ := os.ReadDir(tl.TempDir); len(entries) != 0 {
		t.Fatalf("check left %d entries", len(entries))
	}
}

func TestExecRunnerReportsExitCodesAndTimeouts(t *testing.T) {
	sh, err := exec.LookPath("sh")
	if err != nil {
		t.Skip("no sh")
	}
	dir := t.TempDir()
	r := ExecRunner{}
	out, err := r.Run(context.Background(), Command{Path: sh, Args: []string{"-c", "printf 'hi %s' \"$OMP_THREAD_LIMIT\"; exit 4"}, Env: env(dir), Dir: dir})
	if err != nil || out.ExitCode != 4 || string(out.Stdout) != "hi 1" {
		t.Fatalf("out = %+v (%q), err = %v", out, out.Stdout, err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 100*time.Millisecond)
	defer cancel()
	started := time.Now()
	if _, err := r.Run(ctx, Command{Path: sh, Args: []string{"-c", "sleep 5"}, Env: env(dir), Dir: dir}); !errors.Is(err, ErrTimeout) {
		t.Fatalf("err = %v", err)
	}
	if time.Since(started) > 3*time.Second {
		t.Fatal("timeout did not stop the process")
	}
	big := filepath.Join(dir, "big")
	_ = os.WriteFile(big, []byte(strings.Repeat("y", maxStdout+10)), 0o600)
	out, err = r.Run(context.Background(), Command{Path: sh, Args: []string{"-c", "cat " + big}, Env: env(dir), Dir: dir})
	if err != nil || !out.Truncated || len(out.Stdout) != maxStdout {
		t.Fatalf("truncated = %v, len = %d, err = %v", out.Truncated, len(out.Stdout), err)
	}
}
