package worker

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"image"
	"image/color"
	"image/png"
	"io"
	"log/slog"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"sync"
	"testing"
	"time"

	"olt-social/image-signals/internal/extract"
	"olt-social/image-signals/internal/heartbeat"
	"olt-social/image-signals/internal/imaging"
	"olt-social/image-signals/internal/storage"
	"olt-social/image-signals/internal/store"
)

var allOn = store.Settings{Enabled: true, OCR: true, QR: true, Duplicates: true, Blocklist: true}

type report struct {
	id     int64
	result store.Result
}

type fakeStore struct {
	mu         sync.Mutex
	queue      []store.Job
	settings   store.Settings
	claims     int
	claimErr   error
	reports    []report
	reportErrs int
	outcome    func(store.Result) store.Outcome
}

func (s *fakeStore) Claim(_ context.Context, _ string, limit int, _ time.Duration) (store.Claim, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.claims++
	if s.claimErr != nil {
		return store.Claim{}, s.claimErr
	}
	n := min(limit, len(s.queue))
	jobs := append([]store.Job(nil), s.queue[:n]...)
	s.queue = s.queue[n:]
	return store.Claim{Jobs: jobs, Config: s.settings}, nil
}

func (s *fakeStore) Report(_ context.Context, id int64, result store.Result) (store.Outcome, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.reportErrs > 0 {
		s.reportErrs--
		return store.Outcome{}, errors.New("postgrest unavailable")
	}
	s.reports = append(s.reports, report{id, result})
	if s.outcome != nil {
		return s.outcome(result), nil
	}
	if result.Error != "" {
		return store.Outcome{Status: store.StatusRetry}, nil
	}
	return store.Outcome{Status: store.StatusDone, Reasons: []string{}}, nil
}

func (s *fakeStore) enqueue(jobs ...store.Job) {
	s.mu.Lock()
	s.queue = append(s.queue, jobs...)
	s.mu.Unlock()
}

func (s *fakeStore) state() (int, []report) {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.claims, append([]report(nil), s.reports...)
}

type fakeObjects struct {
	objects map[string][]byte
	err     error
}

func (f *fakeObjects) Download(_ context.Context, _, name string, limit int64) ([]byte, error) {
	if f.err != nil {
		return nil, f.err
	}
	data, ok := f.objects[name]
	if !ok {
		return nil, storage.ErrNotFound
	}
	if int64(len(data)) > limit {
		return nil, storage.ErrTooLarge
	}
	return data, nil
}

type fakeTools struct {
	mu       sync.Mutex
	qr       func(ctx context.Context) ([]string, error)
	ocr      func(ctx context.Context) (string, error)
	qrCalls  int
	ocrCalls int
	active   int
	peak     int
	files    []string
	problems []string
}

func (f *fakeTools) enter(file, dir string) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.active++
	f.peak = max(f.peak, f.active)
	f.files = append(f.files, file)
	if filepath.Dir(file) != dir {
		f.problems = append(f.problems, "png outside the job dir")
	}
	info, err := os.Stat(dir)
	if err != nil {
		f.problems = append(f.problems, "job dir missing")
		return
	}
	if runtime.GOOS != "windows" && info.Mode().Perm() != 0o700 {
		f.problems = append(f.problems, fmt.Sprintf("job dir mode %o", info.Mode().Perm()))
	}
	opened, err := os.Open(file)
	if err != nil {
		f.problems = append(f.problems, "png missing")
		return
	}
	defer opened.Close()
	if _, err := png.Decode(opened); err != nil {
		f.problems = append(f.problems, "png unreadable")
	}
}

func (f *fakeTools) leave() {
	f.mu.Lock()
	f.active--
	f.mu.Unlock()
}

func (f *fakeTools) QR(ctx context.Context, png, dir string) ([]string, error) {
	f.enter(png, dir)
	defer f.leave()
	f.mu.Lock()
	f.qrCalls++
	fn := f.qr
	f.mu.Unlock()
	if fn == nil {
		return []string{"https://pay.example.test/rahasia"}, nil
	}
	return fn(ctx)
}

func (f *fakeTools) OCR(ctx context.Context, png, dir string) (string, error) {
	f.enter(png, dir)
	defer f.leave()
	f.mu.Lock()
	f.ocrCalls++
	fn := f.ocr
	f.mu.Unlock()
	if fn == nil {
		return "Nomor rekening rahasia 1234567890", nil
	}
	return fn(ctx)
}

