package httpapi

import (
	"encoding/json"
	"log/slog"
	"net/http"
	"sync/atomic"

	"github.com/progressive-delivery/demo-api/internal/version"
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
}

func New(identity version.Identity, readiness *Readiness, logger *slog.Logger) *API {
	return &API{identity: identity, readiness: readiness, logger: logger}
}

func (a *API) Handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("/healthz", getOnly(a.health))
	mux.HandleFunc("/readyz", getOnly(a.ready))
	mux.HandleFunc("/version", getOnly(a.version))
	mux.HandleFunc("/api/demo", getOnly(a.demo))
	mux.HandleFunc("/", getOnly(a.root))
	return mux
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

func (a *API) demo(w http.ResponseWriter, _ *http.Request) {
	writeJSON(a.logger, w, http.StatusOK, struct {
		Status      string `json:"status"`
		Message     string `json:"message"`
		Application string `json:"application"`
		Version     string `json:"version"`
		ReleaseID   string `json:"releaseId"`
	}{
		Status:      "ok",
		Message:     "demo request served successfully",
		Application: a.identity.Application,
		Version:     a.identity.Version,
		ReleaseID:   a.identity.ReleaseID,
	})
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
