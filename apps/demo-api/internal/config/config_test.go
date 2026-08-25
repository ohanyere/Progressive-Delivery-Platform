package config

import (
	"strings"
	"testing"
	"time"
)

func TestLoadFromDefaults(t *testing.T) {
	cfg, err := LoadFrom(mapLookup(nil))
	if err != nil {
		t.Fatalf("LoadFrom() error = %v", err)
	}

	if cfg.Port != 8080 || cfg.AppName != "progressive-demo-api" || cfg.AppVersion != "dev" || cfg.ReleaseID != "local" {
		t.Fatalf("LoadFrom() identity defaults = %+v", cfg)
	}
	if cfg.ErrorRate != 0 || cfg.Latency != 0 {
		t.Fatalf("LoadFrom() behavior defaults = %+v", cfg)
	}
}

func TestLoadFromCustomValues(t *testing.T) {
	cfg, err := LoadFrom(mapLookup(map[string]string{
		"PORT":                  "9090",
		"APP_NAME":              "custom-api",
		"APP_VERSION":           "v2",
		"RELEASE_ID":            "release-42",
		"ERROR_RATE":            "0.25",
		"LATENCY_MS":            "125",
		"FEATURE_FLAGS_ENABLED": "true",
	}))
	if err != nil {
		t.Fatalf("LoadFrom() error = %v", err)
	}

	if cfg.Port != 9090 || cfg.AppName != "custom-api" || cfg.AppVersion != "v2" || cfg.ReleaseID != "release-42" {
		t.Fatalf("LoadFrom() identity = %+v", cfg)
	}
	if cfg.ErrorRate != 0.25 || cfg.Latency != 125*time.Millisecond {
		t.Fatalf("LoadFrom() behavior = %+v", cfg)
	}
	if !cfg.FeatureFlagsEnabled {
		t.Fatal("feature flags should be enabled")
	}
}

func TestLoadFromRejectsInvalidValues(t *testing.T) {
	tests := []struct {
		name      string
		values    map[string]string
		wantError string
	}{
		{name: "malformed error rate", values: map[string]string{"ERROR_RATE": "often"}, wantError: "ERROR_RATE must be a number"},
		{name: "negative error rate", values: map[string]string{"ERROR_RATE": "-0.1"}, wantError: "ERROR_RATE must be between 0 and 1"},
		{name: "error rate above one", values: map[string]string{"ERROR_RATE": "1.01"}, wantError: "ERROR_RATE must be between 0 and 1"},
		{name: "not a number error rate", values: map[string]string{"ERROR_RATE": "NaN"}, wantError: "ERROR_RATE must be between 0 and 1"},
		{name: "malformed latency", values: map[string]string{"LATENCY_MS": "slow"}, wantError: "LATENCY_MS must be an integer"},
		{name: "negative latency", values: map[string]string{"LATENCY_MS": "-1"}, wantError: "LATENCY_MS must not be negative"},
		{name: "malformed port", values: map[string]string{"PORT": "http"}, wantError: "PORT must be an integer"},
		{name: "zero port", values: map[string]string{"PORT": "0"}, wantError: "PORT must be between 1 and 65535"},
		{name: "port above range", values: map[string]string{"PORT": "65536"}, wantError: "PORT must be between 1 and 65535"},
		{name: "empty app name", values: map[string]string{"APP_NAME": ""}, wantError: "APP_NAME must not be empty"},
		{name: "empty version", values: map[string]string{"APP_VERSION": ""}, wantError: "APP_VERSION must not be empty"},
		{name: "empty release", values: map[string]string{"RELEASE_ID": ""}, wantError: "RELEASE_ID must not be empty"},
		{name: "malformed feature flag toggle", values: map[string]string{"FEATURE_FLAGS_ENABLED": "sometimes"}, wantError: "FEATURE_FLAGS_ENABLED must be a boolean"},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			_, err := LoadFrom(mapLookup(tt.values))
			if err == nil || !strings.Contains(err.Error(), tt.wantError) {
				t.Fatalf("LoadFrom() error = %v, want containing %q", err, tt.wantError)
			}
		})
	}
}

func mapLookup(values map[string]string) func(string) (string, bool) {
	return func(key string) (string, bool) {
		value, ok := values[key]
		return value, ok
	}
}