func (f *fakeTools) calls() (int, int, int) {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.qrCalls, f.ocrCalls, f.peak
}

func pattern(w, h int) []byte {
	img := image.NewRGBA(image.Rect(0, 0, w, h))
	for y := 0; y < h; y++ {
		for x := 0; x < w; x++ {
			img.Set(x, y, color.RGBA{R: uint8(x * 255 / w), G: uint8(y * 255 / h), B: uint8((x ^ y) & 0xff), A: 255})
		}
	}
	var buf bytes.Buffer
	_ = png.Encode(&buf, img)
	return buf.Bytes()
}

type harness struct {
	store   *fakeStore
	objects *fakeObjects
	tools   *fakeTools
	worker  *Worker
	temp    string
	logs    *syncBuffer
}

type syncBuffer struct {
	mu  sync.Mutex
	buf bytes.Buffer
}

func (b *syncBuffer) Write(p []byte) (int, error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.buf.Write(p)
}

func (b *syncBuffer) String() string {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.buf.String()
}

func newHarness(t *testing.T, change func(*Options)) *harness {
	t.Helper()
	h := &harness{
		store:   &fakeStore{settings: allOn},
		objects: &fakeObjects{objects: map[string][]byte{"posts/u/a.png": pattern(64, 48)}},
		tools:   &fakeTools{},
		temp:    t.TempDir(),
		logs:    &syncBuffer{},
	}
	opts := Options{
		Store:           h.store,
		Objects:         h.objects,
		Tools:           h.tools,
		Log:             slog.New(slog.NewJSONHandler(h.logs, &slog.HandlerOptions{Level: slog.LevelDebug})),
		Instance:        "is-test",
		Concurrency:     2,
		ClaimLimit:      2,
		Lease:           2 * time.Minute,
		JobBudget:       time.Minute,
		PollInterval:    10 * time.Millisecond,
		RequestTimeout:  time.Second,
		ShutdownTimeout: 5 * time.Second,
		MaxImageBytes:   10 << 20,
		TempDir:         h.temp,
	}
	if change != nil {
		change(&opts)
	}
	h.worker = New(opts)
	h.worker.reportDelays = []time.Duration{time.Millisecond, time.Millisecond, time.Millisecond}
	return h
}

func (h *harness) start(t *testing.T) (context.CancelFunc, <-chan struct{}) {
	t.Helper()
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})
	go func() {
		h.worker.Run(ctx)
		close(done)
	}()
	t.Cleanup(func() {
		cancel()
		<-done
	})
	return cancel, done
}

func eventually(t *testing.T, what string, ok func() bool) {
	t.Helper()
	deadline := time.Now().Add(3 * time.Second)
	for time.Now().Before(deadline) {
		if ok() {
			return
		}
		time.Sleep(5 * time.Millisecond)
	}
	t.Fatalf("timed out waiting for %s", what)
}

func reports(h *harness, n int) func() bool {
	return func() bool {
		_, r := h.store.state()
		return len(r) >= n
	}
}

func queued(id int64, name string, attempts int) store.Job {
	return store.Job{ID: id, Bucket: "attachments", Name: name, Attempts: attempts}
}

func (h *harness) run(t *testing.T, jobs ...store.Job) []report {
	t.Helper()
	h.store.enqueue(jobs...)
	h.start(t)
	eventually(t, "the reports", reports(h, len(jobs)))
	_, r := h.store.state()
	return r
}

func expectCleanTemp(t *testing.T, dir string) {
	t.Helper()
	entries, err := os.ReadDir(dir)
	if err != nil {
		t.Fatal(err)
	}
	if len(entries) != 0 {
		t.Fatalf("temp dir keeps %d entries", len(entries))
	}
}

