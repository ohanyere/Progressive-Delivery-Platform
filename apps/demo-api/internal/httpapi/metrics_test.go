package httpapi

import (
	"context"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/progressive-delivery/demo-api/internal/features"
	appmetrics "github.com/progressive-delivery/demo-api/internal/metrics"
	"github.com/progressive-delivery/demo-api/internal/version"
	dto "github.com/prometheus/client_model/go"
)

func TestHTTPMetricsRecordSuccessFailureAndDuration(t *testing.T) {
	healthyHandler, healthyMetrics := testHandlerWithMetrics(t, Behavior{})
	requestEndpoint(healthyHandler, http.MethodGet, "/api/demo")
	assertMetricValue(t, healthyMetrics, "progressive_demo_api_http_requests_total", map[string]string{
		"method": "GET", "route": "/api/demo", "status_code": "200",
	}, 1)
	assertHistogramCount(t, healthyMetrics, "/api/demo", "200", 1)

	failingHandler, failingMetrics := testHandlerWithMetrics(t, Behavior{
		ErrorRate: 1,
		Random:    func() float64 { return 0 },
	})
	response := requestEndpoint(failingHandler, http.MethodGet, "/api/demo")
	if response.Code != http.StatusInternalServerError {
		t.Fatalf("failure status = %d, want 500", response.Code)
	}
	assertMetricValue(t, failingMetrics, "progressive_demo_api_http_requests_total", map[string]string{
		"method": "GET", "route": "/api/demo", "status_code": "500",
	}, 1)
	assertMetricValue(t, failingMetrics, "progressive_demo_api_simulated_failures_total", nil, 1)
}

func TestMetricsEndpointExposesContractAndExcludesScrapes(t *testing.T) {
	handler, metrics := testHandlerWithMetrics(t, Behavior{})
	requestEndpoint(handler, http.MethodGet, "/api/demo")
	before := sumMetric(t, metrics, "progressive_demo_api_http_requests_total")

	for range 3 {
		response := requestEndpoint(handler, http.MethodGet, "/metrics")
		if response.Code != http.StatusOK {
			t.Fatalf("metrics status = %d, want 200", response.Code)
		}
		if contentType := response.Header().Get("Content-Type"); !strings.HasPrefix(contentType, "text/plain") {
			t.Fatalf("metrics Content-Type = %q, want text/plain exposition", contentType)
		}
		body := response.Body.String()
		for _, name := range []string{
			"progressive_demo_api_http_requests_total",
			"progressive_demo_api_http_request_duration_seconds",
			"progressive_demo_api_http_requests_in_flight",
			"progressive_demo_api_build_info",
		} {
			if !strings.Contains(body, name) {
				t.Errorf("metrics response missing %q", name)
			}
		}
	}

	after := sumMetric(t, metrics, "progressive_demo_api_http_requests_total")
	if after != before {
		t.Fatalf("request counter changed after scrapes: before=%v after=%v", before, after)
	}

	response := requestEndpoint(handler, http.MethodPost, "/metrics")
	if response.Code != http.StatusMethodNotAllowed || response.Header().Get("Allow") != http.MethodGet {
		t.Fatalf("POST /metrics status=%d Allow=%q", response.Code, response.Header().Get("Allow"))
	}
}

func TestUnknownPathsUseOneBoundedRouteLabel(t *testing.T) {
	handler, metrics := testHandlerWithMetrics(t, Behavior{})
	requestEndpoint(handler, http.MethodGet, "/users/123?token=one")
	requestEndpoint(handler, http.MethodGet, "/users/456?token=two")

	family := gatherFamily(t, metrics, "progressive_demo_api_http_requests_total")
	if len(family.Metric) != 1 {
		t.Fatalf("unknown path created %d time series, want 1", len(family.Metric))
	}
	labels := metricLabels(family.Metric[0])
	if labels["route"] != "unknown" {
		t.Fatalf("route label = %q, want unknown", labels["route"])
	}
	if strings.Contains(labels["route"], "users") || strings.Contains(labels["route"], "token") {
		t.Fatalf("route label contains raw request data: %q", labels["route"])
	}
	if got := family.Metric[0].GetCounter().GetValue(); got != 2 {
		t.Fatalf("unknown request count = %v, want 2", got)
	}
}

