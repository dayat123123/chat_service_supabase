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

func TestMarketQuotesPassTheWholeBatchAndAllowHeartbeats(t *testing.T) {
	h := newHarness(t, nil)
	h.store.out = `{"received":1,"accepted":1,"ignored":0,"rejected":0,"errors":[],"triggered":0}`
	body := `{"as_of":"2026-12-01T09:15:30+07:00","quotes":[{"code":"BBCA","last":9175,"high":9200,"low":9100}]}`

	if rec := h.do(http.MethodPost, "/market/quotes", notifyKey, body); rec.Code != http.StatusForbidden {
		t.Fatalf("notify key status = %d", rec.Code)
	}
	rec := h.do(http.MethodPost, "/market/quotes", marketKey, body)
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"accepted":1`) {
		t.Fatalf("status = %d body = %s", rec.Code, rec.Body.String())
	}
	last := h.store.calls[len(h.store.calls)-1]
	if last.fn != "market_quotes" || last.keyID != "k-market" ||
		!strings.Contains(string(last.items), `"as_of":"2026-12-01T09:15:30+07:00"`) ||
		!strings.Contains(string(last.items), `"quotes":[`) {
		t.Fatalf("call = %+v items = %s", last, last.items)
	}
	if rec := h.do(http.MethodPost, "/market/quotes", marketKey, `{"as_of":"2026-12-01T09:16:00+07:00","quotes":[]}`); rec.Code != http.StatusOK {
		t.Fatalf("heartbeat status = %d", rec.Code)
	}
	if rec := h.do(http.MethodPost, "/market/quotes", marketKey, `{"as_of":"2026-12-01T09:16:00+07:00"}`); rec.Code != http.StatusBadRequest {
		t.Fatalf("missing quotes status = %d", rec.Code)
	}
	many := `{"as_of":"2026-12-01T09:16:00+07:00","quotes":[` + strings.Repeat(`{"code":"BBCA"},`, MaxQuotes) + `{"code":"BBCA"}]}`
	if rec := h.do(http.MethodPost, "/market/quotes", marketKey, many); rec.Code != http.StatusBadRequest {
		t.Fatalf("oversized batch status = %d", rec.Code)
	}
	if rec := h.do(http.MethodGet, "/market/quotes", marketKey, ""); rec.Code != http.StatusMethodNotAllowed {
		t.Fatalf("GET status = %d", rec.Code)
	}
}
