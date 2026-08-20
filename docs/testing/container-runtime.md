# Demo API container runtime validation

Stage 3 packages the Demo API for local production-oriented container use. It
does not validate Kubernetes behavior, publish an image, or introduce CI.

## Image design

- Builder: `golang:1.25.0-alpine3.22`
- Build: Linux target, `CGO_ENABLED=0`, `go build -trimpath -ldflags="-s -w"`
- Runtime: `gcr.io/distroless/static-debian12:nonroot`
- Runtime identity: `nonroot:nonroot`
- Entrypoint: `[/demo-api]`, without a shell wrapper
- Exposed port: `8080/tcp`
- OCI labels: title, description, and revision supplied by `IMAGE_REVISION`

The final stage receives only the compiled binary. It has no Go compiler,
source tree, Git metadata, shell, package manager, or embedded configuration.

## Local evidence

On 2026-08-19, `make demo-api-container-check` passed against Docker Engine
29.1.3 on Linux/amd64 under WSL2. The inspected local image was 10,654,355
bytes (about 10.2 MiB) and configured `nonroot:nonroot`, `[/demo-api]`, and
`8080/tcp`. Its revision label recorded the Git commit used for the build.

The automated check proved:

- `/`, `/healthz`, `/readyz`, `/version`, `/api/demo`, and `/metrics` returned
  HTTP 200 for a healthy release.
- `/version` returned `v1-container` and `healthy-container` from environment
  configuration.
- all Stage 2 custom metric families were exposed.
- repeated `/metrics` scrapes did not change the instrumented `/api/demo`
  request counter.
- `ERROR_RATE=1` returned HTTP 500 while management endpoints stayed healthy;
  both the 500 request series and simulated-failure counter increased.
- `LATENCY_MS=300` delayed `/api/demo` by about 0.33 seconds while `/healthz`
  remained fast, and the duration histogram observed the request.
- `ERROR_RATE=2` produced an understandable startup error and a non-zero exit.
- `docker stop --time 12` produced shutdown-started and shutdown-completed logs
  and exit code 0, demonstrating direct SIGTERM delivery without forced kill.
- the healthy service ran with `--read-only`, `--memory 64m`, and `--cpus 0.50`.

The CPU and memory limits were accepted by the local cgroup v2 Docker runtime;
this is a startup/response smoke test, not a performance benchmark.

## Reproduce

From the repository root:

```bash
make demo-api-container-check
make demo-api-image-inspect
```

The validator requires Docker, `curl`, and `awk`. It polls readiness instead of
using a fixed startup sleep and traps exit signals to remove temporary
containers. No Dockerfile `HEALTHCHECK` is added; local readiness is tested
externally, while Kubernetes probes remain a later-stage responsibility.
