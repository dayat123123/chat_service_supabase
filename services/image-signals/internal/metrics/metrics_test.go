package metrics

import (
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func TestRenderWritesEveryFamily(t *testing.T) {
	out := Render(Snapshot{
		Results:       map[string]uint64{"done": 3, "retry": 1},
		Errors:        map[string]uint64{"timeout": 2, "not_found": 1},
		Reasons:       map[string]uint64{"qr": 1},
		Stages:        map[string]Stage{"ocr": {Seconds: 1.5, Count: 3}},
		Held:          1,
		Bytes:         2048,
		Inflight:      1,
		Concurrency:   2,
		LastClaim:     time.Unix(1_800_000_000, 0),
		LastHeartbeat: time.Time{},
	})
	for _, line := range []string{
		`image_signals_jobs_total{result="done"} 3`,
		`image_signals_jobs_total{result="released"} 0`,
		`image_signals_errors_total{code="not_found"} 1`,
		`image_signals_errors_total{code="timeout"} 2`,
		`image_signals_held_total 1`,
		`image_signals_reasons_total{reason="qr"} 1`,
		`image_signals_stage_duration_seconds_sum{stage="ocr"} 1.5`,
		`image_signals_stage_duration_seconds_count{stage="download"} 0`,
		`image_signals_download_bytes_total 2048`,
		`image_signals_concurrency 2`,
		`image_signals_last_claim_timestamp_seconds 1800000000`,
		`image_signals_last_heartbeat_timestamp_seconds 0`,
	} {
		if !strings.Contains(out, line+"\n") {
			t.Errorf("missing %q", line)
		}
	}
	if strings.Index(out, `code="not_found"`) > strings.Index(out, `code="timeout"`) {
		t.Error("error codes are not sorted")
	}
}

func TestHandlerServesPrometheusText(t *testing.T) {
	rec := httptest.NewRecorder()
	Handler(func() Snapshot { return Snapshot{} }).ServeHTTP(rec, httptest.NewRequest("GET", "/metrics", nil))
	if !strings.HasPrefix(rec.Header().Get("Content-Type"), "text/plain; version=0.0.4") ||
		!strings.Contains(rec.Body.String(), "# TYPE image_signals_jobs_total counter") {
		t.Fatalf("response = %q", rec.Body.String())
	}
}