func TestHTTPMetricsCaptureNotFoundAndMethodNotAllowed(t *testing.T) {
	handler, metrics := testHandlerWithMetrics(t, Behavior{})
	requestEndpoint(handler, http.MethodGet, "/not-a-route")
	requestEndpoint(handler, http.MethodPost, "/version")

	assertMetricValue(t, metrics, "progressive_demo_api_http_requests_total", map[string]string{
		"method": "GET", "route": "unknown", "status_code": "404",
	}, 1)
	assertMetricValue(t, metrics, "progressive_demo_api_http_requests_total", map[string]string{
		"method": "POST", "route": "/version", "status_code": "405",
	}, 1)
}

func TestInFlightGaugeBalancesBlockedRequest(t *testing.T) {
	entered := make(chan struct{})
	release := make(chan struct{})
	handler, metrics := testHandlerWithMetrics(t, Behavior{
		Latency: time.Second,
		Delay: func(ctx context.Context, _ time.Duration) error {
			close(entered)
			select {
			case <-release:
				return nil
			case <-ctx.Done():
				return ctx.Err()
			}
		},
	})

	done := make(chan struct{})
	go func() {
		requestEndpoint(handler, http.MethodGet, "/api/demo")
		close(done)
	}()
	<-entered
	assertMetricValue(t, metrics, "progressive_demo_api_http_requests_in_flight", nil, 1)
	close(release)
	<-done
	assertMetricValue(t, metrics, "progressive_demo_api_http_requests_in_flight", nil, 0)
}

func testHandlerWithMetrics(t *testing.T, behavior Behavior) (http.Handler, *appmetrics.Metrics) {
	t.Helper()
	identity := version.Identity{Application: "test-api", Version: "v-test", ReleaseID: "test-release"}
	readiness := &Readiness{}
	readiness.Set(true)
	logger := slog.New(slog.NewTextHandler(io.Discard, nil))
	metrics := appmetrics.New(identity)
	return New(identity, readiness, logger, behavior, metrics, features.Static{}).Handler(), metrics
}

func requestEndpoint(handler http.Handler, method, path string) *httptest.ResponseRecorder {
	response := httptest.NewRecorder()
	handler.ServeHTTP(response, httptest.NewRequest(method, path, nil))
	return response
}

func gatherFamily(t *testing.T, metrics *appmetrics.Metrics, name string) *dto.MetricFamily {
	t.Helper()
	families, err := metrics.Gatherer().Gather()
	if err != nil {
		t.Fatalf("Gather() error = %v", err)
	}
	for _, family := range families {
		if family.GetName() == name {
			return family
		}
	}
	t.Fatalf("metric family %q not found", name)
	return nil
}

func assertMetricValue(t *testing.T, metrics *appmetrics.Metrics, name string, labels map[string]string, want float64) {
	t.Helper()
	family := gatherFamily(t, metrics, name)
	for _, metric := range family.Metric {
		if labelsMatch(metric, labels) {
			var got float64
			switch {
			case metric.Counter != nil:
				got = metric.GetCounter().GetValue()
			case metric.Gauge != nil:
				got = metric.GetGauge().GetValue()
			default:
				t.Fatalf("metric %q is not a counter or gauge", name)
			}
			if got != want {
				t.Fatalf("metric %q value = %v, want %v", name, got, want)
			}
			return
		}
	}
	t.Fatalf("metric %q labels %v not found", name, labels)
}

func assertHistogramCount(t *testing.T, metrics *appmetrics.Metrics, route, status string, want uint64) {
	t.Helper()
	family := gatherFamily(t, metrics, "progressive_demo_api_http_request_duration_seconds")
	for _, metric := range family.Metric {
		labels := metricLabels(metric)
		if labels["route"] == route && labels["status_code"] == status {
			if got := metric.GetHistogram().GetSampleCount(); got != want {
				t.Fatalf("histogram count = %d, want %d", got, want)
			}
			return
		}
	}
	t.Fatalf("histogram for route=%q status=%q not found", route, status)
}

func sumMetric(t *testing.T, metrics *appmetrics.Metrics, name string) float64 {
	t.Helper()
	family := gatherFamily(t, metrics, name)
	var total float64
	for _, metric := range family.Metric {
		total += metric.GetCounter().GetValue()
	}
	return total
}

func labelsMatch(metric *dto.Metric, want map[string]string) bool {
	labels := metricLabels(metric)
	for name, value := range want {
		if labels[name] != value {
			return false
		}
	}
	return true
}

func metricLabels(metric *dto.Metric) map[string]string {
	labels := make(map[string]string, len(metric.Label))
	for _, pair := range metric.Label {
		labels[pair.GetName()] = pair.GetValue()
	}
	return labels
}
