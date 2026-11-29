package worker

import (
	"context"
	"errors"
	"image"
	"image/png"
	"log/slog"
	"maps"
	"net"
	"os"
	"path/filepath"
	"sync"
	"time"

	"olt-social/image-signals/internal/extract"
	"olt-social/image-signals/internal/heartbeat"
	"olt-social/image-signals/internal/imaging"
	"olt-social/image-signals/internal/metrics"
	"olt-social/image-signals/internal/storage"
	"olt-social/image-signals/internal/store"
)

const (
	CodeNotFound       = "not_found"
	CodeNotImage       = "not_image"
	CodeDownloadFailed = "download_failed"
	CodeTimeout        = "timeout"
	CodeQRFailed       = "qr_failed"
	CodeOCRFailed      = "ocr_failed"
	CodeTempFailed     = "temp_failed"

	resultUnreported = "unreported"
	resultReleased   = "released"

	maxAttempts   = 3
	degradedAfter = 3
	idleMax       = 15 * time.Second
)

type Store interface {
	Claim(ctx context.Context, instance string, limit int, lease time.Duration) (store.Claim, error)
	Report(ctx context.Context, id int64, result store.Result) (store.Outcome, error)
}

type Downloader interface {
	Download(ctx context.Context, bucket, name string, limit int64) ([]byte, error)
}

type Extractor interface {
	QR(ctx context.Context, png, dir string) ([]string, error)
	OCR(ctx context.Context, png, dir string) (string, error)
}

type Options struct {
	Store           Store
	Objects         Downloader
	Tools           Extractor
	Log             *slog.Logger
	Instance        string
	Concurrency     int
	ClaimLimit      int
	Lease           time.Duration
	JobBudget       time.Duration
	PollInterval    time.Duration
	RequestTimeout  time.Duration
	ShutdownTimeout time.Duration
	MaxImageBytes   int64
	TempDir         string
}

type Worker struct {
	opts         Options
	log          *slog.Logger
	backoffMin   time.Duration
	backoffMax   time.Duration
	idleMax      time.Duration
	reportDelays []time.Duration

	mu                sync.Mutex
	results           map[string]uint64
	errors            map[string]uint64
	reasons           map[string]uint64
	stages            map[string]metrics.Stage
	held              uint64
	bytes             uint64
	claimErrors       uint64
	reportErrors      uint64
	consecutiveClaims int
	toolFailures      map[string]int
	toolErrors        map[string]string
	inflight          int
	lastClaim         time.Time
	lastError         string
}

type job struct {
	store.Job
	settings store.Settings
}

type trace struct {
	bytes   int
	width   int
	height  int
	stages  map[string]time.Duration
	partial bool
}

func New(opts Options) *Worker {
	return &Worker{
		opts:         opts,
		log:          opts.Log,
		backoffMin:   time.Second,
		backoffMax:   time.Minute,
		idleMax:      idleMax,
		reportDelays: []time.Duration{250 * time.Millisecond, 500 * time.Millisecond, time.Second},
		results:      map[string]uint64{},
		errors:       map[string]uint64{},
		reasons:      map[string]uint64{},
		stages:       map[string]metrics.Stage{},
		toolFailures: map[string]int{},
		toolErrors:   map[string]string{},
	}
}

func (w *Worker) Run(ctx context.Context) {
	work, cancelWork := context.WithCancel(context.WithoutCancel(ctx))
	defer cancelWork()
	go w.enforceShutdown(ctx, work, cancelWork)
	var backoff, quiet time.Duration
	for ctx.Err() == nil {
		claimed, err := w.round(ctx, work)
		switch {
		case err != nil:
			backoff = grow(backoff, w.backoffMin, w.backoffMax)
			if ctx.Err() == nil {
				w.log.Warn("Could not claim images", "error", err, "retry_in", backoff.String())
			}
			idle(ctx, backoff)
		case claimed >= w.opts.ClaimLimit:
			backoff, quiet = 0, 0
		case claimed > 0:
			backoff, quiet = 0, 0
			idle(ctx, w.opts.PollInterval)
		default:
			backoff = 0
			quiet = grow(quiet, w.opts.PollInterval, max(w.idleMax, w.opts.PollInterval))
			idle(ctx, quiet)
		}
	}
}

