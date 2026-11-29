package csadmin

import (
	"context"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

type gatedSource struct {
	record  Record
	reads   atomic.Int32
	entered chan struct{}
	gate    chan struct{}
}

func (g *gatedSource) Integration(context.Context) (Record, error) {
	g.reads.Add(1)
	g.entered <- struct{}{}
	<-g.gate
	return g.record, nil
}

func TestSessionIsServedWhileSettingsReload(t *testing.T) {
	var clock sync.Mutex
	now := time.Unix(1_800_000_000, 0)
	source := &fakeSource{record: active("http://10.0.0.5:8080", "web-cs")}
	p := NewProvider(ProviderOptions{Source: source, Key: newKey(t), TTL: 15 * time.Second})
	p.now = func() time.Time {
		clock.Lock()
		defer clock.Unlock()
		return now
	}
	first := p.Session(context.Background())
	gated := &gatedSource{record: active("http://10.0.0.6:8080", "web-cs"), entered: make(chan struct{}, 8), gate: make(chan struct{})}
	p.opts.Source = gated
	clock.Lock()
	now = now.Add(time.Minute)
	clock.Unlock()

	leader := make(chan *Session, 1)
	go func() { leader <- p.Session(context.Background()) }()
	<-gated.entered
	for range 5 {
		done := make(chan *Session, 1)
		go func() { done <- p.Session(context.Background()) }()
		select {
		case s := <-done:
			if s != first {
				t.Fatal("other requests must keep the current session during a reload")
			}
		case <-time.After(2 * time.Second):
			t.Fatal("a request blocked behind the settings reload")
		}
	}
	close(gated.gate)
	if s := <-leader; s == first || s.BaseURL() != "http://10.0.0.6:8080" {
		t.Fatalf("the reloading request must get the new session, got %q", s.BaseURL())
	}
	if got := gated.reads.Load(); got != 1 {
		t.Fatalf("reads = %d, want 1", got)
	}
	if p.Session(context.Background()).BaseURL() != "http://10.0.0.6:8080" {
		t.Fatal("the new session must be cached")
	}
}

func TestFirstSessionWaitsForOneSharedRead(t *testing.T) {
	gated := &gatedSource{record: active("http://10.0.0.5:8080", "web-cs"), entered: make(chan struct{}, 8), gate: make(chan struct{})}
	p := NewProvider(ProviderOptions{Source: gated, Key: newKey(t)})
	const n = 4
	sessions := make(chan *Session, n)
	for range n {
		go func() { sessions <- p.Session(context.Background()) }()
	}
	<-gated.entered
	time.Sleep(50 * time.Millisecond)
	select {
	case <-sessions:
		t.Fatal("without a session callers must wait for the first read")
	default:
	}
	close(gated.gate)
	var first *Session
	for range n {
		s := <-sessions
		if s == nil || !s.Configured() {
			t.Fatal("every waiter must get the configured session")
		}
		if first == nil {
			first = s
		} else if s != first {
			t.Fatal("waiters must share one session")
		}
	}
	if got := gated.reads.Load(); got != 1 {
		t.Fatalf("reads = %d, want 1", got)
	}
}

func TestRefreshWaitsForARunningReloadThenReadsAgain(t *testing.T) {
	gated := &gatedSource{record: active("http://10.0.0.5:8080", "web-cs"), entered: make(chan struct{}, 8), gate: make(chan struct{})}
	p := NewProvider(ProviderOptions{Source: gated, Key: newKey(t)})
	go p.Session(context.Background())
	<-gated.entered
	refreshed := make(chan struct{})
	go func() {
		p.Refresh(context.Background())
		close(refreshed)
	}()
	close(gated.gate)
	<-refreshed
	if got := gated.reads.Load(); got != 2 {
		t.Fatalf("reads = %d, want 2", got)
	}
}

type panicSource struct{}

func (panicSource) Integration(context.Context) (Record, error) {
	panic("boom")
}

func TestAPanickingReloadDoesNotWedgeTheProvider(t *testing.T) {
	p := NewProvider(ProviderOptions{Source: panicSource{}, Key: newKey(t)})
	func() {
		defer func() { _ = recover() }()
		p.Session(context.Background())
	}()
	p.opts.Source = &fakeSource{record: active("http://10.0.0.5:8080", "web-cs")}
	p.Refresh(context.Background())
	if !p.Session(context.Background()).Configured() {
		t.Fatal("a reload after a panic must still apply new settings")
	}
}
