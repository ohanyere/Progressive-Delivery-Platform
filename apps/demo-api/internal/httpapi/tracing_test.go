package httpapi

import (
	"bytes"
	"context"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/progressive-delivery/demo-api/internal/features"
	appmetrics "github.com/progressive-delivery/demo-api/internal/metrics"
	"github.com/progressive-delivery/demo-api/internal/version"
	"go.opentelemetry.io/otel"
	"go.opentelemetry.io/otel/codes"
	sdktrace "go.opentelemetry.io/otel/sdk/trace"
	"go.opentelemetry.io/otel/sdk/trace/tracetest"
)

func TestRequestTraceAndLogCorrelation(t *testing.T) {
	exporter := tracetest.NewInMemoryExporter()
	tp := sdktrace.NewTracerProvider(sdktrace.WithSyncer(exporter))
	previous := otel.GetTracerProvider()
	otel.SetTracerProvider(tp)
	t.Cleanup(func() { otel.SetTracerProvider(previous); _ = tp.Shutdown(context.Background()) })

	var logs bytes.Buffer
	identity := version.Identity{Application: "demo", Version: "v1", ReleaseID: "test"}
	ready := &Readiness{}
	ready.Set(true)
	api := New(identity, ready, slog.New(slog.NewJSONHandler(&logs, nil)), Behavior{ErrorRate: 1, Random: func() float64 { return 0 }}, appmetrics.New(identity), features.Static{})
	recorder := httptest.NewRecorder()
	request := httptest.NewRequest(http.MethodGet, "/api/demo", nil)
	api.Handler().ServeHTTP(recorder, request)

	if recorder.Code != http.StatusInternalServerError {
		t.Fatalf("status = %d", recorder.Code)
	}
	spans := exporter.GetSpans()
	if len(spans) != 1 {
		t.Fatalf("span count = %d", len(spans))
	}
	if spans[0].Status.Code != codes.Error {
		t.Fatalf("span status = %v", spans[0].Status.Code)
	}
	traceID := spans[0].SpanContext.TraceID().String()
	spanID := spans[0].SpanContext.SpanID().String()
	if !strings.Contains(logs.String(), `"trace_id":"`+traceID+`"`) || !strings.Contains(logs.String(), `"span_id":"`+spanID+`"`) {
		t.Fatalf("correlated IDs absent from log: %s", logs.String())
	}
}