func TestReportsHashTextAndCodes(t *testing.T) {
	h := newHarness(t, nil)
	got := h.run(t, queued(1, "posts/u/a.png", 1))
	img, _, err := imaging.Decode(h.objects.objects["posts/u/a.png"])
	if err != nil {
		t.Fatal(err)
	}
	want := imaging.FormatHash(imaging.DHash(imaging.Grayscale(img)))
	r := got[0]
	if r.id != 1 || r.result.Error != "" || r.result.PHash != want || !regexp.MustCompile(`^[0-9a-f]{16}$`).MatchString(r.result.PHash) {
		t.Fatalf("report = %+v, want hash %s", r, want)
	}
	if r.result.Text != "Nomor rekening rahasia 1234567890" || len(r.result.QR) != 1 {
		t.Fatalf("report = %+v", r.result)
	}
	if qr, ocr, _ := h.tools.calls(); qr != 1 || ocr != 1 {
		t.Fatalf("tool calls = %d qr, %d ocr", qr, ocr)
	}
	if len(h.tools.problems) > 0 {
		t.Fatalf("tool problems: %v", h.tools.problems)
	}
	if h.tools.files[0] != h.tools.files[1] {
		t.Fatal("QR and OCR read different files")
	}
	expectCleanTemp(t, h.temp)
}

func TestSettingsSkipTheDisabledTools(t *testing.T) {
	cases := map[string]struct {
		settings store.Settings
		qr, ocr  int
	}{
		"ocr off":  {store.Settings{Enabled: true, QR: true}, 1, 0},
		"qr off":   {store.Settings{Enabled: true, OCR: true}, 0, 1},
		"both off": {store.Settings{Enabled: true}, 0, 0},
		"disabled": {store.Settings{Enabled: false, OCR: true, QR: true}, 0, 0},
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			h := newHarness(t, nil)
			h.store.settings = tc.settings
			r := h.run(t, queued(1, "posts/u/a.png", 1))[0].result
			qr, ocr, _ := h.tools.calls()
			if qr != tc.qr || ocr != tc.ocr {
				t.Fatalf("tool calls = %d qr, %d ocr", qr, ocr)
			}
			if r.PHash == "" || r.QR == nil || (tc.ocr == 0 && r.Text != "") || (tc.qr == 0 && len(r.QR) != 0) {
				t.Fatalf("result = %+v", r)
			}
			expectCleanTemp(t, h.temp)
		})
	}
}

func TestFailuresAreReportedAsErrorCodes(t *testing.T) {
	cases := map[string]struct {
		setup func(h *harness)
		name  string
		want  string
	}{
		"missing object": {nil, "posts/u/missing.png", CodeNotFound},
		"not an image":   {func(h *harness) { h.objects.objects["posts/u/x.png"] = []byte("%PDF-1.7") }, "posts/u/x.png", CodeNotImage},
		"too large":      {func(h *harness) { h.objects.objects["posts/u/x.png"] = make([]byte, 11<<20) }, "posts/u/x.png", CodeNotImage},
		"storage down":   {func(h *harness) { h.objects.err = fmt.Errorf("%w: status 502", storage.ErrUnavailable) }, "posts/u/a.png", CodeDownloadFailed},
		"storage timeout": {func(h *harness) {
			h.objects.err = fmt.Errorf("%w: %w", storage.ErrUnavailable, context.DeadlineExceeded)
		}, "posts/u/a.png", CodeTimeout},
		"qr crash": {func(h *harness) {
			h.tools.qr = func(context.Context) ([]string, error) { return nil, extract.ErrFailed }
		}, "posts/u/a.png", CodeQRFailed},
		"ocr crash": {func(h *harness) {
			h.tools.ocr = func(context.Context) (string, error) { return "", extract.ErrFailed }
		}, "posts/u/a.png", CodeOCRFailed},
		"ocr timeout": {func(h *harness) {
			h.tools.ocr = func(context.Context) (string, error) { return "", extract.ErrTimeout }
		}, "posts/u/a.png", CodeTimeout},
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			h := newHarness(t, nil)
			if tc.setup != nil {
				tc.setup(h)
			}
			r := h.run(t, queued(5, tc.name, 1))[0].result
			if r.Error != tc.want {
				t.Fatalf("error = %q, want %q", r.Error, tc.want)
			}
			if snap := h.worker.Metrics(); snap.Errors[tc.want] != 1 || snap.Results[store.StatusRetry] != 1 {
				t.Fatalf("metrics = %+v", snap)
			}
			expectCleanTemp(t, h.temp)
		})
	}
}

