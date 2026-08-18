# Demo API

The Demo API is the reference workload for the Progressive Delivery Platform.
It exposes stable health and release-identity endpoints plus a business endpoint
that can deliberately respond slowly or fail. Future delivery stages can use
those controlled behaviors to compare healthy and unhealthy releases.

## Prerequisites

- Go 1.23 or newer
- `curl` for the optional local HTTP examples

The module uses only the Go standard library, so it has no dependency entries
and does not require a `go.sum` file at this stage.

## Run locally

From `apps/demo-api`:

```bash
go run ./cmd/server
```

Or from the repository root:

```bash
make demo-api-run
```

The default address is `http://localhost:8080`. Stop the process with `Ctrl+C`;
SIGINT and SIGTERM initiate a graceful shutdown with a 10-second bound.

The server uses a 5-second read-header timeout and a 60-second idle timeout.
It intentionally does not impose a blanket response-write timeout because that
would conflict with configurable latency experiments; request cancellation and
the bounded shutdown context still constrain in-flight work.

### Release examples

Healthy release:

```bash
APP_VERSION=v1 \
RELEASE_ID=good-release \
ERROR_RATE=0 \
LATENCY_MS=0 \
go run ./cmd/server
```

Failure-prone release:

```bash
APP_VERSION=v2-broken \
RELEASE_ID=bad-release \
ERROR_RATE=0.30 \
LATENCY_MS=0 \
go run ./cmd/server
```

Slow release:

```bash
APP_VERSION=v3-slow \
RELEASE_ID=slow-release \
ERROR_RATE=0 \
LATENCY_MS=1200 \
go run ./cmd/server
```

## Configuration

Configuration is read once from environment variables and validated before the
server starts. Values shown are safe defaults.

| Variable | Default | Constraint |
| --- | --- | --- |
| `PORT` | `8080` | Integer from 1 through 65535 |
| `APP_NAME` | `progressive-demo-api` | Non-empty string |
| `APP_VERSION` | `dev` | Non-empty release version |
| `RELEASE_ID` | `local` | Non-empty release identifier |
| `ERROR_RATE` | `0` | Probability from 0 through 1 |
| `LATENCY_MS` | `0` | Non-negative integer milliseconds |

Malformed or out-of-range configuration terminates startup with a structured
fatal log. These variables are non-sensitive; the service currently has no
secrets or external dependencies.

## HTTP contract

All responses are JSON. Routes accept `GET`; other methods return `405 Method
Not Allowed` with `Allow: GET`.

| Endpoint | Success | Purpose | Simulated behavior applied? |
| --- | --- | --- | --- |
| `/healthz` | `200` and `{"status":"ok"}` | Process liveness | No |
| `/readyz` | `200` and `{"status":"ready"}` | Service readiness | No |
| `/version` | `200` with application, version, and release ID | Release identity | No |
| `/` | `200` with service description and identity | Discovery | No |
| `/api/demo` | `200` normally; controlled `500` on simulated failure | Demonstration business request | Yes |

Unknown paths return a JSON `404 Not Found` response.

## Simulated latency and errors

`LATENCY_MS` delays only `/api/demo`. Its context-aware timer stops when the
client cancels the request. Health, readiness, version, and root responses are
never deliberately delayed.

`ERROR_RATE=0` disables intentional failures and `ERROR_RATE=1` guarantees one
for every demo request. Values between those boundaries use a concurrency-safe
random source to approximate the configured probability over a sufficiently
large sample. A simulated failure returns `500` and identifies itself as
`simulated release failure`; it never panics or changes management endpoints.

## Validation commands

From the module:

```bash
gofmt -w ./cmd ./internal
go test ./...
go vet ./...
go test -race ./...
```

The race command requires CGO and a C compiler. From the repository root,
`make demo-api-check` runs formatting verification, tests, and vet; `make
validate` runs repository-foundation checks.

## Current limitations

This stage provides a local Go process only. It has no container image,
Kubernetes resources, metrics endpoint, Prometheus client, tracing, external
dependencies, or cluster validation. Those belong to later roadmap stages.

The configurable identity, health contract, latency, and failure responses are
the application behaviors that later canary, blue-green, and automated-analysis
stages will exercise; no progressive-delivery controller is implemented here.
