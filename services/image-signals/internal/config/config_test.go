package config

import (
	"log/slog"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"
)

var keys = []string{
	"PORT", "LOG_LEVEL", "JWT_SECRET", "JWT_SECRET_FILE", "JWT_ISSUER", "POSTGREST_URL", "STORAGE_URL", "INSTANCE_ID",
	"CONCURRENCY", "CLAIM_LIMIT", "LEASE", "POLL_INTERVAL", "REQUEST_TIMEOUT", "QR_TIMEOUT", "OCR_TIMEOUT",
	"HEARTBEAT_INTERVAL", "SHUTDOWN_TIMEOUT", "MAX_IMAGE_BYTES", "TEMP_DIR", "TESSERACT_BIN", "ZBARIMG_BIN",
	"OCR_LANGUAGES",
}

func clearEnv(t *testing.T) {
	t.Helper()
	for _, key := range keys {
		t.Setenv(key, "")
	}
}

func TestLoadUsesDefaults(t *testing.T) {
	clearEnv(t)
	t.Setenv("JWT_SECRET", strings.Repeat("s", 40))
	cfg, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	host, _ := os.Hostname()
	if !strings.HasPrefix(cfg.InstanceID, host+"-") || len(cfg.InstanceID) != len(host)+7 {
		t.Fatalf("instance = %q", cfg.InstanceID)
	}
	cfg.InstanceID = ""
	want := Config{
		Port:              8080,
		LogLevel:          slog.LevelInfo,
		JWTIssuer:         "supabase",
		PostgRESTURL:      "http://rest:3000",
		StorageURL:        "http://storage:5000",
		Concurrency:       2,
		ClaimLimit:        2,
		Lease:             2 * time.Minute,
		PollInterval:      2 * time.Second,
		RequestTimeout:    15 * time.Second,
		QRTimeout:         10 * time.Second,
		OCRTimeout:        20 * time.Second,
		HeartbeatInterval: 30 * time.Second,
		ShutdownTimeout:   45 * time.Second,
		MaxImageBytes:     10 << 20,
		TempDir:           os.TempDir(),
		TesseractBin:      "tesseract",
		ZbarBin:           "zbarimg",
		OCRLanguages:      "ind+eng",
	}
	if string(cfg.JWTSecret) != strings.Repeat("s", 40) {
		t.Fatal("secret not loaded")
	}
	cfg.JWTSecret = nil
	if !reflect.DeepEqual(cfg, want) {
		t.Fatalf("cfg = %+v\nwant %+v", cfg, want)
	}
	if cfg.JobBudget() > cfg.Lease {
		t.Fatalf("budget %s exceeds lease %s", cfg.JobBudget(), cfg.Lease)
	}
}

func TestClaimLimitFollowsConcurrency(t *testing.T) {
	clearEnv(t)
	t.Setenv("JWT_SECRET", strings.Repeat("s", 40))
	t.Setenv("CONCURRENCY", "6")
	cfg, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	if cfg.Concurrency != 6 || cfg.ClaimLimit != 6 {
		t.Fatalf("concurrency = %d, claim limit = %d", cfg.Concurrency, cfg.ClaimLimit)
	}
}

func TestLoadReadsOverridesAndSecretFiles(t *testing.T) {
	clearEnv(t)
	secret := filepath.Join(t.TempDir(), "jwt_secret")
	_ = os.WriteFile(secret, []byte(strings.Repeat("k", 40)+"\n"), 0o600)
	t.Setenv("JWT_SECRET_FILE", secret)
	t.Setenv("INSTANCE_ID", "is-1")
	t.Setenv("CLAIM_LIMIT", "4")
	t.Setenv("OCR_TIMEOUT", "30s")
	t.Setenv("LEASE", "3m")
	t.Setenv("OCR_LANGUAGES", "eng")
	t.Setenv("LOG_LEVEL", "debug")
	cfg, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	if string(cfg.JWTSecret) != strings.Repeat("k", 40) || cfg.InstanceID != "is-1" || cfg.ClaimLimit != 4 ||
		cfg.OCRTimeout != 30*time.Second || cfg.Lease != 3*time.Minute || cfg.OCRLanguages != "eng" ||
		cfg.LogLevel != slog.LevelDebug {
		t.Fatalf("cfg = %+v", cfg)
	}
}

func TestLoadRejectsInvalidValues(t *testing.T) {
	cases := map[string]struct {
		env  map[string]string
		want string
	}{
		"short secret":   {map[string]string{"JWT_SECRET": "short"}, "JWT_SECRET must be at least 32"},
		"missing file":   {map[string]string{"JWT_SECRET_FILE": "/does/not/exist"}, "JWT_SECRET_FILE could not be read"},
		"concurrency":    {map[string]string{"CONCURRENCY": "0"}, "CONCURRENCY must be between"},
		"claim limit":    {map[string]string{"CLAIM_LIMIT": "51"}, "CLAIM_LIMIT must be between"},
		"lease range":    {map[string]string{"LEASE": "20m"}, "LEASE must be between"},
		"lease budget":   {map[string]string{"LEASE": "60s"}, "LEASE must be at least"},
		"bad duration":   {map[string]string{"QR_TIMEOUT": "ten"}, "QR_TIMEOUT must be a duration"},
		"bad number":     {map[string]string{"PORT": "x"}, "PORT must be a whole number"},
		"bad url":        {map[string]string{"STORAGE_URL": "ftp://storage"}, "STORAGE_URL must be an http(s) URL"},
		"bad languages":  {map[string]string{"OCR_LANGUAGES": "ind eng"}, "OCR_LANGUAGES must look like"},
		"bad log level":  {map[string]string{"LOG_LEVEL": "loud"}, "LOG_LEVEL"},
		"image too big":  {map[string]string{"MAX_IMAGE_BYTES": "104857600"}, "MAX_IMAGE_BYTES must be between"},
		"poll too short": {map[string]string{"POLL_INTERVAL": "10ms"}, "POLL_INTERVAL must be between"},
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			clearEnv(t)
			t.Setenv("JWT_SECRET", strings.Repeat("s", 40))
			for k, v := range tc.env {
				t.Setenv(k, v)
			}
			if tc.env["JWT_SECRET_FILE"] != "" {
				t.Setenv("JWT_SECRET", "")
			}
			_, err := Load()
			if err == nil || !strings.Contains(err.Error(), tc.want) {
				t.Fatalf("err = %v, want %q", err, tc.want)
			}
		})
	}
}
