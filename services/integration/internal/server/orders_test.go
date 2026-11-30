package server

import (
	"bytes"
	"compress/gzip"
	"net/http"
	"strings"
	"testing"
)

const tradeBatch = `{"events":[{"type":"order","cust_id":"W137","order_id":"0001","status":"open","stock":"BBCA",` +
	`"side":"buy","board":"RG","price":9150,"order_shares":500,"remain_shares":500,"traded_shares":0}]}`

func gzipped(t *testing.T, s string) string {
	t.Helper()
	var buf bytes.Buffer
	zw := gzip.NewWriter(&buf)
	if _, err := zw.Write([]byte(s)); err != nil {
		t.Fatal(err)
	}
	if err := zw.Close(); err != nil {
		t.Fatal(err)
	}
	return buf.String()
}

func TestOrderEventsNeedTheOrderEventsScope(t *testing.T) {
	h := newHarness(t, nil)
	h.store.out = `{"received":1,"accepted":1,"duplicate":0,"ignored":0,"dropped":0,"invalid":0,"errors":[]}`
	if rec := h.do(http.MethodPost, "/orders/events", marketKey, tradeBatch); rec.Code != http.StatusForbidden {
		t.Fatalf("market key status = %d", rec.Code)
	}
	rec := h.do(http.MethodPost, "/orders/events", tradeKey, tradeBatch)
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"accepted":1`) {
		t.Fatalf("status = %d body = %s", rec.Code, rec.Body.String())
	}
	last := h.store.calls[len(h.store.calls)-1]
	if last.fn != "order_events" || last.keyID != "k-trade" || !strings.Contains(string(last.items), `"order_id":"0001"`) {
		t.Fatalf("call = %+v", last)
	}
	if got := h.srv.Metrics().Messages; len(got) != 0 {
		t.Fatalf("trade counts must not be reported as notify messages: %v", got)
	}
	if !strings.Contains(h.logs.String(), `"accepted":1`) {
		t.Fatalf("log must carry the batch summary: %s", h.logs.String())
	}
}

func TestOrderEventsBatchLimits(t *testing.T) {
	h := newHarness(t, nil)
	if rec := h.do(http.MethodPost, "/orders/events", tradeKey, `{"events":[]}`); rec.Code != http.StatusBadRequest ||
		errorCode(t, rec) != codeInvalidBatch {
		t.Fatalf("empty batch status = %d", rec.Code)
	}
	many := `{"events":[` + strings.TrimSuffix(strings.Repeat(`{},`, MaxOrderEvents+1), ",") + `]}`
	if rec := h.do(http.MethodPost, "/orders/events", tradeKey, many); rec.Code != http.StatusBadRequest {
		t.Fatalf("oversized batch status = %d", rec.Code)
	}
	if rec := h.do(http.MethodGet, "/orders/events", tradeKey, ""); rec.Code != http.StatusMethodNotAllowed {
		t.Fatalf("GET status = %d", rec.Code)
	}
	if len(h.store.calls) != 0 {
		t.Fatalf("rejected batches must not reach the database: %d", len(h.store.calls))
	}
}

func TestGzipBodies(t *testing.T) {
	h := newHarness(t, nil)
	h.store.out = `{"received":1,"accepted":1}`
	rec := h.do(http.MethodPost, "/orders/events", tradeKey, gzipped(t, tradeBatch), "Content-Encoding", "gzip")
	if rec.Code != http.StatusOK {
		t.Fatalf("gzip status = %d body = %s", rec.Code, rec.Body.String())
	}
	if last := h.store.calls[len(h.store.calls)-1]; !strings.Contains(string(last.items), `"BBCA"`) {
		t.Fatalf("gzip body not decoded: %s", last.items)
	}
	if rec := h.do(http.MethodPost, "/notify/messages", notifyKey, gzipped(t, oneMessage), "Content-Encoding", "GZIP"); rec.Code != http.StatusOK {
		t.Fatalf("gzip works on every batch endpoint, status = %d", rec.Code)
	}

	rec = h.do(http.MethodPost, "/orders/events", tradeKey, "not gzip at all", "Content-Encoding", "gzip")
	if rec.Code != http.StatusBadRequest || errorCode(t, rec) != codeInvalidEncoding {
		t.Fatalf("broken gzip status = %d body = %s", rec.Code, rec.Body.String())
	}
	full := gzipped(t, tradeBatch)
	rec = h.do(http.MethodPost, "/orders/events", tradeKey, full[:len(full)-6], "Content-Encoding", "gzip")
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("truncated gzip status = %d body = %s", rec.Code, rec.Body.String())
	}
	rec = h.do(http.MethodPost, "/orders/events", tradeKey, tradeBatch, "Content-Encoding", "br")
	if rec.Code != http.StatusUnsupportedMediaType || errorCode(t, rec) != codeUnsupportedEncoding {
		t.Fatalf("brotli status = %d", rec.Code)
	}

	bomb := `{"events":[{"type":"order","pad":"` + strings.Repeat("a", 70<<10) + `"}]}`
	rec = h.do(http.MethodPost, "/orders/events", tradeKey, gzipped(t, bomb), "Content-Encoding", "gzip")
	if rec.Code != http.StatusRequestEntityTooLarge || errorCode(t, rec) != codeBodyTooLarge {
		t.Fatalf("decompressed size must be capped, status = %d", rec.Code)
	}
}

func TestOrderAccountsUsesETags(t *testing.T) {
	h := newHarness(t, nil)
	h.store.out = `{"version":42,"changed":true,"enabled":true,"boards":["RG"],"accounts":["W137"]}`
	if rec := h.do(http.MethodGet, "/orders/accounts", marketKey, ""); rec.Code != http.StatusForbidden {
		t.Fatalf("market key status = %d", rec.Code)
	}
	rec := h.do(http.MethodGet, "/orders/accounts", tradeKey, "")
	if rec.Code != http.StatusOK || rec.Header().Get("ETag") != `"42"` || !strings.Contains(rec.Body.String(), `"W137"`) {
		t.Fatalf("status = %d etag = %q body = %s", rec.Code, rec.Header().Get("ETag"), rec.Body.String())
	}
	if last := h.store.calls[len(h.store.calls)-1]; last.fn != "order_accounts" || string(last.items) != "null" {
		t.Fatalf("first call = %+v", last)
	}

	h.store.out = `{"version":42,"changed":false}`
	rec = h.do(http.MethodGet, "/orders/accounts", tradeKey, "", "If-None-Match", `"42"`)
	if rec.Code != http.StatusNotModified || rec.Body.Len() != 0 || rec.Header().Get("ETag") != `"42"` {
		t.Fatalf("status = %d body = %q", rec.Code, rec.Body.String())
	}
	if last := h.store.calls[len(h.store.calls)-1]; string(last.items) != "42" {
		t.Fatalf("known version not passed: %+v", last)
	}

	for _, tag := range []string{`W/"42"`, `42`, `"42", "41"`} {
		h.do(http.MethodGet, "/orders/accounts", tradeKey, "", "If-None-Match", tag)
		if last := h.store.calls[len(h.store.calls)-1]; string(last.items) != "42" {
			t.Fatalf("If-None-Match %q parsed as %s", tag, last.items)
		}
	}
	for _, tag := range []string{`*`, `"abc"`, `"-1"`, `"0"`} {
		h.do(http.MethodGet, "/orders/accounts", tradeKey, "", "If-None-Match", tag)
		if last := h.store.calls[len(h.store.calls)-1]; string(last.items) != "null" {
			t.Fatalf("If-None-Match %q must be ignored, got %s", tag, last.items)
		}
	}
	if rec := h.do(http.MethodPost, "/orders/accounts", tradeKey, "{}"); rec.Code != http.StatusMethodNotAllowed {
		t.Fatalf("POST status = %d", rec.Code)
	}
}
