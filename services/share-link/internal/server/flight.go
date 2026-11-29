package server

import (
	"context"
	"fmt"
	"sync"

	"olt-social/share-link/internal/store"
)

type flight[T any] struct {
	done  chan struct{}
	value T
	err   error
}

func newFlight[T any]() *flight[T] {
	return &flight[T]{done: make(chan struct{})}
}

func (f *flight[T]) wait(ctx context.Context) (T, error) {
	select {
	case <-f.done:
		return f.value, f.err
	case <-ctx.Done():
		var zero T
		return zero, ctx.Err()
	}
}

type group[T any] struct {
	mu      sync.Mutex
	flights map[string]*flight[T]
}

func (g *group[T]) do(ctx context.Context, key string, fn func(context.Context) (T, error)) (T, error) {
	g.mu.Lock()
	f, ok := g.flights[key]
	if !ok {
		if g.flights == nil {
			g.flights = map[string]*flight[T]{}
		}
		f = newFlight[T]()
		g.flights[key] = f
		go func() {
			runCtx, cancel := detach(ctx)
			defer cancel()
			f.value, f.err = protect(func() (T, error) { return fn(runCtx) })
			g.mu.Lock()
			delete(g.flights, key)
			g.mu.Unlock()
			close(f.done)
		}()
	}
	g.mu.Unlock()
	return f.wait(ctx)
}

func protect[T any](fn func() (T, error)) (value T, err error) {
	defer func() {
		if r := recover(); r != nil {
			err = fmt.Errorf("%w: call panicked: %v", store.ErrUnavailable, r)
		}
	}()
	return fn()
}

func detach(ctx context.Context) (context.Context, context.CancelFunc) {
	detached := context.WithoutCancel(ctx)
	if deadline, ok := ctx.Deadline(); ok {
		return context.WithDeadline(detached, deadline)
	}
	return context.WithCancel(detached)
}
