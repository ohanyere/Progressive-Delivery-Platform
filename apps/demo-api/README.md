# Demo API

The Demo API is the reference workload for the Progressive Delivery Platform.
It exposes stable health and release-identity endpoints plus a business endpoint
that can deliberately respond slowly or fail. Future delivery stages can use
those controlled behaviors to compare healthy and unhealthy releases.

## Prerequisites

- Go 1.25 or newer
- `curl` for the optional local HTTP examples

Prometheus instrumentation uses the official `prometheus/client_golang` module.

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

## Run in a container

Docker builds a Linux binary with Go 1.25, `CGO_ENABLED=0`, `-trimpath`, and
stripped symbol/debug tables, then copies only that binary into a distroless
runtime image. Build the default local image from the repository root:

```bash
make demo-api-image-build
```

Run a healthy release on `http://localhost:8080`:

```bash
docker run --rm --read-only \
  -p 8080:8080 \
  -e APP_VERSION=v1-container \
  -e RELEASE_ID=healthy-container \
  -e ERROR_RATE=0 \
  -e LATENCY_MS=0 \
  progressive-demo-api:local
```

The image does not bake in runtime configuration; all variables in the table
below continue to be read from the container environment. A deliberately
broken release uses `ERROR_RATE=1`, while a slow release uses a value such as
`LATENCY_MS=300`. For example:

```bash
docker run --rm -p 8080:8080 -e ERROR_RATE=1 progressive-demo-api:local
docker run --rm -p 8080:8080 -e LATENCY_MS=300 progressive-demo-api:local
```

Inspect the configured user, entrypoint, port, labels, architecture, and size:

```bash
make demo-api-image-inspect
```

The final distroless image runs as `nonroot:nonroot`, contains no shell or
package manager, and has no Go toolchain or application source. The service
does not write to its filesystem and has been validated with a read-only root.
Docker sends SIGTERM directly to the exec-form entrypoint; `docker stop` should
produce both `shutdown started` and `shutdown completed` JSON log entries.

To build the image and exercise healthy, failure, latency, metrics, invalid
configuration, shutdown, read-only, and resource-constrained behavior:

```bash
make demo-api-container-check
```

The validator publishes on ephemeral loopback ports and removes its temporary
containers on success or failure. See
[container runtime validation](../../docs/testing/container-runtime.md) for the
locally observed evidence.

## Kubernetes package

The Helm chart under `deploy/helm/demo-api` renders the container as an Argo
Rollout. Canary adds stable/canary Services and an Istio VirtualService, while
Blue-Green uses active/preview Services. From the repository root, run `make
demo-api-chart-check`; see the [chart README](../../deploy/helm/demo-api/README.md)
for values and rendering examples. Rendering validates packaging only and does
not install the controller, deploy the application, or validate reconciliation.
The [canary delivery contract](../../docs/progressive-delivery/canary-delivery.md)
documents the current requested weights, pauses, manual gate, and limitations.
The [automated-analysis contract](../../docs/progressive-delivery/automated-analysis.md)
defines how the central platform policy will evaluate candidate request signals.
The [Blue-Green contract](../../docs/progressive-delivery/blue-green-delivery.md)
documents preview verification, promotion, restoration, and capacity tradeoffs.
The [Rollout Experiment contract](../../docs/progressive-delivery/rollout-experiments.md)
documents the optional controlled baseline/candidate gate and its traffic needs.
The [Istio traffic contract](../../docs/progressive-delivery/istio-traffic-management.md)
documents the exact Canary routing topology and mesh runtime dependencies.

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

Application responses are JSON. Routes accept `GET`; other methods return `405
Method Not Allowed` with `Allow: GET`. `/metrics` returns Prometheus exposition,
not JSON.

| Endpoint | Success | Purpose | Simulated behavior applied? |
| --- | --- | --- | --- |
| `/healthz` | `200` and `{"status":"ok"}` | Process liveness | No |
| `/readyz` | `200` and `{"status":"ready"}` | Service readiness | No |
| `/version` | `200` with application, version, and release ID | Release identity | No |
| `/` | `200` with service description and identity | Discovery | No |
| `/api/demo` | `200` normally; controlled `500` on simulated failure | Demonstration business request | Yes |
| `/metrics` | `200` with Prometheus exposition | Application/runtime metrics | Excluded from request instrumentation |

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

## Metrics

Start the service, generate demo traffic, and scrape its metrics:

```bash
curl http://localhost:8080/api/demo
curl http://localhost:8080/api/demo
curl http://localhost:8080/metrics
```

From the repository root, `make demo-api-metrics` scrapes the default local
address. The custom metrics are:

- `progressive_demo_api_http_requests_total`
- `progressive_demo_api_http_request_duration_seconds`
- `progressive_demo_api_http_requests_in_flight`
- `progressive_demo_api_simulated_failures_total`
- `progressive_demo_api_build_info`

The custom registry also exposes standard Go runtime and process collectors.
`/metrics` scrapes bypass request instrumentation so scrape traffic does not
distort application request or latency SLIs. Management endpoints are measured,
but future release analysis will filter `route="/api/demo"`.

With `ERROR_RATE=1`, failed demo requests appear as `status_code="500"` and
increment the simulated-failure diagnostic counter. With non-zero `LATENCY_MS`,
the demo request observation moves into higher duration buckets. Full metric
semantics, cardinality constraints, and future PromQL are documented in the
[application metrics contract](../../docs/observability/application-metrics.md).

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

The application now has local-process, container, CI-contract, and Helm-package
support. It still has no Kubernetes runtime validation, Prometheus server or
scrape configuration, dashboard, alert, tracing, or progressive-delivery
controller. Those belong to later stages.

The configurable identity, health contract, latency, and failure responses are
the application behaviors that later canary, blue-green, and automated-analysis
stages will exercise; no progressive-delivery controller is implemented here.
