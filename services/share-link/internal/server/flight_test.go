package server

import (
	"context"
	"net/http"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"olt-social/share-link/internal/store"
)

type gatedSource struct {
	*fakeSource
	gate     chan struct{}
	entered  chan struct{}
	settings atomic.Int32
	previews atomic.Int32
}

func newGatedSource(src *fakeSource) *gatedSource {
	return &gatedSource{fakeSource: src, gate: make(chan struct{}), entered: make(chan struct{}, 64)}
}

func (g *gatedSource) Settings(ctx context.Context) (store.Settings, error) {
	g.settings.Add(1)
	g.entered <- struct{}{}
	<-g.gate
	return g.fakeSource.Settings(ctx)
}

func (g *gatedSource) Preview(ctx context.Context, code string) (store.Preview, error) {
	g.previews.Add(1)
	g.entered <- struct{}{}
	<-g.gate
	return g.fakeSource.Preview(ctx, code)
}

func TestSettingsRefreshServesCachedCopyWithoutBlocking(t *testing.T) {
	now := time.Unix(1_800_000_000, 0)
	var clock sync.Mutex
	src := &fakeSource{settings: readySettings(), previews: map[string]store.Preview{code: publicPost()}}
	s := newServer(src)
	s.opts.Now = func() time.Time {
		clock.Lock()
		defer clock.Unlock()
		return now
	}
	if rec := get(t, s, http.MethodGet, "/.well-known/assetlinks.json"); rec.Code != http.StatusOK {
		t.Fatalf("warm status = %d", rec.Code)
	}
	gated := newGatedSource(src)
	s.opts.Source = gated
	clock.Lock()
	now = now.Add(time.Minute)
	clock.Unlock()

	leader := make(chan int, 1)
	go func() {
		leader <- get(t, s, http.MethodGet, "/.well-known/assetlinks.json").Code
	}()
	<-gated.entered
	for range 5 {
		done := make(chan int, 1)
		go func() { done <- get(t, s, http.MethodGet, "/.well-known/assetlinks.json").Code }()
		select {
		case status := <-done:
			if status != http.StatusOK {
				t.Fatalf("cached status = %d", status)
			}
		case <-time.After(2 * time.Second):
			t.Fatal("a request blocked behind the settings refresh")
		}
	}
	close(gated.gate)
	if status := <-leader; status != http.StatusOK {
		t.Fatalf("leader status = %d", status)
	}
	if got := gated.settings.Load(); got != 1 {
		t.Fatalf("settings calls = %d, want 1", got)
	}
}

func TestSettingsFailureBacksOffWhileStaleCopyIsUsable(t *testing.T) {
	now := time.Unix(1_800_000_000, 0)
	src := &fakeSource{settings: readySettings()}
	s := newServer(src)
	s.opts.Now = func() time.Time { return now }
	get(t, s, http.MethodGet, "/.well-known/assetlinks.json")
	src.settingsErr = store.ErrUnavailable
	now = now.Add(time.Minute)
	for range 5 {
		if rec := get(t, s, http.MethodGet, "/.well-known/assetlinks.json"); rec.Code != http.StatusOK {
			t.Fatalf("stale status = %d", rec.Code)
		}
		now = now.Add(500 * time.Millisecond)
	}
	if got := src.count("settings"); got != 2 {
		t.Fatalf("settings calls during backoff = %d, want 2", got)
	}
	now = now.Add(settingsRetry)
	get(t, s, http.MethodGet, "/.well-known/assetlinks.json")
	if got := src.count("settings"); got != 3 {
		t.Fatalf("settings calls after backoff = %d, want 3", got)
	}
	src.settingsErr = nil
	now = now.Add(settingsRetry)
	get(t, s, http.MethodGet, "/.well-known/assetlinks.json")
	get(t, s, http.MethodGet, "/.well-known/assetlinks.json")
	if got := src.count("settings"); got != 4 {
		t.Fatalf("settings calls after recovery = %d, want 4", got)
	}
}

func TestSettingsWithoutCacheRetryEveryRequest(t *testing.T) {
	src := &fakeSource{settingsErr: store.ErrUnavailable}
	s := newServer(src)
	for range 3 {
		if rec := get(t, s, http.MethodGet, "/.well-known/assetlinks.json"); rec.Code != http.StatusServiceUnavailable {
			t.Fatalf("status = %d", rec.Code)
		}
	}
	if got := src.count("settings"); got != 3 {
		t.Fatalf("settings calls = %d, want 3", got)
	}
	src.settingsErr = nil
	src.settings = readySettings()
	if rec := get(t, s, http.MethodGet, "/.well-known/assetlinks.json"); rec.Code != http.StatusOK {
		t.Fatalf("recovered status = %d", rec.Code)
	}
}

func TestConcurrentPreviewMissesShareOneFetch(t *testing.T) {
	src := &fakeSource{settings: readySettings(), previews: map[string]store.Preview{code: publicPost()}}
	s := newServer(src)
	get(t, s, http.MethodGet, "/.well-known/assetlinks.json")
	gated := newGatedSource(src)
	s.opts.Source = gated
	const n = 8
	statuses := make(chan int, n)
	for range n {
		go func() { statuses <- get(t, s, http.MethodGet, "/p/"+code).Code }()
	}
	<-gated.entered
	time.Sleep(50 * time.Millisecond)
	close(gated.gate)
	for range n {
		if status := <-statuses; status != http.StatusOK {
			t.Fatalf("status = %d", status)
		}
	}
	if got := gated.previews.Load(); got != 1 {
		t.Fatalf("preview calls = %d, want 1", got)
	}
}

func TestGroupWaiterGivesUpWithItsOwnContext(t *testing.T) {
	var g group[int]
	release := make(chan struct{})
	started := make(chan struct{})
	go func() {
		_, _ = g.do(context.Background(), "k", func(context.Context) (int, error) {
			close(started)
			<-release
			return 7, nil
		})
	}()
	<-started
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Millisecond)
	defer cancel()
	if _, err := g.do(ctx, "k", func(context.Context) (int, error) { return 0, nil }); err == nil {
		t.Fatal("a waiter must stop when its context ends")
	}
	close(release)
	value, err := g.do(context.Background(), "k", func(context.Context) (int, error) { return 9, nil })
	if err != nil || (value != 7 && value != 9) {
		t.Fatalf("value = %d err = %v", value, err)
	}
}
