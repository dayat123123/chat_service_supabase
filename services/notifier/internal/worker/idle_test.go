package worker

import (
	"sync/atomic"
	"testing"
	"time"
)

func TestWorkerBacksOffWhileTheQueueIsEmpty(t *testing.T) {
	store := &fakeStore{creds: usable, queued: func() int { return 0 }}
	w := newWorker(store, newSender(always(delivered)), nil)
	w.idleMax = 160 * time.Millisecond
	start(t, w)
	time.Sleep(600 * time.Millisecond)
	claims, _, _ := store.state()
	if claims < 2 || claims > 12 {
		t.Fatalf("claims on an empty queue = %d, want the poll to slow down", claims)
	}
}

func TestWorkerClaimsRightAwayWhenTheHeartbeatSeesQueuedJobs(t *testing.T) {
	var queued atomic.Int32
	store := &fakeStore{creds: usable, queued: func() int { return int(queued.Load()) }}
	w := newWorker(store, newSender(always(delivered)), func(o *Options) {
		o.PollInterval = time.Hour
	})
	start(t, w)
	eventually(t, "the first claim", func() bool {
		claims, _, _ := store.state()
		return claims == 1
	})
	time.Sleep(50 * time.Millisecond)
	if claims, _, _ := store.state(); claims != 1 {
		t.Fatalf("claims while idle = %d", claims)
	}
	store.enqueue(jobs(1, 2))
	queued.Store(2)
	notify(w.kick)
	eventually(t, "the queued jobs to be sent", reportCount(store))
}

func TestWorkerIdleWaitStartsAtThePollIntervalAgainAfterWork(t *testing.T) {
	store := &fakeStore{creds: usable, queued: func() int { return 0 }}
	w := newWorker(store, newSender(always(delivered)), func(o *Options) {
		o.PollInterval = 20 * time.Millisecond
	})
	w.idleMax = time.Hour
	start(t, w)
	time.Sleep(400 * time.Millisecond)
	store.enqueue(jobs(1))
	eventually(t, "the job to be sent", reportCount(store))
	before, _, _ := store.state()
	time.Sleep(150 * time.Millisecond)
	after, _, _ := store.state()
	if after-before < 2 {
		t.Fatalf("claims after work = %d, the idle wait must restart at the poll interval", after-before)
	}
}