func (w *Worker) Metrics() metrics.Snapshot {
	w.mu.Lock()
	defer w.mu.Unlock()
	return metrics.Snapshot{
		Results:      maps.Clone(w.results),
		Errors:       maps.Clone(w.errors),
		Reasons:      maps.Clone(w.reasons),
		Stages:       maps.Clone(w.stages),
		Held:         w.held,
		Bytes:        w.bytes,
		ClaimErrors:  w.claimErrors,
		ReportErrors: w.reportErrors,
		Inflight:     w.inflight,
		Concurrency:  w.opts.Concurrency,
		LastClaim:    w.lastClaim,
	}
}

func (w *Worker) Report() heartbeat.Report {
	w.mu.Lock()
	defer w.mu.Unlock()
	detail := map[string]any{
		"done":          w.results[store.StatusDone],
		"retry":         w.results[store.StatusRetry],
		"failed":        w.results[store.StatusFailed],
		"ignored":       w.results[store.StatusIgnored],
		"held":          w.held,
		"inflight":      w.inflight,
		"concurrency":   w.opts.Concurrency,
		"claim_errors":  w.claimErrors,
		"report_errors": w.reportErrors,
		"ocr_failures":  w.toolFailures[CodeOCRFailed],
		"qr_failures":   w.toolFailures[CodeQRFailed],
	}
	if w.consecutiveClaims >= degradedAfter {
		return heartbeat.Report{Status: heartbeat.StatusDegraded, Error: w.lastError, Detail: detail}
	}
	if problem, count := w.failingTool(); count >= degradedAfter {
		return heartbeat.Report{Status: heartbeat.StatusDegraded, Error: "tools: " + problem, Detail: detail}
	}
	return heartbeat.Report{Status: heartbeat.StatusOK, Detail: detail}
}

func (w *Worker) enforceShutdown(ctx, work context.Context, cancelWork context.CancelFunc) {
	select {
	case <-work.Done():
		return
	case <-ctx.Done():
	}
	timer := time.NewTimer(w.opts.ShutdownTimeout)
	defer timer.Stop()
	select {
	case <-timer.C:
		w.log.Warn("Shutdown timeout reached; images still in flight return to the queue when their lease ends",
			"timeout", w.opts.ShutdownTimeout.String())
		cancelWork()
	case <-work.Done():
	}
}

func (w *Worker) round(ctx, work context.Context) (int, error) {
	claimedAt := time.Now()
	claim, err := w.opts.Store.Claim(ctx, w.opts.Instance, w.opts.ClaimLimit, w.opts.Lease)
	w.mu.Lock()
	if err != nil {
		w.claimErrors++
		w.consecutiveClaims++
		w.lastError = "claim: " + err.Error()
	} else {
		w.consecutiveClaims = 0
		w.lastClaim = time.Now()
	}
	w.mu.Unlock()
	if err != nil {
		return 0, err
	}
	if len(claim.Jobs) == 0 {
		return 0, nil
	}
	starting, stopStarting := context.WithDeadline(ctx, claimedAt.Add(w.opts.Lease-w.opts.JobBudget))
	defer stopStarting()
	slots := make(chan struct{}, w.opts.Concurrency)
	var (
		wg      sync.WaitGroup
		mu      sync.Mutex
		counts  = map[string]int{}
		held    int
		skipped int
	)
	for _, j := range claim.Jobs {
		select {
		case slots <- struct{}{}:
		case <-starting.Done():
		}
		if starting.Err() != nil {
			skipped++
			continue
		}
		wg.Add(1)
		go func() {
			defer wg.Done()
			defer func() { <-slots }()
			status, wasHeld := w.handle(work, job{Job: j, settings: claim.Config})
			mu.Lock()
			counts[status]++
			if wasHeld {
				held++
			}
			mu.Unlock()
		}()
	}
	wg.Wait()
	if skipped > 0 {
		counts[resultReleased] += skipped
		w.mu.Lock()
		w.results[resultReleased] += uint64(skipped)
		w.mu.Unlock()
	}
	w.log.Info("Image signals round finished", "jobs", len(claim.Jobs), "done", counts[store.StatusDone],
		"retry", counts[store.StatusRetry], "failed", counts[store.StatusFailed], "ignored", counts[store.StatusIgnored],
		"unreported", counts[resultUnreported], "released", counts[resultReleased], "held", held,
		"took_ms", time.Since(claimedAt).Milliseconds())
	return len(claim.Jobs), nil
}

