package config

import (
	"crypto/rand"
	"encoding/hex"
	"errors"
	"fmt"
	"log/slog"
	"net/url"
	"os"
	"regexp"
	"strconv"
	"strings"
	"time"
)

var languages = regexp.MustCompile(`^[a-z_]{3,20}(\+[a-z_]{3,20}){0,4}$`)

type Config struct {
	Port              int
	LogLevel          slog.Level
	JWTSecret         []byte
	JWTIssuer         string
	PostgRESTURL      string
	StorageURL        string
	InstanceID        string
	Concurrency       int
	ClaimLimit        int
	Lease             time.Duration
	PollInterval      time.Duration
	RequestTimeout    time.Duration
	QRTimeout         time.Duration
	OCRTimeout        time.Duration
	HeartbeatInterval time.Duration
	ShutdownTimeout   time.Duration
	MaxImageBytes     int64
	TempDir           string
	TesseractBin      string
	ZbarBin           string
	OCRLanguages      string
}

func Load() (Config, error) {
	var errs []error
	concurrency := intEnv("CONCURRENCY", 2, &errs)
	cfg := Config{
		Port:              intEnv("PORT", 8080, &errs),
		JWTIssuer:         stringEnv("JWT_ISSUER", "supabase"),
		PostgRESTURL:      urlEnv("POSTGREST_URL", "http://rest:3000", &errs),
		StorageURL:        urlEnv("STORAGE_URL", "http://storage:5000", &errs),
		InstanceID:        stringEnv("INSTANCE_ID", hostname()+"-"+suffix()),
		Concurrency:       concurrency,
		ClaimLimit:        intEnv("CLAIM_LIMIT", concurrency, &errs),
		Lease:             durationEnv("LEASE", 2*time.Minute, &errs),
		PollInterval:      durationEnv("POLL_INTERVAL", 2*time.Second, &errs),
		RequestTimeout:    durationEnv("REQUEST_TIMEOUT", 15*time.Second, &errs),
		QRTimeout:         durationEnv("QR_TIMEOUT", 10*time.Second, &errs),
		OCRTimeout:        durationEnv("OCR_TIMEOUT", 20*time.Second, &errs),
		HeartbeatInterval: durationEnv("HEARTBEAT_INTERVAL", 30*time.Second, &errs),
		ShutdownTimeout:   durationEnv("SHUTDOWN_TIMEOUT", 45*time.Second, &errs),
		MaxImageBytes:     int64(intEnv("MAX_IMAGE_BYTES", 10<<20, &errs)),
		TempDir:           stringEnv("TEMP_DIR", os.TempDir()),
		TesseractBin:      stringEnv("TESSERACT_BIN", "tesseract"),
		ZbarBin:           stringEnv("ZBARIMG_BIN", "zbarimg"),
		OCRLanguages:      stringEnv("OCR_LANGUAGES", "ind+eng"),
		JWTSecret:         []byte(secretEnv("JWT_SECRET", &errs)),
	}
	if err := cfg.LogLevel.UnmarshalText([]byte(stringEnv("LOG_LEVEL", "info"))); err != nil {
		errs = append(errs, fmt.Errorf("LOG_LEVEL: %w", err))
	}
	rules := []struct {
		ok      bool
		message string
	}{
		{len(cfg.JWTSecret) >= 32, "JWT_SECRET must be at least 32 characters"},
		{cfg.Port >= 1 && cfg.Port <= 65535, "PORT must be a port number"},
		{len(cfg.InstanceID) <= 100, "INSTANCE_ID must be at most 100 characters"},
		{cfg.Concurrency >= 1 && cfg.Concurrency <= 16, "CONCURRENCY must be between 1 and 16"},
		{cfg.ClaimLimit >= 1 && cfg.ClaimLimit <= 50, "CLAIM_LIMIT must be between 1 and 50"},
		{within(cfg.Lease, 30*time.Second, 15*time.Minute), "LEASE must be between 30s and 15m"},
		{within(cfg.PollInterval, 500*time.Millisecond, time.Minute), "POLL_INTERVAL must be between 500ms and 1m"},
		{within(cfg.RequestTimeout, time.Second, 2*time.Minute), "REQUEST_TIMEOUT must be between 1s and 2m"},
		{within(cfg.QRTimeout, time.Second, time.Minute), "QR_TIMEOUT must be between 1s and 1m"},
		{within(cfg.OCRTimeout, time.Second, 5*time.Minute), "OCR_TIMEOUT must be between 1s and 5m"},
		{within(cfg.HeartbeatInterval, 5*time.Second, time.Minute), "HEARTBEAT_INTERVAL must be between 5s and 60s"},
		{within(cfg.ShutdownTimeout, time.Second, 10*time.Minute), "SHUTDOWN_TIMEOUT must be between 1s and 10m"},
		{cfg.MaxImageBytes >= 1<<20 && cfg.MaxImageBytes <= 50<<20, "MAX_IMAGE_BYTES must be between 1048576 and 52428800"},
		{languages.MatchString(cfg.OCRLanguages), "OCR_LANGUAGES must look like ind+eng"},
		{cfg.Lease >= cfg.JobBudget(), "LEASE must be at least 2 x REQUEST_TIMEOUT + QR_TIMEOUT + OCR_TIMEOUT + 15s"},
	}
	for _, rule := range rules {
		if !rule.ok {
			errs = append(errs, errors.New(rule.message))
		}
	}
	return cfg, errors.Join(errs...)
}

func (c Config) JobBudget() time.Duration {
	return 2*c.RequestTimeout + c.QRTimeout + c.OCRTimeout + 15*time.Second
}

func within(v, lo, hi time.Duration) bool {
	return v >= lo && v <= hi
}

func hostname() string {
	name, err := os.Hostname()
	if err != nil || strings.TrimSpace(name) == "" {
		return "image-signals"
	}
	return name
}

func suffix() string {
	b := make([]byte, 3)
	_, _ = rand.Read(b)
	return hex.EncodeToString(b)
}

func stringEnv(key, fallback string) string {
	if v := strings.TrimSpace(os.Getenv(key)); v != "" {
		return v
	}
	return fallback
}

func intEnv(key string, fallback int, errs *[]error) int {
	raw := strings.TrimSpace(os.Getenv(key))
	if raw == "" {
		return fallback
	}
	v, err := strconv.Atoi(raw)
	if err != nil {
		*errs = append(*errs, fmt.Errorf("%s must be a whole number", key))
		return fallback
	}
	return v
}

func durationEnv(key string, fallback time.Duration, errs *[]error) time.Duration {
	raw := strings.TrimSpace(os.Getenv(key))
	if raw == "" {
		return fallback
	}
	v, err := time.ParseDuration(raw)
	if err != nil {
		*errs = append(*errs, fmt.Errorf("%s must be a duration such as 15s", key))
		return fallback
	}
	return v
}

func urlEnv(key, fallback string, errs *[]error) string {
	raw := stringEnv(key, fallback)
	u, err := url.Parse(raw)
	if err != nil || (u.Scheme != "http" && u.Scheme != "https") || u.Host == "" {
		*errs = append(*errs, fmt.Errorf("%s must be an http(s) URL", key))
		return ""
	}
	return strings.TrimSuffix(raw, "/")
}

func secretEnv(key string, errs *[]error) string {
	if path := os.Getenv(key + "_FILE"); path != "" {
		data, err := os.ReadFile(path)
		if err != nil {
			*errs = append(*errs, fmt.Errorf("%s_FILE could not be read", key))
			return ""
		}
		return strings.TrimSpace(string(data))
	}
	return os.Getenv(key)
}
