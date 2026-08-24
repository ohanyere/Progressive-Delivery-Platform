# Automated analysis

Stage 8 connects the Stage 2 application metrics contract to the Stage 7 canary
sequence. It defines the first closed-loop delivery policy, but only its static
contract is implemented. Stage 13 now supplies a statically validated Prometheus
platform, PodMonitor, target-label enrichment, and stable endpoint. No Kubernetes
runtime is available to prove scraping or execute an AnalysisRun.

## Central policy ownership

An `AnalysisTemplate` is namespaced and is normally owned beside one workload.
A `ClusterAnalysisTemplate` is cluster-scoped and can be reused by Rollouts in
many namespaces. The platform therefore owns one
`ClusterAnalysisTemplate/standard-production`; the Demo API chart renders only
its Rollout and Service and references that approved profile with
`clusterScope: true`.

```text
application                         central platform
Rollout --------------------------> standard-production
  workload identity                  PromQL and thresholds
  approved profile reference         Prometheus endpoint
```

Applications cannot replace the standard sequence with raw values or weaken
the thresholds. Introducing another approved profile requires a reviewed
platform policy and values-schema change.

## Analysis lifecycle

Each inline analysis step creates an AnalysisRun and blocks progression:

```text
Rollout
  |
  v
latest ReplicaSet hash
  |
  v
ClusterAnalysisTemplate
  |
  v
Prometheus
  |
  v
candidate metrics
  +-- Successful   -> continue
  +-- Failed       -> abort
  `-- Inconclusive -> stop for investigation and operator decision
```

Inline analysis is used instead of background analysis so every exposure level
has an explicit soak-and-evaluate boundary. The manual gate remains after the
successful 50% analysis; automation supplies a health decision, while the human
gate supplies production-governance approval.

## Workload identity and scrape-label contract

Every analysis invocation passes only:

- `namespace`, from Rollout `metadata.namespace`;
- `application-name`, from the Rollout's `app.kubernetes.io/name` label;
- `candidate-hash`, from `podTemplateHashValue: Latest`; this strategy-neutral
  name applies to both a Canary candidate and a Blue-Green preview.

Prometheus discovery must enrich scraped series with the bounded target labels
`namespace`, `app`, and `rollouts_pod_template_hash`. Application
instrumentation does not add Kubernetes namespace, Pod, or ReplicaSet identity
to every request series. Stage 13 implements this enrichment through scrape
discovery and supplies the stable endpoint
`http://prometheus.monitoring.svc.cluster.local:9090`.

## Standard production policy

All four metrics use a two-minute lookback and run up to five measurements at a
30-second interval. Each requires three consecutive successful measurements
and fails after more than two failed measurements. If the count is exhausted
without either outcome, the AnalysisRun is Inconclusive.

| Gate | Query contract | Healthy | Failed measurement |
| --- | --- | --- | --- |
| Minimum sample | `increase(http_requests_total[2m])` | at least 20 | exactly zero |
| Error rate | 5xx requests / all requests | at most 0.01 | above 0.01 |
| Success rate | 2xx requests / all requests | at least 0.99 | below 0.99 |
| P95 latency | `histogram_quantile(0.95, ...)` | at most 0.500 seconds | above 0.500 seconds |

Every query filters `route="/api/demo"`, so health/readiness/version traffic
cannot dilute the release SLI. Every query also selects the namespace,
application, and latest ReplicaSet hash. The diagnostic
`progressive_demo_api_simulated_failures_total` metric is deliberately not a
gate; policy uses client-visible status and latency.

## Missing and insufficient evidence

Conditions first require exactly one Prometheus result and reject NaN from both
success and failure expressions. An empty, multi-valued, or NaN result therefore
does not become healthy and leads to an Inconclusive outcome if evidence never
becomes usable. The sample gate treats 20 or more candidate requests as healthy,
repeated zero traffic as failure, and 1–19 requests as insufficient evidence,
which remains Inconclusive when the measurement count is exhausted.

This conservative policy prevents zero traffic from promoting a release while
distinguishing a clear absence of requests from low but ambiguous evidence.

## Canary sequence

```text
5 -> soak 2m -> analysis
20 -> soak 5m -> analysis
50 -> soak 5m -> analysis -> MANUAL PROMOTION GATE
75 -> soak 5m -> analysis
100
```

Historically, Stage 8 traffic was approximately replica-weighted because no
router existed. Stage 11 separates request percentages from Pod counts with
Istio; the same central analysis policy continues selecting the candidate hash.

Stage 9 also reuses this exact policy for Blue-Green pre- and post-promotion
analysis. See the [Blue-Green delivery contract](blue-green-delivery.md).

Stage 10 adds the separate central `standard-comparison` policy for optional
Canary Experiments. `standard-production` asks whether the candidate is
objectively healthy; `standard-comparison` asks whether it is materially worse
than an experiment baseline. Both are platform-owned, and the comparison never
replaces the existing absolute-health gates. See the
[Experiment contract](rollout-experiments.md).

Stage 11 changes how requests reach stable, canary, and Experiment workloads;
it does not change metric names, target-hash selection, thresholds, or either
central policy. See [Istio traffic management](istio-traffic-management.md).

## Future runtime demonstrations

After Stage 13 supplies Prometheus and a cluster is available, a candidate with
`ERROR_RATE=1` should produce candidate 5xx responses, fail the error/success
gates, and cause the controller to abort. A candidate with `LATENCY_MS=1200`
should exceed the 0.500-second p95 objective and fail. These are future expected
tests, not simulated or observed Stage 8 results.

Static checks currently validate the policy structure, PromQL selectors and
thresholds, Argo placeholders, application/platform separation, Rollout step
order, and both resources against the pinned v1.9.1 CRD schemas. `promtool` was
not available, so PromQL parser/execution validation, scrape enrichment,
AnalysisRun creation, measurement outcomes, automatic abort, and operator
recovery all remain pending runtime integration.