func (w *Worker) handle(ctx context.Context, j job) (string, bool) {
	w.mu.Lock()
	w.inflight++
	w.mu.Unlock()
	start := time.Now()
	result, tr := w.process(ctx, j)
	w.mu.Lock()
	w.inflight--
	w.mu.Unlock()
	if ctx.Err() != nil {
		w.count(resultReleased, result, tr)
		return resultReleased, false
	}
	outcome, err := w.report(ctx, j.ID, result)
	status := outcome.Status
	if err != nil {
		status = resultUnreported
	}
	w.count(status, result, tr)
	w.noteReasons(outcome.Reasons)
	if tr.partial {
		w.log.Warn("A tool failed on the last attempt; reported the image without its output", "job_id", j.ID)
	}
	if outcome.Held {
		w.mu.Lock()
		w.held++
		w.mu.Unlock()
		w.log.Info("Image held for review", "job_id", j.ID, "reasons", outcome.Reasons)
	}
	w.log.Debug("Image signals reported", "job_id", j.ID, "attempt", j.Attempts, "status", status,
		"error", result.Error, "bytes", tr.bytes, "width", tr.width, "height", tr.height,
		"qr_codes", len(result.QR), "text_chars", len([]rune(result.Text)), "partial", tr.partial,
		"download_ms", tr.stages["download"].Milliseconds(), "decode_ms", tr.stages["decode"].Milliseconds(),
		"qr_ms", tr.stages["qr"].Milliseconds(), "ocr_ms", tr.stages["ocr"].Milliseconds(),
		"took_ms", time.Since(start).Milliseconds())
	return status, outcome.Held
}

func (w *Worker) process(ctx context.Context, j job) (store.Result, trace) {
	tr := trace{stages: map[string]time.Duration{}}
	began := time.Now()
	download, cancel := context.WithTimeout(ctx, w.opts.RequestTimeout)
	data, err := w.opts.Objects.Download(download, j.Bucket, j.Name, w.opts.MaxImageBytes)
	cancel()
	tr.stages["download"] = time.Since(began)
	if err != nil {
		return store.Result{Error: downloadCode(err)}, tr
	}
	tr.bytes = len(data)

	began = time.Now()
	img, _, err := imaging.Decode(data)
	if err != nil {
		tr.stages["decode"] = time.Since(began)
		return store.Result{Error: CodeNotImage}, tr
	}
	tr.width, tr.height = img.Bounds().Dx(), img.Bounds().Dy()
	gray := imaging.Grayscale(img)
	result := store.Result{PHash: imaging.FormatHash(imaging.DHash(gray)), QR: []string{}}
	wantQR := j.settings.Enabled && j.settings.QR
	wantOCR := j.settings.Enabled && j.settings.OCR
	if !wantQR && !wantOCR {
		tr.stages["decode"] = time.Since(began)
		return result, tr
	}
	dir, err := os.MkdirTemp(w.opts.TempDir, "job-")
	if err != nil {
		tr.stages["decode"] = time.Since(began)
		return store.Result{Error: CodeTempFailed}, tr
	}
	defer os.RemoveAll(dir)
	file := filepath.Join(dir, "image.png")
	if err := writePNG(file, imaging.PrepareOCR(gray)); err != nil {
		tr.stages["decode"] = time.Since(began)
		return store.Result{Error: CodeTempFailed}, tr
	}
	tr.stages["decode"] = time.Since(began)
	last := j.Attempts >= maxAttempts

	if wantQR {
		began = time.Now()
		codes, err := w.opts.Tools.QR(ctx, file, dir)
		tr.stages["qr"] = time.Since(began)
		if code := w.toolOutcome(ctx, err, CodeQRFailed); code != "" {
			if !last {
				return store.Result{Error: code}, tr
			}
			tr.partial = true
		}
		if codes != nil {
			result.QR = codes
		}
	}
	if wantOCR {
		began = time.Now()
		text, err := w.opts.Tools.OCR(ctx, file, dir)
		tr.stages["ocr"] = time.Since(began)
		if code := w.toolOutcome(ctx, err, CodeOCRFailed); code != "" {
			if !last {
				return store.Result{Error: code}, tr
			}
			tr.partial = true
		}
		result.Text = text
	}
	return result, tr
}