func TestLastAttemptReportsTheImageWithoutTheFailingTool(t *testing.T) {
	h := newHarness(t, nil)
	h.tools.ocr = func(context.Context) (string, error) { return "", extract.ErrTimeout }
	r := h.run(t, queued(8, "posts/u/a.png", maxAttempts))[0].result
	if r.Error != "" || r.PHash == "" || r.Text != "" || len(r.QR) != 1 {
		t.Fatalf("result = %+v", r)
	}
	if !strings.Contains(h.logs.String(), "A tool failed on the last attempt") {
		t.Fatal("partial result not logged")
	}
}

func TestJobsRunInParallelUpToTheConcurrency(t *testing.T) {
	h := newHarness(t, func(o *Options) { o.ClaimLimit = 4 })
	release := make(chan struct{})
	h.tools.ocr = func(context.Context) (string, error) {
		<-release
		return "", nil
	}
	for i := 1; i <= 4; i++ {
		h.objects.objects[fmt.Sprintf("posts/u/%d.png", i)] = pattern(32, 32)
		h.store.enqueue(queued(int64(i), fmt.Sprintf("posts/u/%d.png", i), 1))
	}
	h.start(t)
	eventually(t, "two jobs in OCR", func() bool {
		_, ocr, _ := h.tools.calls()
		return ocr == 2
	})
	time.Sleep(30 * time.Millisecond)
	if _, ocr, _ := h.tools.calls(); ocr != 2 {
		t.Fatalf("ocr calls = %d while two are running", ocr)
	}
	close(release)
	eventually(t, "all reports", reports(h, 4))
	if _, _, peak := h.tools.calls(); peak != 2 {
		t.Fatalf("peak concurrency = %d", peak)
	}
}

func TestShutdownFinishesTheImagesInFlight(t *testing.T) {
	h := newHarness(t, nil)
	started := make(chan struct{})
	release := make(chan struct{})
	h.tools.ocr = func(context.Context) (string, error) {
		close(started)
		<-release
		return "teks", nil
	}
	h.store.enqueue(queued(1, "posts/u/a.png", 1))
	cancel, done := h.start(t)
	<-started
	cancel()
	time.Sleep(20 * time.Millisecond)
	select {
	case <-done:
		t.Fatal("worker stopped before the job finished")
	default:
	}
	close(release)
	<-done
	if _, r := h.store.state(); len(r) != 1 || r[0].result.Text != "teks" {
		t.Fatalf("reports = %+v", r)
	}
	expectCleanTemp(t, h.temp)
}

func TestShutdownTimeoutLeavesStuckImagesToTheLease(t *testing.T) {
	h := newHarness(t, func(o *Options) { o.ShutdownTimeout = 50 * time.Millisecond })
	started := make(chan struct{})
	h.tools.ocr = func(ctx context.Context) (string, error) {
		close(started)
		<-ctx.Done()
		return "", extract.ErrTimeout
	}
	h.store.enqueue(queued(1, "posts/u/a.png", 1))
	cancel, done := h.start(t)
	<-started
	cancel()
	select {
	case <-done:
	case <-time.After(2 * time.Second):
		t.Fatal("shutdown timeout not enforced")
	}
	if _, r := h.store.state(); len(r) != 0 {
		t.Fatalf("reports = %+v", r)
	}
	if h.worker.Metrics().Results[resultReleased] != 1 {
		t.Fatalf("results = %v", h.worker.Metrics().Results)
	}
	expectCleanTemp(t, h.temp)
}

func TestJobsThatCannotFinishWithinTheLeaseAreNotStarted(t *testing.T) {
	h := newHarness(t, func(o *Options) {
		o.Lease = time.Minute
		o.JobBudget = time.Minute
	})
	h.store.enqueue(queued(1, "posts/u/a.png", 1))
	h.start(t)
	eventually(t, "the release", func() bool { return h.worker.Metrics().Results[resultReleased] == 1 })
	if _, r := h.store.state(); len(r) != 0 {
		t.Fatalf("reports = %+v", r)
	}
}

func TestReportIsRetried(t *testing.T) {
	h := newHarness(t, nil)
	h.store.reportErrs = 2
	h.run(t, queued(1, "posts/u/a.png", 1))
	if snap := h.worker.Metrics(); snap.Results[store.StatusDone] != 1 || snap.ReportErrors != 0 {
		t.Fatalf("metrics = %+v", snap)
	}
}

