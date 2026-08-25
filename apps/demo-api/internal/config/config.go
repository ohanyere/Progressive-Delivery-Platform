package config

import (
	"fmt"
	"math"
	"os"
	"strconv"
	"time"
)

const (
	defaultPort       = 8080
	defaultAppName    = "progressive-demo-api"
	defaultAppVersion = "dev"
	defaultReleaseID  = "local"
)

// Config contains the service's validated runtime configuration.
type Config struct {
	Port                int
	AppName             string
	AppVersion          string
	ReleaseID           string
	ErrorRate           float64
	Latency             time.Duration
	FeatureFlagsEnabled bool
}

// Load reads and validates configuration from the process environment.
func Load() (Config, error) {
	return LoadFrom(os.LookupEnv)
}

// LoadFrom reads configuration through lookup. It is exported to allow callers
// and tests to provide an environment without mutating process-global state.
func LoadFrom(lookup func(string) (string, bool)) (Config, error) {
	port, err := integerValue(lookup, "PORT", defaultPort)
	if err != nil {
		return Config{}, err
	}
	if port < 1 || port > 65535 {
		return Config{}, fmt.Errorf("PORT must be between 1 and 65535, got %d", port)
	}

	errorRate, err := floatValue(lookup, "ERROR_RATE", 0)
	if err != nil {
		return Config{}, err
	}
	if math.IsNaN(errorRate) || math.IsInf(errorRate, 0) || errorRate < 0 || errorRate > 1 {
		return Config{}, fmt.Errorf("ERROR_RATE must be between 0 and 1, got %g", errorRate)
	}

	latencyMS, err := integerValue(lookup, "LATENCY_MS", 0)
	if err != nil {
		return Config{}, err
	}
	if latencyMS < 0 {
		return Config{}, fmt.Errorf("LATENCY_MS must not be negative, got %d", latencyMS)
	}
	if int64(latencyMS) > int64(math.MaxInt64/time.Millisecond) {
		return Config{}, fmt.Errorf("LATENCY_MS is too large, got %d", latencyMS)
	}

	appName := stringValue(lookup, "APP_NAME", defaultAppName)
	if appName == "" {
		return Config{}, fmt.Errorf("APP_NAME must not be empty")
	}
	appVersion := stringValue(lookup, "APP_VERSION", defaultAppVersion)
	if appVersion == "" {
		return Config{}, fmt.Errorf("APP_VERSION must not be empty")
	}
	releaseID := stringValue(lookup, "RELEASE_ID", defaultReleaseID)
	if releaseID == "" {
		return Config{}, fmt.Errorf("RELEASE_ID must not be empty")
	}
	featureFlagsEnabled, err := booleanValue(lookup, "FEATURE_FLAGS_ENABLED", false)
	if err != nil {
		return Config{}, err
	}

	return Config{
		Port:                port,
		AppName:             appName,
		AppVersion:          appVersion,
		ReleaseID:           releaseID,
		ErrorRate:           errorRate,
		Latency:             time.Duration(latencyMS) * time.Millisecond,
		FeatureFlagsEnabled: featureFlagsEnabled,
	}, nil
}

func booleanValue(lookup func(string) (string, bool), name string, fallback bool) (bool, error) {
	value, ok := lookup(name)
	if !ok {
		return fallback, nil
	}
	parsed, err := strconv.ParseBool(value)
	if err != nil {
		return false, fmt.Errorf("%s must be a boolean: %w", name, err)
	}
	return parsed, nil
}

func stringValue(lookup func(string) (string, bool), name, fallback string) string {
	if value, ok := lookup(name); ok {
		return value
	}
	return fallback
}

func integerValue(lookup func(string) (string, bool), name string, fallback int) (int, error) {
	value, ok := lookup(name)
	if !ok {
		return fallback, nil
	}
	parsed, err := strconv.Atoi(value)
	if err != nil {
		return 0, fmt.Errorf("%s must be an integer: %w", name, err)
	}
	return parsed, nil
}

func floatValue(lookup func(string) (string, bool), name string, fallback float64) (float64, error) {
	value, ok := lookup(name)
	if !ok {
		return fallback, nil
	}
	parsed, err := strconv.ParseFloat(value, 64)
	if err != nil {
		return 0, fmt.Errorf("%s must be a number: %w", name, err)
	}
	return parsed, nil
}
