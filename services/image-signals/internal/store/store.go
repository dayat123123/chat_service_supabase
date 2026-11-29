package store

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strings"
	"time"
	"unicode/utf8"

	"olt-social/image-signals/internal/heartbeat"
	"olt-social/image-signals/internal/jwt"
)

const (
	maxResponse = 1 << 20
	maxError    = 500

	StatusDone    = "done"
	StatusRetry   = "retry"
	StatusFailed  = "failed"
	StatusIgnored = "ignored"
)

type Job struct {
	ID       int64  `json:"id"`
	Bucket   string `json:"bucket"`
	Name     string `json:"name"`
	Attempts int    `json:"attempts"`
}

type Settings struct {
	Enabled    bool `json:"enabled"`
	OCR        bool `json:"ocr"`
	QR         bool `json:"qr"`
	Duplicates bool `json:"duplicates"`
	Blocklist  bool `json:"blocklist"`
}

type Claim struct {
	Jobs   []Job    `json:"jobs"`
	Config Settings `json:"config"`
}

type Result struct {
	PHash string
	Text  string
	QR    []string
	Error string
}

type Outcome struct {
	Status  string   `json:"status"`
	Held    bool     `json:"held"`
	Reasons []string `json:"reasons"`
}

type PostgREST struct {
	baseURL string
	secret  []byte
	issuer  string
	http    *http.Client
	now     func() time.Time
}

func NewPostgREST(baseURL string, jwtSecret []byte, issuer string, timeout time.Duration, connections int) *PostgREST {
	transport := http.DefaultTransport.(*http.Transport).Clone()
	transport.MaxIdleConnsPerHost = max(connections, 2)
	return &PostgREST{
		baseURL: baseURL,
		secret:  jwtSecret,
		issuer:  issuer,
		http:    &http.Client{Timeout: timeout, Transport: transport},
		now:     time.Now,
	}
}

func (p *PostgREST) Claim(ctx context.Context, instance string, limit int, lease time.Duration) (Claim, error) {
	var claim Claim
	args := map[string]any{"p_instance": instance, "p_limit": limit, "p_lease_seconds": seconds(lease)}
	if err := p.rpc(ctx, "media_signals_claim", args, &claim); err != nil {
		return Claim{}, err
	}
	return claim, nil
}

func (p *PostgREST) Report(ctx context.Context, id int64, result Result) (Outcome, error) {
	payload := map[string]any{"error": clip(result.Error, 300)}
	if result.Error == "" {
		qr := result.QR
		if qr == nil {
			qr = []string{}
		}
		payload = map[string]any{"phash": result.PHash, "text": result.Text, "qr": qr, "error": nil}
	}
	var outcome Outcome
	if err := p.rpc(ctx, "media_signals_report", map[string]any{"p_id": id, "p_result": payload}, &outcome); err != nil {
		return Outcome{}, err
	}
	if outcome.Status == "" {
		return Outcome{}, errors.New("rpc media_signals_report: reply without status")
	}
	return outcome, nil
}

func (p *PostgREST) Heartbeat(ctx context.Context, beat heartbeat.Beat) error {
	detail := beat.Detail
	if detail == nil {
		detail = map[string]any{}
	}
	var discard json.RawMessage
	return p.rpc(ctx, "service_heartbeat", map[string]any{
		"p_service":    beat.Service,
		"p_instance":   beat.Instance,
		"p_version":    beat.Version,
		"p_started_at": beat.StartedAt.UTC().Format(time.RFC3339),
		"p_status":     beat.Status,
		"p_error":      nullable(clip(beat.Error, maxError)),
		"p_detail":     detail,
	}, &discard)
}

func (p *PostgREST) Ping(ctx context.Context) error {
	req, err := http.NewRequestWithContext(ctx, http.MethodHead, p.baseURL+"/", nil)
	if err != nil {
		return err
	}
	resp, err := p.http.Do(req)
	if err != nil {
		return err
	}
	resp.Body.Close()
	if resp.StatusCode >= 500 {
		return fmt.Errorf("postgrest status %d", resp.StatusCode)
	}
	return nil
}

func (p *PostgREST) rpc(ctx context.Context, fn string, args map[string]any, out any) error {
	body, err := json.Marshal(args)
	if err != nil {
		return err
	}
	token, err := jwt.ServiceRole(p.secret, p.issuer, p.now())
	if err != nil {
		return err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, p.baseURL+"/rpc/"+fn, bytes.NewReader(body))
	if err != nil {
		return err
	}
	req.Header.Set("Authorization", "Bearer "+token)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Accept", "application/json")
	req.Header.Set("Content-Profile", "public")
	req.Header.Set("Accept-Profile", "public")
	resp, err := p.http.Do(req)
	if err != nil {
		return fmt.Errorf("rpc %s: %w", fn, err)
	}
	defer resp.Body.Close()
	data, err := io.ReadAll(io.LimitReader(resp.Body, maxResponse+1))
	if err != nil {
		return fmt.Errorf("rpc %s: read response: %w", fn, err)
	}
	if resp.StatusCode >= 300 {
		return fmt.Errorf("rpc %s: status %d%s", fn, resp.StatusCode, reason(data))
	}
	if len(data) > maxResponse {
		return fmt.Errorf("rpc %s: response larger than %d MiB", fn, maxResponse>>20)
	}
	if len(bytes.TrimSpace(data)) == 0 {
		return nil
	}
	if err := json.Unmarshal(data, out); err != nil {
		return fmt.Errorf("rpc %s: decode response: %w", fn, err)
	}
	return nil
}

func reason(data []byte) string {
	var body struct {
		Code    string `json:"code"`
		Message string `json:"message"`
	}
	if json.Unmarshal(data, &body) != nil || strings.TrimSpace(body.Message) == "" {
		return ""
	}
	message := clip(body.Message, 200)
	if body.Code != "" {
		return ": " + body.Code + " " + message
	}
	return ": " + message
}

func clip(s string, n int) string {
	s = strings.TrimSpace(s)
	if utf8.RuneCountInString(s) <= n {
		return s
	}
	return string([]rune(s)[:n])
}

func nullable(s string) *string {
	if s == "" {
		return nil
	}
	return &s
}

func seconds(d time.Duration) int {
	return int((d + time.Second - 1) / time.Second)
}
