package exchange

import (
	"context"
	"errors"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"olt-social/auth-bridge/internal/olt"
)

type gatedVerifier struct {
	calls   atomic.Int32
	entered chan struct{}
	gate    chan struct{}
	err     error
}

func (v *gatedVerifier) Verify(ctx context.Context, token string) (olt.User, error) {
	v.calls.Add(1)
	v.entered <- struct{}{}
	<-v.gate
	if v.err != nil {
		return olt.User{}, v.err
	}
	return olt.MockVerifier{}.Verify(ctx, token)
}

type lockedStore struct {
	mu    sync.Mutex
	calls int
}

func (s *lockedStore) UpsertProfile(_ context.Context, in ProfileInput) (Profile, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.calls++
	return Profile{ID: in.ID, OLTUserID: in.OLTUserID, Username: in.Username}, nil
}

type outcome struct {
	id     Identity
	cached bool
	err    error
}

func resolveConcurrently(t *testing.T, svc *Service, verifier *gatedVerifier, n int, token string) []outcome {
	t.Helper()
	results := make(chan outcome, n)
	for range n {
		go func() {
			id, cached, err := svc.Resolve(context.Background(), token)
			results <- outcome{id, cached, err}
		}()
	}
	<-verifier.entered
	time.Sleep(50 * time.Millisecond)
	close(verifier.gate)
	out := make([]outcome, 0, n)
	for range n {
		out = append(out, <-results)
	}
	return out
}

func TestConcurrentExchangesForOneTokenVerifyOnce(t *testing.T) {
	verifier := &gatedVerifier{entered: make(chan struct{}, 16), gate: make(chan struct{})}
	store := &lockedStore{}
	svc := NewService(verifier, store, nil, 0)
	out := resolveConcurrently(t, svc, verifier, 6, "mock:1001:budi_santoso")
	fresh := 0
	for _, o := range out {
		if o.err != nil || o.id.Profile.OLTUserID != "1001" {
			t.Fatalf("outcome = %+v", o)
		}
		if !o.cached {
			fresh++
		}
	}
	if fresh != 1 {
		t.Fatalf("fresh results = %d, want 1 (the others share it)", fresh)
	}
	if got := verifier.calls.Load(); got != 1 || store.calls != 1 {
		t.Fatalf("verify calls = %d upserts = %d", got, store.calls)
	}
}

func TestConcurrentExchangesShareTheFailure(t *testing.T) {
	verifier := &gatedVerifier{entered: make(chan struct{}, 16), gate: make(chan struct{}), err: olt.ErrInvalidToken}
	svc := NewService(verifier, &lockedStore{}, NewMemoryCache(), time.Minute)
	for _, o := range resolveConcurrently(t, svc, verifier, 4, "mock:1001:budi_santoso") {
		if !errors.Is(o.err, olt.ErrInvalidToken) || o.cached {
			t.Fatalf("outcome = %+v", o)
		}
	}
	if got := verifier.calls.Load(); got != 1 {
		t.Fatalf("verify calls = %d", got)
	}
}

func TestDifferentTokensAreNotCoalesced(t *testing.T) {
	verifier := &gatedVerifier{entered: make(chan struct{}, 16), gate: make(chan struct{})}
	svc := NewService(verifier, &lockedStore{}, nil, 0)
	results := make(chan error, 2)
	for _, token := range []string{"mock:1001:budi_santoso", "mock:1002:sari"} {
		go func() {
			_, _, err := svc.Resolve(context.Background(), token)
			results <- err
		}()
	}
	<-verifier.entered
	<-verifier.entered
	close(verifier.gate)
	for range 2 {
		if err := <-results; err != nil {
			t.Fatal(err)
		}
	}
}

func TestWaiterStopsWhenItsRequestEnds(t *testing.T) {
	verifier := &gatedVerifier{entered: make(chan struct{}, 16), gate: make(chan struct{})}
	svc := NewService(verifier, &lockedStore{}, nil, 0)
	go func() { _, _, _ = svc.Resolve(context.Background(), "mock:1001:budi_santoso") }()
	<-verifier.entered
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Millisecond)
	defer cancel()
	if _, _, err := svc.Resolve(ctx, "mock:1001:budi_santoso"); !errors.Is(err, context.DeadlineExceeded) {
		t.Fatalf("err = %v", err)
	}
	close(verifier.gate)
}