func TestHeldImagesAreCountedAndLoggedWithoutContent(t *testing.T) {
	h := newHarness(t, nil)
	h.store.outcome = func(store.Result) store.Outcome {
		return store.Outcome{Status: store.StatusDone, Held: true, Reasons: []string{"qr", "text"}}
	}
	h.run(t, queued(42, "posts/11111111-2222-3333-4444-555555555555/a.png", 1), queued(43, "posts/u/a.png", 1))
	snap := h.worker.Metrics()
	if snap.Held != 2 || snap.Reasons["qr"] != 2 || snap.Reasons["text"] != 2 {
		t.Fatalf("metrics = %+v", snap)
	}
	logs := h.logs.String()
	if !strings.Contains(logs, `"job_id":43`) || !strings.Contains(logs, "Image held for review") {
		t.Fatalf("logs = %s", logs)
	}
	for _, secret := range []string{"rahasia", "1234567890", "pay.example.test", "posts/"} {
		if strings.Contains(logs, secret) {
			t.Fatalf("logs contain %q: %s", secret, logs)
		}
	}
}

func TestIdlePollingBacksOffOnAnEmptyQueue(t *testing.T) {
	h := newHarness(t, func(o *Options) { o.PollInterval = 20 * time.Millisecond })
	h.worker.idleMax = 160 * time.Millisecond
	h.start(t)
	time.Sleep(600 * time.Millisecond)
	if claims, _ := h.store.state(); claims < 3 || claims > 10 {
		t.Fatalf("claims on an empty queue = %d, want the poll to slow down", claims)
	}
}

func TestIdleWaitRestartsAtThePollIntervalAfterWork(t *testing.T) {
	h := newHarness(t, func(o *Options) { o.PollInterval = 20 * time.Millisecond })
	h.worker.idleMax = time.Hour
	h.start(t)
	time.Sleep(400 * time.Millisecond)
	h.store.enqueue(queued(1, "posts/u/a.png", 1))
	eventually(t, "the report", reports(h, 1))
	before, _ := h.store.state()
	time.Sleep(150 * time.Millisecond)
	if after, _ := h.store.state(); after-before < 2 {
		t.Fatalf("claims after work = %d, the idle wait must restart at the poll interval", after-before)
	}
}

func TestClaimFailuresDegradeTheHeartbeat(t *testing.T) {
	h := newHarness(t, nil)
	h.store.claimErr = errors.New("postgrest unavailable")
	h.worker.backoffMin, h.worker.backoffMax = time.Millisecond, 2*time.Millisecond
	h.start(t)
	eventually(t, "three failed claims", func() bool {
		claims, _ := h.store.state()
		return claims >= 3
	})
	report := h.worker.Report()
	if report.Status != heartbeat.StatusDegraded || !strings.Contains(report.Error, "claim: postgrest unavailable") {
		t.Fatalf("report = %+v", report)
	}
}

func TestToolFailuresDegradeTheHeartbeatUntilTheyWorkAgain(t *testing.T) {
	h := newHarness(t, nil)
	var fail = true
	var mu sync.Mutex
	h.tools.ocr = func(context.Context) (string, error) {
		mu.Lock()
		defer mu.Unlock()
		if fail {
			return "", fmt.Errorf("%w: tesseract exit 1", extract.ErrFailed)
		}
		return "", nil
	}
	h.run(t, queued(1, "posts/u/a.png", 1), queued(2, "posts/u/a.png", 1), queued(3, "posts/u/a.png", 1))
	if r := h.worker.Report(); r.Status != heartbeat.StatusDegraded || !strings.Contains(r.Error, "tools:") {
		t.Fatalf("report = %+v", r)
	}
	mu.Lock()
	fail = false
	mu.Unlock()
	h.store.enqueue(queued(4, "posts/u/a.png", 1))
	eventually(t, "the fourth report", reports(h, 4))
	if r := h.worker.Report(); r.Status != heartbeat.StatusOK {
		t.Fatalf("report = %+v", r)
	}
}

func TestWritePNGRefusesToOverwrite(t *testing.T) {
	path := filepath.Join(t.TempDir(), "image.png")
	gray := image.NewGray(image.Rect(0, 0, 2, 2))
	if err := writePNG(path, gray); err != nil {
		t.Fatal(err)
	}
	if err := writePNG(path, gray); err == nil {
		t.Fatal("existing file overwritten")
	}
	f, _ := os.Open(path)
	defer f.Close()
	if _, err := png.DecodeConfig(io.Reader(f)); err != nil {
		t.Fatal(err)
	}
}
