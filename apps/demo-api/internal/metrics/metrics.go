package metrics

import (
	"net/http"
	"strconv"
	"time"

	"github.com/progressive-delivery/demo-api/internal/version"
	"github.com/prometheus/client_golang/prometheus"
	"github.com/prometheus/client_golang/prometheus/collectors"
	"github.com/prometheus/client_golang/prometheus/promhttp"
)

const namespace = "progressive_demo_api"

var durationBuckets = []float64{
	0.005,
	0.01,
	0.025,
	0.05,
	0.1,
	0.25,
	0.5,
	1,
	2.5,
	5,
	10,
}

// Metrics owns the Demo API's isolated Prometheus registry and collectors.
type Metrics struct {
	registry           *prometheus.Registry
	httpRequests       *prometheus.CounterVec
	httpDuration       *prometheus.HistogramVec
	httpInFlight       prometheus.Gauge
	simulatedFailures  prometheus.Counter
	featureEvaluations *prometheus.CounterVec
}

// New creates an independent registry. It does not use the global Prometheus
// registry, so multiple application or test instances cannot collide.
func New(identity version.Identity) *Metrics {
	registry := prometheus.NewRegistry()
	metrics := &Metrics{
		registry: registry,
		httpRequests: prometheus.NewCounterVec(prometheus.CounterOpts{
			Namespace: namespace,
			Name:      "http_requests_total",
			Help:      "Total number of completed application HTTP requests.",
		}, []string{"method", "route", "status_code"}),
		httpDuration: prometheus.NewHistogramVec(prometheus.HistogramOpts{
			Namespace: namespace,
			Name:      "http_request_duration_seconds",
			Help:      "Application HTTP request duration in seconds.",
			Buckets:   durationBuckets,
		}, []string{"method", "route", "status_code"}),
		httpInFlight: prometheus.NewGauge(prometheus.GaugeOpts{
			Namespace: namespace,
			Name:      "http_requests_in_flight",
			Help:      "Number of application HTTP requests currently being processed.",
		}),
		simulatedFailures: prometheus.NewCounter(prometheus.CounterOpts{
			Namespace: namespace,
			Name:      "simulated_failures_total",
			Help:      "Total number of failures deliberately produced by ERROR_RATE.",
		}),
		featureEvaluations: prometheus.NewCounterVec(prometheus.CounterOpts{
			Namespace: namespace, Name: "feature_flag_evaluations_total",
			Help: "Total feature flag evaluations by bounded flag, variant, and reason.",
		}, []string{"flag", "variant", "reason"}),
	}
	buildInfo := prometheus.NewGaugeVec(prometheus.GaugeOpts{
		Namespace: namespace,
		Name:      "build_info",
		Help:      "Build and release identity for this Demo API instance.",
	}, []string{"version", "release_id"})
	buildInfo.WithLabelValues(identity.Version, identity.ReleaseID).Set(1)

	registry.MustRegister(
		metrics.httpRequests,
		metrics.httpDuration,
		metrics.httpInFlight,
		metrics.simulatedFailures,
		metrics.featureEvaluations,
		buildInfo,
		collectors.NewGoCollector(),
		collectors.NewProcessCollector(collectors.ProcessCollectorOpts{}),
	)
	return metrics
}

func (m *Metrics) RecordFeatureEvaluation(flag, variant, reason string) {
	m.featureEvaluations.WithLabelValues(flag, variant, reason).Inc()
}

// Handler returns the uninstrumented scrape endpoint for this registry.
func (m *Metrics) Handler() http.Handler {
	return promhttp.HandlerFor(m.registry, promhttp.HandlerOpts{EnableOpenMetrics: true})
}

// Gatherer exposes the registry for deterministic tests and local composition.
func (m *Metrics) Gatherer() prometheus.Gatherer {
	return m.registry
}

// RecordSimulatedFailure increments the diagnostic fault-injection counter.
func (m *Metrics) RecordSimulatedFailure() {
	m.simulatedFailures.Inc()
}

// Instrument records one bounded route label for each completed application
// request. The caller owns route normalization and must never return raw paths.
func (m *Metrics) Instrument(route func(*http.Request) string, next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		m.httpInFlight.Inc()
		defer m.httpInFlight.Dec()

		started := time.Now()
		writer := &statusWriter{ResponseWriter: w, status: http.StatusOK}
		next.ServeHTTP(writer, r)

		statusCode := strconv.Itoa(writer.status)
		labels := []string{normalizedMethod(r.Method), route(r), statusCode}
		m.httpRequests.WithLabelValues(labels...).Inc()
		m.httpDuration.WithLabelValues(labels...).Observe(time.Since(started).Seconds())
	})
}

func normalizedMethod(method string) string {
	switch method {
	case http.MethodGet, http.MethodPost, http.MethodPut, http.MethodPatch,
		http.MethodDelete, http.MethodHead, http.MethodOptions:
		return method
	default:
		return "other"
	}
}

type statusWriter struct {
	http.ResponseWriter
	status      int
	wroteHeader bool
}

func (w *statusWriter) WriteHeader(status int) {
	if w.wroteHeader {
		return
	}
	w.status = status
	w.wroteHeader = true
	w.ResponseWriter.WriteHeader(status)
}

func (w *statusWriter) Write(body []byte) (int, error) {
	if !w.wroteHeader {
		w.WriteHeader(http.StatusOK)
	}
	return w.ResponseWriter.Write(body)
}

func (w *statusWriter) Unwrap() http.ResponseWriter {
	return w.ResponseWriter
}
