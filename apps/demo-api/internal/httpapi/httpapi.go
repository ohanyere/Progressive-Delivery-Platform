package httpapi

import (
	"context"
	"encoding/json"
	"log/slog"
	"math/rand"
	"net/http"
	"sync/atomic"
	"time"

	"github.com/progressive-delivery/demo-api/internal/features"
	appmetrics "github.com/progressive-delivery/demo-api/internal/metrics"
	"github.com/progressive-delivery/demo-api/internal/version"
	"go.opentelemetry.io/contrib/instrumentation/net/http/otelhttp"
	"go.opentelemetry.io/otel/trace"
)

// Readiness is safe to share between lifecycle code and concurrent handlers.
type Readiness struct {
	ready atomic.Bool
}

func (r *Readiness) Set(ready bool) {
	r.ready.Store(ready)
}

func (r *Readiness) Ready() bool {
	return r.ready.Load()
}

// API owns the service's HTTP routes and immutable release identity.
type API struct {
	identity  version.Identity
	readiness *Readiness
	logger    *slog.Logger
	behavior  Behavior
	metrics   *appmetrics.Metrics
	features  features.Evaluator
}

// Behavior controls deliberate faults on the business endpoint. Random and
// Delay are injectable to keep boundary and cancellation tests deterministic.
type Behavior struct {
	ErrorRate float64
	Latency   time.Duration
	Random    func() float64
	Delay     func(context.Context, time.Duration) error
}

func New(identity version.Identity, readiness *Readiness, logger *slog.Logger, behavior Behavior, metrics *appmetrics.Metrics, featureEvaluator features.Evaluator) *API {
	if behavior.Random == nil {
		behavior.Random = rand.Float64
	}
	if behavior.Delay == nil {
		behavior.Delay = delayContext
	}
	return &API{identity: identity, readiness: readiness, logger: logger, behavior: behavior, metrics: metrics, features: featureEvaluator}
}

func (a *API) Handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("/healthz", getOnly(a.health))
	mux.HandleFunc("/readyz", getOnly(a.ready))
	mux.HandleFunc("/version", getOnly(a.version))
	mux.HandleFunc("/api/demo", getOnly(a.demo))
	mux.HandleFunc("/", a.rootRoute)

	outer := http.NewServeMux()
	outer.Handle("/metrics", metricsGET(a.metrics.Handler()))
	instrumented := otelhttp.NewHandler(a.requestLog(a.metrics.Instrument(normalizedRoute, mux)), "http.server",
		otelhttp.WithFilter(func(r *http.Request) bool { return r.URL.Path != "/metrics" }),
	)
	outer.Handle("/", instrumented)
	return outer
}

type statusWriter struct {
	http.ResponseWriter
	status int
}

func (w *statusWriter) WriteHeader(status int) {
	w.status = status
	w.ResponseWriter.WriteHeader(status)
}

func (a *API) requestLog(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		started := time.Now()
		sw := &statusWriter{ResponseWriter: w, status: http.StatusOK}
		next.ServeHTTP(sw, r)
		attrs := []any{"method", r.Method, "route", normalizedRoute(r), "status", sw.status, "duration_ms", time.Since(started).Milliseconds()}
		span := trace.SpanContextFromContext(r.Context())
		if span.IsValid() {
			attrs = append(attrs, "trace_id", span.TraceID().String(), "span_id", span.SpanID().String())
		}
		a.logger.InfoContext(r.Context(), "request completed", attrs...)
	})
}

func (a *API) health(w http.ResponseWriter, _ *http.Request) {
	writeJSON(a.logger, w, http.StatusOK, map[string]string{"status": "ok"})
}

func (a *API) ready(w http.ResponseWriter, _ *http.Request) {
	if !a.readiness.Ready() {
		writeJSON(a.logger, w, http.StatusServiceUnavailable, map[string]string{"status": "not ready"})
		return
	}
	writeJSON(a.logger, w, http.StatusOK, map[string]string{"status": "ready"})
}

func (a *API) version(w http.ResponseWriter, _ *http.Request) {
	writeJSON(a.logger, w, http.StatusOK, a.identity)
}

func (a *API) root(w http.ResponseWriter, _ *http.Request) {
	writeJSON(a.logger, w, http.StatusOK, struct {
		Name        string `json:"name"`
		Description string `json:"description"`
		Version     string `json:"version"`
		ReleaseID   string `json:"releaseId"`
	}{
		Name:        a.identity.Application,
		Description: "Demonstration workload for the Progressive Delivery Platform",
		Version:     a.identity.Version,
		ReleaseID:   a.identity.ReleaseID,
	})
}

func (a *API) rootRoute(w http.ResponseWriter, r *http.Request) {
	if r.URL.Path != "/" {
		writeJSON(a.logger, w, http.StatusNotFound, map[string]string{"error": "not found"})
		return
	}
	getOnly(a.root)(w, r)
}

func (a *API) demo(w http.ResponseWriter, r *http.Request) {
	if err := a.behavior.Delay(r.Context(), a.behavior.Latency); err != nil {
		return
	}
	if a.behavior.ErrorRate > 0 && a.behavior.Random() < a.behavior.ErrorRate {
		a.metrics.RecordSimulatedFailure()
		writeJSON(a.logger, w, http.StatusInternalServerError, struct {
			Status    string `json:"status"`
			Error     string `json:"error"`
			Version   string `json:"version"`
			ReleaseID string `json:"releaseId"`
		}{
			Status:    "error",
			Error:     "simulated release failure",
			Version:   a.identity.Version,
			ReleaseID: a.identity.ReleaseID,
		})
		return
	}
	responseV2 := a.features.DemoResponse(r.Context(), r.Header.Get("X-Demo-User"))
	enhancement := a.features.Enhancement(r.Context(), r.Header.Get("X-Demo-User"))
	response := struct {
		Status      string `json:"status"`
		Message     string `json:"message"`
		Application string `json:"application"`
		Version     string `json:"version"`
		ReleaseID   string `json:"releaseId"`
		Experience  string `json:"experience,omitempty"`
		Enhancement string `json:"enhancement,omitempty"`
	}{
		Status:      "ok",
		Message:     "demo request served successfully",
		Application: a.identity.Application,
		Version:     a.identity.Version,
		ReleaseID:   a.identity.ReleaseID,
	}
	if responseV2.Enabled {
		response.Experience = "v2"
	}
	if enhancement.Enabled {
		response.Enhancement = "enabled"
	}
	writeJSON(a.logger, w, http.StatusOK, response)
}

func normalizedRoute(r *http.Request) string {
	switch r.URL.Path {
	case "/", "/healthz", "/readyz", "/version", "/api/demo":
		return r.URL.Path
	default:
		return "unknown"
	}
}

func metricsGET(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet {
			w.Header().Set("Allow", http.MethodGet)
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		next.ServeHTTP(w, r)
	})
}

func delayContext(ctx context.Context, duration time.Duration) error {
	if duration <= 0 {
		return nil
	}
	timer := time.NewTimer(duration)
	defer timer.Stop()
	select {
	case <-ctx.Done():
		return ctx.Err()
	case <-timer.C:
		return nil
	}
}

func getOnly(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet {
			w.Header().Set("Allow", http.MethodGet)
			writeJSON(slog.Default(), w, http.StatusMethodNotAllowed, map[string]string{"error": "method not allowed"})
			return
		}
		next(w, r)
	}
}

func writeJSON(logger *slog.Logger, w http.ResponseWriter, status int, value any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	if err := json.NewEncoder(w).Encode(value); err != nil {
		logger.Error("failed to encode HTTP response", "error", err)
	}
}
