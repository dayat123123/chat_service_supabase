package exchange

import (
	"context"
	"fmt"
	"sync"
)

type flight[T any] struct {
	done  chan struct{}
	value T
	err   error
}

type group[K comparable, T any] struct {
	mu      sync.Mutex
	flights map[K]*flight[T]
}

func (g *group[K, T]) do(ctx context.Context, key K, fn func(context.Context) (T, error)) (T, bool, error) {
	g.mu.Lock()
	if f, ok := g.flights[key]; ok {
		g.mu.Unlock()
		value, err := f.wait(ctx)
		return value, true, err
	}
	if g.flights == nil {
		g.flights = map[K]*flight[T]{}
	}
	f := &flight[T]{done: make(chan struct{})}
	g.flights[key] = f
	g.mu.Unlock()
	go func() {
		runCtx, cancel := detach(ctx)
		defer cancel()
		defer func() {
			if r := recover(); r != nil {
				f.err = fmt.Errorf("resolve panicked: %v", r)
			}
			g.mu.Lock()
			delete(g.flights, key)
			g.mu.Unlock()
			close(f.done)
		}()
		f.value, f.err = fn(runCtx)
	}()
	value, err := f.wait(ctx)
	return value, false, err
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

func detach(ctx context.Context) (context.Context, context.CancelFunc) {
	detached := context.WithoutCancel(ctx)
	if deadline, ok := ctx.Deadline(); ok {
		return context.WithDeadline(detached, deadline)
	}
	return context.WithCancel(detached)
}
