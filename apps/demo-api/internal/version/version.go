package version

// Identity describes the immutable release information exposed by the service.
type Identity struct {
	Application string `json:"application"`
	Version     string `json:"version"`
	ReleaseID   string `json:"releaseId"`
}
