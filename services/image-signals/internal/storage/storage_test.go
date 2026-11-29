package storage

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"
)

func client(t *testing.T, handler http.HandlerFunc) *Client {
	t.Helper()
	srv := httptest.NewServer(handler)
	t.Cleanup(srv.Close)
	return New(srv.URL, []byte(strings.Repeat("s", 40)), "supabase", 2*time.Second, 2)
}

func TestDownloadFetchesTheAuthenticatedObject(t *testing.T) {
	var (
		mu         sync.Mutex
		path, auth string
	)
	c := client(t, func(w http.ResponseWriter, r *http.Request) {
		mu.Lock()
		path, auth = r.URL.EscapedPath(), r.Header.Get("Authorization")
		mu.Unlock()
		_, _ = w.Write([]byte("image-bytes"))
	})
	data, err := c.Download(context.Background(), "attachments", "rooms/r 1/u/foto #1.jpg", 1<<20)
	if err != nil {
		t.Fatal(err)
	}
	mu.Lock()
	defer mu.Unlock()
	if string(data) != "image-bytes" {
		t.Fatalf("data = %q", data)
	}
	if path != "/object/authenticated/attachments/rooms/r%201/u/foto%20%231.jpg" || !strings.HasPrefix(auth, "Bearer ey") {
		t.Fatalf("path = %s, auth = %q", path, auth)
	}
}

func TestDownloadMapsStatusesAndLimits(t *testing.T) {
	cases := map[string]struct {
		handler http.HandlerFunc
		want    error
	}{
		"missing": {func(w http.ResponseWriter, _ *http.Request) {
			http.Error(w, `{"error":"not_found"}`, http.StatusNotFound)
		}, ErrNotFound},
		"bad request": {func(w http.ResponseWriter, _ *http.Request) {
			http.Error(w, `{"statusCode":"404","error":"not_found"}`, http.StatusBadRequest)
		}, ErrNotFound},
		"server error": {func(w http.ResponseWriter, _ *http.Request) {
			http.Error(w, "boom", http.StatusBadGateway)
		}, ErrUnavailable},
		"declared too large": {func(w http.ResponseWriter, _ *http.Request) {
			w.Header().Set("Content-Length", strconv.Itoa(2048))
			_, _ = w.Write(make([]byte, 2048))
		}, ErrTooLarge},
		"streamed too large": {func(w http.ResponseWriter, _ *http.Request) {
			w.(http.Flusher).Flush()
			_, _ = w.Write(make([]byte, 4096))
		}, ErrTooLarge},
		"redirect": {func(w http.ResponseWriter, r *http.Request) {
			http.Redirect(w, r, "http://example.invalid/", http.StatusFound)
		}, ErrUnavailable},
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			_, err := client(t, tc.handler).Download(context.Background(), "attachments", "posts/u/a.png", 1024)
			if !errors.Is(err, tc.want) {
				t.Fatalf("err = %v, want %v", err, tc.want)
			}
		})
	}
}

func TestDownloadKeepsTheTimeoutCause(t *testing.T) {
	c := client(t, func(w http.ResponseWriter, r *http.Request) {
		<-r.Context().Done()
	})
	ctx, cancel := context.WithTimeout(context.Background(), 50*time.Millisecond)
	defer cancel()
	_, err := c.Download(ctx, "attachments", "posts/u/a.png", 1024)
	if !errors.Is(err, ErrUnavailable) || !errors.Is(err, context.DeadlineExceeded) {
		t.Fatalf("err = %v", err)
	}
}

func TestPingChecksStorageStatus(t *testing.T) {
	c := client(t, func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/status" {
			http.NotFound(w, r)
		}
	})
	if err := c.Ping(context.Background()); err != nil {
		t.Fatal(err)
	}
}
