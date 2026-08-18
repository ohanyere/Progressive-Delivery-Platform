package metrics

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/progressive-delivery/demo-api/internal/version"
	dto "github.com/prometheus/client_model/go"
)

func TestNewCreatesIndependentRegistriesWithExpectedCollectors(t *testing.T) {
	identity := version.Identity{Version: "v2.1.0", ReleaseID: "release-abc"}
	first := New(identity)
	second := New(identity)

	// Create bounded HTTP metric children so vector families are gatherable.
	for _, instance := range []*Metrics{first, second} {
		handler := instance.Instrument(func(*http.Request) string { return "/api/demo" }, http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			w.WriteHeader(http.StatusNoContent)
		}))
		handler.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest(http.MethodGet, "/api/demo", nil))
	}

	families, err := first.Gatherer().Gather()
	if err != nil {
		t.Fatalf("Gather() error = %v", err)
	}
	for _, name := range []string{
		"progressive_demo_api_http_requests_total",
		"progressive_demo_api_http_request_duration_seconds",
		"progressive_demo_api_http_requests_in_flight",
		"progressive_demo_api_simulated_failures_total",
		"progressive_demo_api_build_info",
		"go_goroutines",
		"process_cpu_seconds_total",
	} {
		if metricFamily(families, name) == nil {
			t.Errorf("metric family %q was not registered", name)
		}
	}
}

func TestBuildInfoContainsConfiguredIdentity(t *testing.T) {
	metrics := New(version.Identity{Version: "v3", ReleaseID: "candidate-42"})
	families, err := metrics.Gatherer().Gather()
	if err != nil {
		t.Fatalf("Gather() error = %v", err)
	}
	family := metricFamily(families, "progressive_demo_api_build_info")
	if family == nil || len(family.Metric) != 1 {
		t.Fatalf("build_info metric count = %d, want 1", len(family.GetMetric()))
	}
	labels := labelsOf(family.Metric[0])
	if labels["version"] != "v3" || labels["release_id"] != "candidate-42" {
		t.Fatalf("build_info labels = %v", labels)
	}
	if got := family.Metric[0].GetGauge().GetValue(); got != 1 {
		t.Fatalf("build_info value = %v, want 1", got)
	}
}

func TestInstrumentBoundsUncommonHTTPMethods(t *testing.T) {
	metrics := New(version.Identity{Version: "v1", ReleaseID: "local"})
	handler := metrics.Instrument(func(*http.Request) string { return "unknown" }, http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusMethodNotAllowed)
	}))
	handler.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest("USER-CONTROLLED-METHOD", "/", nil))

	families, err := metrics.Gatherer().Gather()
	if err != nil {
		t.Fatalf("Gather() error = %v", err)
	}
	family := metricFamily(families, "progressive_demo_api_http_requests_total")
	if family == nil || len(family.Metric) != 1 {
		t.Fatalf("request metric count = %d, want 1", len(family.GetMetric()))
	}
	if got := labelsOf(family.Metric[0])["method"]; got != "other" {
		t.Fatalf("method label = %q, want other", got)
	}
}

func TestInstrumentDefaultsStatusToOKWhenHandlerWritesNothing(t *testing.T) {
	metrics := New(version.Identity{Version: "v1", ReleaseID: "local"})
	handler := metrics.Instrument(func(*http.Request) string { return "/healthz" }, http.HandlerFunc(func(http.ResponseWriter, *http.Request) {}))
	handler.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest(http.MethodGet, "/healthz", nil))

	families, err := metrics.Gatherer().Gather()
	if err != nil {
		t.Fatalf("Gather() error = %v", err)
	}
	family := metricFamily(families, "progressive_demo_api_http_requests_total")
	if family == nil || len(family.Metric) != 1 {
		t.Fatalf("request metric count = %d, want 1", len(family.GetMetric()))
	}
	labels := labelsOf(family.Metric[0])
	if labels["status_code"] != "200" {
		t.Fatalf("status_code label = %q, want 200", labels["status_code"])
	}
}

func metricFamily(families []*dto.MetricFamily, name string) *dto.MetricFamily {
	for _, family := range families {
		if family.GetName() == name {
			return family
		}
	}
	return nil
}

func labelsOf(metric *dto.Metric) map[string]string {
	labels := make(map[string]string, len(metric.Label))
	for _, pair := range metric.Label {
		labels[pair.GetName()] = pair.GetValue()
	}
	return labels
}
