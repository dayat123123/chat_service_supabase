package storage

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"time"

	"olt-social/image-signals/internal/jwt"
)

const maxDrain = 4 << 10

var (
	ErrNotFound    = errors.New("object not found")
	ErrTooLarge    = errors.New("object too large")
	ErrUnavailable = errors.New("storage unavailable")
)

type Client struct {
	baseURL string
	secret  []byte
	issuer  string
	http    *http.Client
	now     func() time.Time
}

func New(baseURL string, jwtSecret []byte, issuer string, timeout time.Duration, connections int) *Client {
	transport := http.DefaultTransport.(*http.Transport).Clone()
	transport.MaxIdleConnsPerHost = max(connections, 2)
	return &Client{
		baseURL: baseURL,
		secret:  jwtSecret,
		issuer:  issuer,
		http: &http.Client{
			Timeout:   timeout,
			Transport: transport,
			CheckRedirect: func(*http.Request, []*http.Request) error {
				return http.ErrUseLastResponse
			},
		},
		now: time.Now,
	}
}

func (c *Client) Download(ctx context.Context, bucket, name string, limit int64) ([]byte, error) {
	token, err := jwt.ServiceRole(c.secret, c.issuer, c.now())
	if err != nil {
		return nil, err
	}
	endpoint := c.baseURL + "/object/authenticated/" + url.PathEscape(bucket) + "/" + escapePath(name)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("Authorization", "Bearer "+token)
	resp, err := c.http.Do(req)
	if err != nil {
		return nil, fmt.Errorf("%w: %w", ErrUnavailable, transportError(err))
	}
	defer resp.Body.Close()
	switch {
	case resp.StatusCode == http.StatusNotFound || resp.StatusCode == http.StatusBadRequest:
		drain(resp.Body)
		return nil, ErrNotFound
	case resp.StatusCode >= 300:
		drain(resp.Body)
		return nil, fmt.Errorf("%w: status %d", ErrUnavailable, resp.StatusCode)
	}
	if resp.ContentLength > limit {
		drain(resp.Body)
		return nil, ErrTooLarge
	}
	data, err := io.ReadAll(io.LimitReader(resp.Body, limit+1))
	if err != nil {
		return nil, fmt.Errorf("%w: read: %w", ErrUnavailable, transportError(err))
	}
	if int64(len(data)) > limit {
		drain(resp.Body)
		return nil, ErrTooLarge
	}
	return data, nil
}

func (c *Client) Ping(ctx context.Context) error {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, c.baseURL+"/status", nil)
	if err != nil {
		return err
	}
	resp, err := c.http.Do(req)
	if err != nil {
		return transportError(err)
	}
	drain(resp.Body)
	resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return fmt.Errorf("storage status %d", resp.StatusCode)
	}
	return nil
}

func drain(body io.Reader) {
	_, _ = io.CopyN(io.Discard, body, maxDrain)
}

func escapePath(path string) string {
	parts := strings.Split(path, "/")
	for i, part := range parts {
		parts[i] = url.PathEscape(part)
	}
	return strings.Join(parts, "/")
}

func transportError(err error) error {
	var urlErr *url.Error
	if errors.As(err, &urlErr) {
		return urlErr.Err
	}
	return err
}
