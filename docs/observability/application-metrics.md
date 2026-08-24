# Demo API application metrics contract

Stage 2 defines the metrics emitted by the Demo API. Stage 8 now consumes their
contract in a central rollout-analysis policy, but the application still owns
instrumentation only: no Prometheus server, scrape discovery, dashboard, or
alert exists yet.

## Custom metrics

All application metrics use the `progressive_demo_api` namespace. Durations use
Prometheus base units and are therefore expressed in seconds.

| Metric | Type | Purpose | Labels | Expected cardinality |
| --- | --- | --- | --- | --- |
| `progressive_demo_api_http_requests_total` | Counter | Completed request volume and externally visible response rates | `method`, `route`, `status_code` | Bounded methods × six routes × emitted status codes |
| `progressive_demo_api_http_request_duration_seconds` | Histogram | End-to-end handler latency, including deliberate demo delay | `method`, `route`, `status_code` | Same series dimensions as the request counter, multiplied by fixed buckets |
| `progressive_demo_api_http_requests_in_flight` | Gauge | Requests currently executing | None | One series per process |
| `progressive_demo_api_simulated_failures_total` | Counter | Confirms deliberate `ERROR_RATE` failures for demos and debugging | None | One series per process |
| `progressive_demo_api_build_info` | Gauge | Identifies the configured version and release; always has value `1` | `version`, `release_id` | One series per process |

The histogram buckets are `0.005`, `0.01`, `0.025`, `0.05`, `0.1`, `0.25`,
`0.5`, `1`, `2.5`, `5`, and `10` seconds, plus Prometheus's implicit `+Inf`
bucket. They distinguish normal low-latency requests from configured slow
releases through ten seconds.

The custom registry also enables the official Go runtime and process collectors.
Their standard `go_*` and `process_*` metrics support runtime diagnosis, but no
release gate or alert is defined from them in this stage.

## Label and cardinality policy

Request metrics use only normalized dimensions:

- `method` is one of `GET`, `POST`, `PUT`, `PATCH`, `DELETE`, `HEAD`, `OPTIONS`,
  or `other`.
- `route` is `/`, `/healthz`, `/readyz`, `/version`, `/api/demo`, or `unknown`.
- `status_code` is the actual HTTP response status emitted by the handler.

Unknown paths share `route="unknown"`; raw paths and query strings never become
label values. Current request metrics deliberately exclude these dimensions:

- `release_id` and version, because identity belongs in the single build-info
  series rather than multiplying every request series;
- raw URL/path and query string, because they can be user-controlled and unbounded;
- request ID and user ID, because they are effectively unique per request/user;
- IP address, because client population creates high cardinality and privacy risk;
- error text, because arbitrary messages create unstable series.

This is a production constraint, not merely a current implementation detail.
Future dynamic routes must map to their fixed route template before observation.

Kubernetes workload identity belongs to future Prometheus target discovery, not
application labels. Stage 13 must enrich scraped series with the bounded labels
`namespace`, `app`, and `rollouts_pod_template_hash`. Together they let analysis
select one application in one namespace and its latest candidate ReplicaSet.
They must not be added to the Go metric vectors, and unbounded Pod names remain
excluded.

## Scrape and endpoint policy

`GET /metrics` exposes the application's custom registry in Prometheus text or
OpenMetrics format, according to content negotiation. It bypasses application
instrumentation, so repeated scrapes do not increase the HTTP request counter or
latency histogram and do not enter the in-flight gauge. Other methods receive
`405 Method Not Allowed`.

The instrumented routes are `/`, `/healthz`, `/readyz`, `/version`, and
`/api/demo`, plus the bounded `unknown` fallback. Management traffic is useful
for diagnosis but must not dilute release-health calculations. Rollout SLIs
therefore filter specifically on `route="/api/demo"`.

## Intended use and non-use

- The HTTP counter is the source for request rate and externally visible success
  or error rates. It is the primary future release-health signal.
- The duration histogram is the source for latency distributions and quantiles.
  It includes `LATENCY_MS` because middleware observes the complete handler call.
- The in-flight gauge is operational context, not a standalone availability SLI.
- The simulated-failure counter confirms injected faults, but must not replace
  the HTTP 5xx ratio: analysis should judge what clients actually observed.
- Build info identifies an instance's release. It must not be joined into every
  request series inside the application.

## Future application SLI queries

These examples are syntactically realistic but currently application-level and
unscoped. A later Prometheus/Kubernetes stage will provide target or workload
dimensions that distinguish stable from candidate. This application does not
invent those infrastructure labels.

### Request rate

```promql
sum(
  rate(
    progressive_demo_api_http_requests_total{
      route="/api/demo"
    }[2m]
  )
)
```

### 5xx error rate

The release error SLI is 5xx responses divided by all demo requests:

```promql
sum(
  rate(
    progressive_demo_api_http_requests_total{
      route="/api/demo",
      status_code=~"5.."
    }[2m]
  )
)
/
sum(
  rate(
    progressive_demo_api_http_requests_total{
      route="/api/demo"
    }[2m]
  )
)
```

Consumers must define how to handle a zero denominator before using this in an
automated gate; no-traffic behavior is intentionally deferred to analysis design.

### Success rate

The initial success SLI treats 2xx responses as successful:

```promql
sum(
  rate(
    progressive_demo_api_http_requests_total{
      route="/api/demo",
      status_code=~"2.."
    }[2m]
  )
)
/
sum(
  rate(
    progressive_demo_api_http_requests_total{
      route="/api/demo"
    }[2m]
  )
)
```

### P95 latency

```promql
histogram_quantile(
  0.95,
  sum by (le) (
    rate(
      progressive_demo_api_http_request_duration_seconds_bucket{
        route="/api/demo"
      }[2m]
    )
  )
)
```

### Request count as a gate precondition

Analysis should also confirm sufficient traffic before interpreting a ratio:

```promql
sum(
  increase(
    progressive_demo_api_http_requests_total{
      route="/api/demo"
    }[2m]
  )
)
```

Stage 8 implements these SLI queries in the central
[`standard-production`](../../platform/argo-rollouts/analysis/standard-production.yaml)
ClusterAnalysisTemplate with candidate target-label selectors and deliberate
no-data handling. No alert, recording rule, scrape resource, or Prometheus
server is created.
