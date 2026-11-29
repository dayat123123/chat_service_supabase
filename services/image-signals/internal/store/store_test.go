package store

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"sync"
	"testing"
	"time"

	"olt-social/image-signals/internal/heartbeat"
)

type request struct {
	path string
	auth string
	body map[string]any
}

func server(t *testing.T, status int, reply string) (*PostgREST, func() []request) {
	t.Helper()
	var (
		mu   sync.Mutex
		seen []request
	)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		data, _ := io.ReadAll(r.Body)
		var body map[string]any
		_ = json.Unmarshal(data, &body)
		mu.Lock()
		seen = append(seen, request{path: r.URL.Path, auth: r.Header.Get("Authorization"), body: body})
		mu.Unlock()
		w.WriteHeader(status)
		_, _ = io.WriteString(w, reply)
	}))
	t.Cleanup(srv.Close)
	log := func() []request {
		mu.Lock()
		defer mu.Unlock()
		return append([]request(nil), seen...)
	}
	return NewPostgREST(srv.URL, []byte(strings.Repeat("s", 40)), "supabase", 5*time.Second, 4), log
}

func TestClaimSendsTheLeaseAndDecodesJobsAndConfig(t *testing.T) {
	p, seen := server(t, 200, `{"jobs":[{"id":7,"bucket":"attachments","name":"posts/u/a.jpg","attempts":2}],
		"config":{"enabled":true,"ocr":false,"qr":true,"duplicates":true,"blocklist":true,"duplicate_accounts":3,"duplicate_hours":24}}`)
	claim, err := p.Claim(context.Background(), "is-1", 2, 2*time.Minute)
	if err != nil {
		t.Fatal(err)
	}
	want := Claim{
		Jobs:   []Job{{ID: 7, Bucket: "attachments", Name: "posts/u/a.jpg", Attempts: 2}},
		Config: Settings{Enabled: true, OCR: false, QR: true, Duplicates: true, Blocklist: true},
	}
	if !reflect.DeepEqual(claim, want) {
		t.Fatalf("claim = %+v", claim)
	}
	r := seen()[0]
	if r.path != "/rpc/media_signals_claim" || !strings.HasPrefix(r.auth, "Bearer ey") {
		t.Fatalf("request = %+v", r)
	}
	if !reflect.DeepEqual(r.body, map[string]any{"p_instance": "is-1", "p_limit": float64(2), "p_lease_seconds": float64(120)}) {
		t.Fatalf("body = %v", r.body)
	}
}

func TestReportSendsSignalsWithANullError(t *testing.T) {
	p, seen := server(t, 200, `{"status":"done","held":true,"reasons":["qr"]}`)
	outcome, err := p.Report(context.Background(), 9, Result{PHash: "00ff00ff00ff00ff", Text: "halo"})
	if err != nil {
		t.Fatal(err)
	}
	if !reflect.DeepEqual(outcome, Outcome{Status: "done", Held: true, Reasons: []string{"qr"}}) {
		t.Fatalf("outcome = %+v", outcome)
	}
	want := map[string]any{"p_id": float64(9), "p_result": map[string]any{
		"phash": "00ff00ff00ff00ff", "text": "halo", "qr": []any{}, "error": nil}}
	if r := seen()[0]; r.path != "/rpc/media_signals_report" || !reflect.DeepEqual(r.body, want) {
		t.Fatalf("request = %+v", r)
	}
}

func TestReportSendsOnlyTheErrorCodeOnFailure(t *testing.T) {
	p, seen := server(t, 200, `{"status":"retry"}`)
	outcome, err := p.Report(context.Background(), 3, Result{PHash: "ignored", Error: "ocr_failed"})
	if err != nil || outcome.Status != StatusRetry {
		t.Fatalf("outcome = %+v, err = %v", outcome, err)
	}
	want := map[string]any{"p_id": float64(3), "p_result": map[string]any{"error": "ocr_failed"}}
	if r := seen()[0]; !reflect.DeepEqual(r.body, want) {
		t.Fatalf("body = %v", r.body)
	}
}

func TestRPCErrorsCarryThePostgRESTReason(t *testing.T) {
	p, _ := server(t, 400, `{"code":"P0001","message":"Batas claim di luar rentang"}`)
	_, err := p.Claim(context.Background(), "is-1", 99, time.Minute)
	if err == nil || !strings.Contains(err.Error(), "status 400: P0001 Batas claim") {
		t.Fatalf("err = %v", err)
	}
	p, _ = server(t, 200, `{}`)
	if _, err := p.Report(context.Background(), 1, Result{}); err == nil {
		t.Fatal("reply without status accepted")
	}
}

func TestHeartbeatSendsTheServiceRow(t *testing.T) {
	p, seen := server(t, 204, "")
	started := time.Date(2026, 11, 29, 1, 2, 3, 0, time.UTC)
	err := p.Heartbeat(context.Background(), heartbeat.Beat{Service: "image-signals", Instance: "is-1", Version: "0.1.0",
		StartedAt: started, Status: "ok", Detail: map[string]any{"done": 1}})
	if err != nil {
		t.Fatal(err)
	}
	body := seen()[0].body
	if body["p_service"] != "image-signals" || body["p_started_at"] != "2026-11-29T01:02:03Z" || body["p_error"] != nil {
		t.Fatalf("body = %v", body)
	}
}
