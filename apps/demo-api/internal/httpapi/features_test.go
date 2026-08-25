package httpapi

import (
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/progressive-delivery/demo-api/internal/features"
	appmetrics "github.com/progressive-delivery/demo-api/internal/metrics"
	"github.com/progressive-delivery/demo-api/internal/version"
)

func TestDemoFeatureDecisions(t *testing.T) {
	for _, test := range []struct {
		name            string
		flags           features.Static
		absent, present string
	}{
		{name: "safe classic defaults", flags: features.Static{}, absent: `"experience"`, present: `"message"`},
		{name: "v2 response", flags: features.Static{ResponseV2: true}, absent: `"enhancement"`, present: `"experience":"v2"`},
		{name: "enhancement enabled", flags: features.Static{EnhancementOn: true}, absent: `"experience"`, present: `"enhancement":"enabled"`},
	} {
		t.Run(test.name, func(t *testing.T) {
			identity := version.Identity{Application: "demo", Version: "v2", ReleaseID: "test"}
			ready := &Readiness{}
			ready.Set(true)
			api := New(identity, ready, slog.New(slog.NewTextHandler(io.Discard, nil)), Behavior{}, appmetrics.New(identity), test.flags)
			recorder := httptest.NewRecorder()
			request := httptest.NewRequest(http.MethodGet, "/api/demo", nil)
			request.Header.Set("X-Demo-User", "not-authentication")
			api.Handler().ServeHTTP(recorder, request)
			if !strings.Contains(recorder.Body.String(), test.present) {
				t.Fatalf("response = %s", recorder.Body.String())
			}
			if strings.Contains(recorder.Body.String(), test.absent) {
				t.Fatalf("response = %s", recorder.Body.String())
			}
		})
	}
}
