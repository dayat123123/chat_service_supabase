package fcm

import (
	"net/http"
	"testing"
)

func TestClientKeepsAnIdleConnectionPerSender(t *testing.T) {
	c := New(Options{Connections: 20})
	transport, ok := c.http.Transport.(*http.Transport)
	if !ok || transport.MaxIdleConnsPerHost != 20 {
		t.Fatalf("transport = %#v", c.http.Transport)
	}
}
