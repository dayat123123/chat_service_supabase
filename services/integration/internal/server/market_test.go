package server

import (
	"net/http"
	"strings"
	"testing"
)

func TestMarketPricesNeedTheMarketDataScope(t *testing.T) {
	h := newHarness(t, nil)
	h.store.out = `{"accepted":2,"rejected":0,"errors":[],"days":["2026-11-02"],"gaps":0}`
	body := `{"prices":[{"code":"BBCA","date":"2026-11-02","open":9950,"high":10050,"low":9900,"close":10000},` +
		`{"code":"TLKM","date":"2026-11-02","open":3000,"high":3000,"low":3000,"close":3000}]}`

	if rec := h.do(http.MethodPost, "/market/daily-prices", notifyKey, body); rec.Code != http.StatusForbidden {
		t.Fatalf("notify key status = %d", rec.Code)
	}
	rec := h.do(http.MethodPost, "/market/daily-prices", marketKey, body)
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"accepted":2`) {
		t.Fatalf("status = %d body = %s", rec.Code, rec.Body.String())
	}
	last := h.store.calls[len(h.store.calls)-1]
	if last.fn != "market_prices" || last.keyID != "k-market" || !strings.Contains(string(last.items), `"BBCA"`) {
		t.Fatalf("call = %+v", last)
	}
	if rec := h.do(http.MethodGet, "/market/daily-prices", marketKey, ""); rec.Code != http.StatusMethodNotAllowed {
		t.Fatalf("GET status = %d", rec.Code)
	}
	if rec := h.do(http.MethodPost, "/market/daily-prices", marketKey, `{"prices":[]}`); rec.Code != http.StatusBadRequest {
		t.Fatalf("empty batch status = %d", rec.Code)
	}
	if got := h.srv.Metrics().Messages; len(got) != 0 {
		t.Fatalf("price counts must not be reported as notify messages: %v", got)
	}
}
