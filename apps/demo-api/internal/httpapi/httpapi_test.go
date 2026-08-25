package httpapi

import (
	"context"
	"encoding/json"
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
)

func TestEndpoints(t *testing.T) {
	handler, _ := testHandler(t, Behavior{})
	tests := []struct {
		path       string
		wantStatus int
		wantBody   string
	}{
		{path: "/healthz", wantStatus: http.StatusOK, wantBody: `"status":"ok"`},
		{path: "/readyz", wantStatus: http.StatusOK, wantBody: `"status":"ready"`},
		{path: "/version", wantStatus: http.StatusOK, wantBody: `"releaseId":"test-release"`},
		{path: "/", wantStatus: http.StatusOK, wantBody: "Progressive Delivery Platform"},
		{path: "/api/demo", wantStatus: http.StatusOK, wantBody: `"status":"ok"`},
		{path: "/missing", wantStatus: http.StatusNotFound, wantBody: `"error":"not found"`},
	}

	for _, tt := range tests {
		t.Run(tt.path, func(t *testing.T) {
			request := httptest.NewRequest(http.MethodGet, tt.path, nil)
			response := httptest.NewRecorder()
			handler.ServeHTTP(response, request)

			if response.Code != tt.wantStatus {
				t.Fatalf("status = %d, want %d", response.Code, tt.wantStatus)
			}
			if contentType := response.Header().Get("Content-Type"); contentType != "application/json" {
				t.Fatalf("Content-Type = %q, want application/json", contentType)
			}
			if !strings.Contains(response.Body.String(), tt.wantBody) {
				t.Fatalf("body = %s, want containing %q", response.Body.String(), tt.wantBody)
			}
		})
	}
}

func TestReadinessCanBeWithdrawn(t *testing.T) {
	handler, readiness := testHandler(t, Behavior{})
	readiness.Set(false)
	response := httptest.NewRecorder()
	handler.ServeHTTP(response, httptest.NewRequest(http.MethodGet, "/readyz", nil))
	if response.Code != http.StatusServiceUnavailable {
		t.Fatalf("status = %d, want %d", response.Code, http.StatusServiceUnavailable)
	}
}

func TestDemoGuaranteedFailureDoesNotAffectManagementEndpoints(t *testing.T) {
	handler, _ := testHandler(t, Behavior{ErrorRate: 1, Random: func() float64 { return 0.5 }})

	response := httptest.NewRecorder()
	handler.ServeHTTP(response, httptest.NewRequest(http.MethodGet, "/api/demo", nil))
	if response.Code != http.StatusInternalServerError {
		t.Fatalf("demo status = %d, want %d", response.Code, http.StatusInternalServerError)
	}
	assertJSONField(t, response.Body.Bytes(), "error", "simulated release failure")

	for _, path := range []string{"/healthz", "/readyz", "/version"} {
		response = httptest.NewRecorder()
		handler.ServeHTTP(response, httptest.NewRequest(http.MethodGet, path, nil))
		if response.Code != http.StatusOK {
			t.Errorf("%s status = %d, want %d", path, response.Code, http.StatusOK)
		}
	}
}

func TestDemoZeroErrorRateNeverConsultsRandomSource(t *testing.T) {
	handler, _ := testHandler(t, Behavior{
		ErrorRate: 0,
		Random: func() float64 {
			t.Fatal("random source called with ERROR_RATE=0")
			return 0
		},
	})
	response := httptest.NewRecorder()
	handler.ServeHTTP(response, httptest.NewRequest(http.MethodGet, "/api/demo", nil))
	if response.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d", response.Code, http.StatusOK)
	}
}

func TestDemoAppliesConfiguredLatencyOnlyToBusinessEndpoint(t *testing.T) {
	var delayed time.Duration
	handler, _ := testHandler(t, Behavior{
		Latency: 25 * time.Millisecond,
		Delay: func(_ context.Context, duration time.Duration) error {
			delayed = duration
			return nil
		},
	})

	response := httptest.NewRecorder()
	handler.ServeHTTP(response, httptest.NewRequest(http.MethodGet, "/healthz", nil))
	if delayed != 0 {
		t.Fatalf("health endpoint invoked delay with %s", delayed)
	}

	response = httptest.NewRecorder()
	handler.ServeHTTP(response, httptest.NewRequest(http.MethodGet, "/api/demo", nil))
	if delayed != 25*time.Millisecond {
		t.Fatalf("demo delay = %s, want 25ms", delayed)
	}
}

func TestDelayContextRespectsCancellation(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	started := time.Now()
	if err := delayContext(ctx, time.Minute); err != context.Canceled {
		t.Fatalf("delayContext() error = %v, want context.Canceled", err)
	}
	if elapsed := time.Since(started); elapsed > 100*time.Millisecond {
		t.Fatalf("canceled delay took %s", elapsed)
	}
}

func TestRoutesRejectUnsupportedMethods(t *testing.T) {
	handler, _ := testHandler(t, Behavior{})
	for _, path := range []string{"/healthz", "/readyz", "/version", "/", "/api/demo"} {
		response := httptest.NewRecorder()
		handler.ServeHTTP(response, httptest.NewRequest(http.MethodPost, path, nil))
		if response.Code != http.StatusMethodNotAllowed {
			t.Errorf("POST %s status = %d, want %d", path, response.Code, http.StatusMethodNotAllowed)
		}
		if allow := response.Header().Get("Allow"); allow != http.MethodGet {
			t.Errorf("POST %s Allow = %q, want GET", path, allow)
		}
	}
}

func testHandler(t *testing.T, behavior Behavior) (http.Handler, *Readiness) {
	t.Helper()
	readiness := &Readiness{}
	readiness.Set(true)
	logger := slog.New(slog.NewTextHandler(io.Discard, nil))
	identity := version.Identity{
		Application: "test-api",
		Version:     "v-test",
		ReleaseID:   "test-release",
	}
	api := New(identity, readiness, logger, behavior, appmetrics.New(identity), features.Static{})
	return api.Handler(), readiness
}

func assertJSONField(t *testing.T, body []byte, field, want string) {
	t.Helper()
	var decoded map[string]any
	if err := json.Unmarshal(body, &decoded); err != nil {
		t.Fatalf("decode response: %v", err)
	}
	if got := decoded[field]; got != want {
		t.Fatalf("field %q = %v, want %q", field, got, want)
	}
}
