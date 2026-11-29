package docker

import (
	"net/http"
	"testing"
)

func TestSocketTransportKeepsAnIdleConnectionPerWorker(t *testing.T) {
	c := New(Options{Socket: "/var/run/docker.sock"})
	transport, ok := c.http.Transport.(*http.Transport)
	if !ok || transport.MaxIdleConnsPerHost < 7 || transport.MaxIdleConns < transport.MaxIdleConnsPerHost {
		t.Fatalf("transport = %#v", c.http.Transport)
	}
}
