package worker

import (
	"context"
	"io"
	"log/slog"
	"strconv"
	"testing"
	"time"

	"olt-social/link-preview/internal/store"
)

func batchingWorker(fs *fakeStore, window time.Duration) *Worker {
	w := New(Options{Store: fs, Log: slog.New(slog.NewTextHandler(io.Discard, nil)), Instance: "lp-test"})
	w.reportWindow = window
	return w
}

func (s *fakeStore) batchSizes() []int {
	s.mu.Lock()
	defer s.mu.Unlock()
	sizes := make([]int, 0, len(s.reports))
	for _, batch := range s.reports {
		sizes = append(sizes, len(batch))
	}
	return sizes
}

func TestReportsAreBatchedUpToTheLimit(t *testing.T) {
	fs := &fakeStore{}
	w := batchingWorker(fs, time.Hour)
	outcomes := make(chan store.Result, 2*reportBatch+3)
	done := make(chan struct{})
	go w.batchReports(context.Background(), outcomes, done)
	for i := range 2*reportBatch + 3 {
		outcomes <- store.Result{URLHash: strconv.Itoa(i), Status: store.StatusOK}
	}
	close(outcomes)
	<-done
	sizes := fs.batchSizes()
	if len(sizes) != 3 || sizes[0] != reportBatch || sizes[1] != reportBatch || sizes[2] != 3 {
		t.Fatalf("batch sizes = %v", sizes)
	}
}

func TestPartialBatchIsReportedAfterTheWindow(t *testing.T) {
	fs := &fakeStore{}
	w := batchingWorker(fs, 20*time.Millisecond)
	outcomes := make(chan store.Result, 4)
	done := make(chan struct{})
	go w.batchReports(context.Background(), outcomes, done)
	outcomes <- store.Result{URLHash: "a", Status: store.StatusOK}
	outcomes <- store.Result{URLHash: "b", Status: store.StatusFailed}
	deadline := time.Now().Add(2 * time.Second)
	for len(fs.batchSizes()) == 0 && time.Now().Before(deadline) {
		time.Sleep(5 * time.Millisecond)
	}
	if sizes := fs.batchSizes(); len(sizes) != 1 || sizes[0] != 2 {
		t.Fatalf("batch sizes before close = %v", sizes)
	}
	outcomes <- store.Result{URLHash: "c", Status: store.StatusOK}
	close(outcomes)
	<-done
	if sizes := fs.batchSizes(); len(sizes) != 2 || sizes[1] != 1 {
		t.Fatalf("batch sizes = %v", sizes)
	}
}

func TestRoundEndsWithoutWaitingForTheWindow(t *testing.T) {
	e := newEnv(t, site(t, nil))
	fs := &fakeStore{batches: [][]store.Entry{{
		{URLHash: "a", URL: e.base + "/status/404"},
		{URLHash: "b", URL: e.base + "/status/410"},
		{URLHash: "c", URL: "http://10.0.0.1/"},
	}}}
	e.worker.opts.Store = fs
	e.worker.reportWindow = time.Hour
	started := time.Now()
	if _, err := e.worker.round(context.Background(), context.Background()); err != nil {
		t.Fatal(err)
	}
	if took := time.Since(started); took > 10*time.Second {
		t.Fatalf("round took %s", took)
	}
	if sizes := fs.batchSizes(); len(sizes) != 1 || sizes[0] != 3 {
		t.Fatalf("batch sizes = %v", sizes)
	}
}
