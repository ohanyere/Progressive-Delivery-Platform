package main

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/open-feature/go-sdk-contrib/providers/flagd/pkg"
	"github.com/open-feature/go-sdk/openfeature"
	"github.com/progressive-delivery/demo-api/internal/config"
	"github.com/progressive-delivery/demo-api/internal/features"
	"github.com/progressive-delivery/demo-api/internal/httpapi"
	appmetrics "github.com/progressive-delivery/demo-api/internal/metrics"
	"github.com/progressive-delivery/demo-api/internal/telemetry"
	"github.com/progressive-delivery/demo-api/internal/version"
)

const (
	readHeaderTimeout = 5 * time.Second
	idleTimeout       = 60 * time.Second
	shutdownTimeout   = 10 * time.Second
)

func main() {
	logger := slog.New(slog.NewJSONHandler(os.Stdout, nil))
	if err := run(logger); err != nil {
		logger.Error("server stopped with an error", "error", err)
		os.Exit(1)
	}
}

func run(logger *slog.Logger) error {
	cfg, err := config.Load()
	if err != nil {
		return fmt.Errorf("load configuration: %w", err)
	}
	tp, err := telemetry.New(context.Background(), telemetry.Config{
		ServiceName: cfg.AppName, ServiceVersion: cfg.AppVersion,
		ServiceInstanceID: os.Getenv("POD_UID"), Environment: os.Getenv("DEPLOYMENT_ENVIRONMENT"), ReleaseID: cfg.ReleaseID,
	})
	if err != nil {
		return err
	}
	defer func() {
		if err := telemetry.Shutdown(context.Background(), tp); err != nil {
			logger.Error("telemetry shutdown failed", "error", err)
		}
	}()

	identity := version.Identity{
		Application: cfg.AppName,
		Version:     cfg.AppVersion,
		ReleaseID:   cfg.ReleaseID,
	}
	readiness := &httpapi.Readiness{}
	metrics := appmetrics.New(identity)
	if cfg.FeatureFlagsEnabled {
		provider, providerErr := flagd.NewProvider(flagd.FromEnv())
		if providerErr != nil {
			return fmt.Errorf("configure flagd provider: %w", providerErr)
		}
		if providerErr = openfeature.SetProvider(provider); providerErr != nil {
			logger.Warn("feature flag provider initialization deferred", "error", providerErr)
		}
	}
	defer func() {
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		if err := openfeature.ShutdownWithContext(ctx); err != nil {
			logger.Error("feature provider shutdown failed", "error", err)
		}
	}()
	featureService := features.New(openfeature.NewDefaultClient(), metrics)
	api := httpapi.New(identity, readiness, logger, httpapi.Behavior{
		ErrorRate: cfg.ErrorRate,
		Latency:   cfg.Latency,
	}, metrics, featureService)
	server := &http.Server{
		Addr:              fmt.Sprintf(":%d", cfg.Port),
		Handler:           api.Handler(),
		ReadHeaderTimeout: readHeaderTimeout,
		IdleTimeout:       idleTimeout,
	}

	logger.Info("starting application",
		"application", cfg.AppName,
		"version", cfg.AppVersion,
		"release_id", cfg.ReleaseID,
		"address", server.Addr,
		"error_rate", cfg.ErrorRate,
		"latency_ms", cfg.Latency.Milliseconds(),
	)

	serveErrors := make(chan error, 1)
	go func() {
		readiness.Set(true)
		logger.Info("server listening", "address", server.Addr)
		serveErrors <- server.ListenAndServe()
	}()

	signals := make(chan os.Signal, 1)
	signal.Notify(signals, syscall.SIGINT, syscall.SIGTERM)
	defer signal.Stop(signals)

	select {
	case sig := <-signals:
		logger.Info("shutdown started", "signal", sig.String(), "timeout", shutdownTimeout.String())
	case serveErr := <-serveErrors:
		if !errors.Is(serveErr, http.ErrServerClosed) {
			return fmt.Errorf("serve HTTP: %w", serveErr)
		}
		return nil
	}

	readiness.Set(false)
	ctx, cancel := context.WithTimeout(context.Background(), shutdownTimeout)
	defer cancel()
	if err := server.Shutdown(ctx); err != nil {
		return fmt.Errorf("graceful shutdown: %w", err)
	}
	logger.Info("shutdown completed")
	return nil
}
