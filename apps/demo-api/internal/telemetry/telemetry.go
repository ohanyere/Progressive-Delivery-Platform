package telemetry

import (
	"context"
	"fmt"
	"os"
	"strconv"
	"time"

	"go.opentelemetry.io/otel"
	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/exporters/otlp/otlptrace/otlptracegrpc"
	"go.opentelemetry.io/otel/sdk/resource"
	sdktrace "go.opentelemetry.io/otel/sdk/trace"
	semconv "go.opentelemetry.io/otel/semconv/v1.43.0"
)

const shutdownTimeout = 5 * time.Second

type Config struct {
	ServiceName, ServiceVersion, ServiceInstanceID, Environment, ReleaseID string
}

// New installs the process tracer provider. Export errors are handled asynchronously
// by the SDK and never become application readiness failures.
func New(ctx context.Context, cfg Config) (*sdktrace.TracerProvider, error) {
	if disabled, _ := strconv.ParseBool(os.Getenv("OTEL_SDK_DISABLED")); disabled {
		tp := sdktrace.NewTracerProvider()
		otel.SetTracerProvider(tp)
		return tp, nil
	}
	exporter, err := otlptracegrpc.New(ctx)
	if err != nil {
		return nil, fmt.Errorf("create OTLP trace exporter: %w", err)
	}
	res, err := resource.Merge(resource.Default(), resource.NewWithAttributes(
		semconv.SchemaURL,
		semconv.ServiceName(cfg.ServiceName),
		semconv.ServiceVersion(cfg.ServiceVersion),
		semconv.ServiceInstanceID(cfg.ServiceInstanceID),
		semconv.DeploymentEnvironmentNameKey.String(cfg.Environment),
		semconv.ServiceNamespace("progressive-delivery"),
		attribute.String("service.release.id", cfg.ReleaseID),
	))
	if err != nil {
		return nil, fmt.Errorf("create telemetry resource: %w", err)
	}
	ratio := 1.0
	if value := os.Getenv("OTEL_TRACES_SAMPLER_ARG"); value != "" {
		if parsed, parseErr := strconv.ParseFloat(value, 64); parseErr == nil && parsed >= 0 && parsed <= 1 {
			ratio = parsed
		}
	}
	tp := sdktrace.NewTracerProvider(sdktrace.WithBatcher(exporter), sdktrace.WithResource(res), sdktrace.WithSampler(sdktrace.ParentBased(sdktrace.TraceIDRatioBased(ratio))))
	otel.SetTracerProvider(tp)
	return tp, nil
}

func Shutdown(parent context.Context, tp *sdktrace.TracerProvider) error {
	ctx, cancel := context.WithTimeout(parent, shutdownTimeout)
	defer cancel()
	return tp.Shutdown(ctx)
}
