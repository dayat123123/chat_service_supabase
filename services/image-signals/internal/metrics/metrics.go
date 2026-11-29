package metrics

import (
	"fmt"
	"net/http"
	"slices"
	"strings"
	"time"
)

var (
	Results = []string{"done", "retry", "failed", "ignored", "unreported", "released"}
	Stages  = []string{"download", "decode", "qr", "ocr"}
	Reasons = []string{"blocklisted", "qr", "text", "duplicate"}
)

type Stage struct {
	Seconds float64
	Count   uint64
}

type Snapshot struct {
	Results       map[string]uint64
	Errors        map[string]uint64
	Reasons       map[string]uint64
	Stages        map[string]Stage
	Held          uint64
	Bytes         uint64
	ClaimErrors   uint64
	ReportErrors  uint64
	Inflight      int
	Concurrency   int
	LastClaim     time.Time
	LastHeartbeat time.Time
}

func Handler(snapshot func() Snapshot) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "text/plain; version=0.0.4; charset=utf-8")
		_, _ = w.Write([]byte(Render(snapshot())))
	})
}

func Render(s Snapshot) string {
	var b strings.Builder
	header(&b, "image_signals_jobs_total", "Jobs handled by this instance, by the status the database returned.", "counter")
	for _, r := range Results {
		fmt.Fprintf(&b, "image_signals_jobs_total{result=%q} %d\n", r, s.Results[r])
	}
	header(&b, "image_signals_errors_total", "Jobs reported with an error, by error code.", "counter")
	codes := make([]string, 0, len(s.Errors))
	for code := range s.Errors {
		codes = append(codes, code)
	}
	slices.Sort(codes)
	for _, code := range codes {
		fmt.Fprintf(&b, "image_signals_errors_total{code=%q} %d\n", code, s.Errors[code])
	}
	header(&b, "image_signals_held_total", "Images the database held for review.", "counter")
	fmt.Fprintf(&b, "image_signals_held_total %d\n", s.Held)
	header(&b, "image_signals_reasons_total", "Signals found in reported images, by reason.", "counter")
	for _, r := range Reasons {
		fmt.Fprintf(&b, "image_signals_reasons_total{reason=%q} %d\n", r, s.Reasons[r])
	}
	header(&b, "image_signals_stage_duration_seconds", "Time spent per processing stage.", "summary")
	for _, st := range Stages {
		fmt.Fprintf(&b, "image_signals_stage_duration_seconds_sum{stage=%q} %g\n", st, s.Stages[st].Seconds)
		fmt.Fprintf(&b, "image_signals_stage_duration_seconds_count{stage=%q} %d\n", st, s.Stages[st].Count)
	}
	header(&b, "image_signals_download_bytes_total", "Image bytes downloaded from Storage.", "counter")
	fmt.Fprintf(&b, "image_signals_download_bytes_total %d\n", s.Bytes)
	header(&b, "image_signals_claim_errors_total", "Claims that failed.", "counter")
	fmt.Fprintf(&b, "image_signals_claim_errors_total %d\n", s.ClaimErrors)
	header(&b, "image_signals_report_errors_total", "Reports that failed after retries.", "counter")
	fmt.Fprintf(&b, "image_signals_report_errors_total %d\n", s.ReportErrors)
	header(&b, "image_signals_inflight", "Images being processed now.", "gauge")
	fmt.Fprintf(&b, "image_signals_inflight %d\n", s.Inflight)
	header(&b, "image_signals_concurrency", "Configured CONCURRENCY.", "gauge")
	fmt.Fprintf(&b, "image_signals_concurrency %d\n", s.Concurrency)
	header(&b, "image_signals_last_claim_timestamp_seconds", "Unix time of the last successful claim, 0 before the first one.", "gauge")
	fmt.Fprintf(&b, "image_signals_last_claim_timestamp_seconds %d\n", unix(s.LastClaim))
	header(&b, "image_signals_last_heartbeat_timestamp_seconds", "Unix time of the last successful heartbeat, 0 before the first one.", "gauge")
	fmt.Fprintf(&b, "image_signals_last_heartbeat_timestamp_seconds %d\n", unix(s.LastHeartbeat))
	return b.String()
}

func header(b *strings.Builder, name, help, kind string) {
	fmt.Fprintf(b, "# HELP %s %s\n# TYPE %s %s\n", name, help, name, kind)
}

func unix(t time.Time) int64 {
	if t.IsZero() {
		return 0
	}
	return t.Unix()
}
