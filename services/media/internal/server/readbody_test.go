package server

import (
	"io"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func TestReadBodyIsSizedFromContentLength(t *testing.T) {
	payload := strings.Repeat("a", 1<<20)
	src := strings.NewReader(payload)
	r := httptest.NewRequest("POST", "/", nil)
	w := httptest.NewRecorder()
	deadline := time.Now().Add(time.Minute)
	var body []byte
	allocs := testing.AllocsPerRun(5, func() {
		src.Reset(payload)
		r.Body, r.ContentLength = io.NopCloser(src), int64(len(payload))
		body, _ = readBody(w, r, 2<<20, deadline)
	})
	if string(body) != payload {
		t.Fatalf("len = %d", len(body))
	}
	if allocs > 8 {
		t.Fatalf("allocs = %.0f, the buffer must be sized once from Content-Length", allocs)
	}
}

func TestReadBodyStopsOneByteAfterTheLimit(t *testing.T) {
	r := httptest.NewRequest("POST", "/", strings.NewReader(strings.Repeat("a", 5000)))
	body, err := readBody(httptest.NewRecorder(), r, 1000, time.Now().Add(time.Second))
	if err != nil || len(body) != 1001 {
		t.Fatalf("len = %d err = %v", len(body), err)
	}
	r = httptest.NewRequest("POST", "/", strings.NewReader("xyz"))
	r.ContentLength = -1
	if body, err := readBody(httptest.NewRecorder(), r, 1000, time.Now().Add(time.Second)); err != nil || string(body) != "xyz" {
		t.Fatalf("body = %q err = %v", body, err)
	}
}