func (w *Worker) toolOutcome(ctx context.Context, err error, failed string) string {
	if err == nil {
		w.mu.Lock()
		before := w.toolFailures[failed]
		delete(w.toolFailures, failed)
		delete(w.toolErrors, failed)
		w.mu.Unlock()
		if before >= degradedAfter {
			w.log.Info("Tool works again", "tool", toolName(failed))
		}
		return ""
	}
	if ctx.Err() != nil || errors.Is(err, extract.ErrTimeout) {
		return CodeTimeout
	}
	w.mu.Lock()
	w.toolFailures[failed]++
	w.toolErrors[failed] = err.Error()
	after := w.toolFailures[failed]
	w.mu.Unlock()
	if after == degradedAfter {
		w.log.Warn("Tool keeps failing", "tool", toolName(failed), "consecutive_failures", after, "error", err)
	}
	return failed
}

func toolName(code string) string {
	if code == CodeQRFailed {
		return "zbarimg"
	}
	return "tesseract"
}

func (w *Worker) failingTool() (string, int) {
	worst, count := "", 0
	for _, code := range []string{CodeOCRFailed, CodeQRFailed} {
		if n := w.toolFailures[code]; n > count {
			worst, count = code, n
		}
	}
	if worst == "" {
		return "", 0
	}
	return toolName(worst) + ": " + w.toolErrors[worst], count
}

func (w *Worker) report(ctx context.Context, id int64, result store.Result) (store.Outcome, error) {
	var err error
	for attempt := 0; ; attempt++ {
		call, cancel := context.WithTimeout(ctx, w.opts.RequestTimeout)
		var outcome store.Outcome
		outcome, err = w.opts.Store.Report(call, id, result)
		cancel()
		if err == nil {
			return outcome, nil
		}
		if attempt == len(w.reportDelays) || ctx.Err() != nil {
			break
		}
		idle(ctx, w.reportDelays[attempt])
	}
	w.mu.Lock()
	w.reportErrors++
	w.lastError = "report: " + err.Error()
	w.mu.Unlock()
	w.log.Error("Could not report image signals; the image returns to the queue when the lease ends",
		"job_id", id, "error", err)
	return store.Outcome{}, err
}

func (w *Worker) count(status string, result store.Result, tr trace) {
	w.mu.Lock()
	defer w.mu.Unlock()
	w.results[status]++
	if result.Error != "" && status != resultReleased {
		w.errors[result.Error]++
	}
	w.bytes += uint64(tr.bytes)
	for name, took := range tr.stages {
		s := w.stages[name]
		s.Seconds += took.Seconds()
		s.Count++
		w.stages[name] = s
	}
}

func (w *Worker) noteReasons(reasons []string) {
	w.mu.Lock()
	defer w.mu.Unlock()
	for _, r := range reasons {
		w.reasons[r]++
	}
}

func downloadCode(err error) string {
	var netErr net.Error
	switch {
	case errors.Is(err, storage.ErrNotFound):
		return CodeNotFound
	case errors.Is(err, storage.ErrTooLarge):
		return CodeNotImage
	case errors.Is(err, context.DeadlineExceeded), errors.As(err, &netErr) && netErr.Timeout():
		return CodeTimeout
	}
	return CodeDownloadFailed
}

func writePNG(path string, img *image.Gray) error {
	f, err := os.OpenFile(path, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0o600)
	if err != nil {
		return err
	}
	enc := png.Encoder{CompressionLevel: png.BestSpeed}
	if err := enc.Encode(f, img); err != nil {
		f.Close()
		return err
	}
	return f.Close()
}

func idle(ctx context.Context, wait time.Duration) {
	timer := time.NewTimer(wait)
	defer timer.Stop()
	select {
	case <-ctx.Done():
	case <-timer.C:
	}
}

func grow(current, lo, hi time.Duration) time.Duration {
	if current <= 0 {
		return min(lo, hi)
	}
	return min(current*2, hi)
}
