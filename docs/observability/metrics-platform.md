# Metrics platform

Stage 13 implements this static runtime contract:

```text
application -> /metrics -> PodMonitor -> Prometheus Operator -> Prometheus
                                                               |-> Argo Rollouts analysis
                                                               `-> Grafana
```

Instrumentation is application-owned and remains the bounded Stage 2 metric
contract. Collection discovery, retention/query, the standard dashboard, and
future rule policy are platform-owned. Argo Rollouts owns deployment decisions;
Grafana visualizes signals and does not define release health.

## Operator resource model

A PodMonitor CRD adds the Kubernetes API type for Pod discovery. The Demo API
PodMonitor CR is an instance. Prometheus Operator watches approved instances and
generates scrape configuration; Prometheus scrapes, stores, and queries samples.
This mirrors the Rollout CRD, Rollout CR, and Argo Rollouts controller model.

PodMonitor is used instead of ServiceMonitor because analysis must identify
Rollout and Experiment revisions without temporary Service names. Its selector
uses only `app.kubernetes.io/name` and `app.kubernetes.io/instance`, so it finds
stable/candidate Canary Pods, active/preview Blue-Green Pods, and
baseline/candidate Experiment Pods. Istio routes traffic while PodMonitor
observes all Pods; those systems are independent.

The endpoint scrapes named port `http`, path `/metrics`, every 15 seconds.

| Kubernetes discovery metadata | Stored target label |
| --- | --- |
| `__meta_kubernetes_namespace` | `namespace` |
| `__meta_kubernetes_pod_label_app_kubernetes_io_name` | `app` |
| `__meta_kubernetes_pod_label_rollouts_pod_template_hash` | `rollouts_pod_template_hash` |

Argo Rollouts writes `rollouts-pod-template-hash` on controlled Pods. An
AnalysisRun candidate hash therefore filters the enriched target label to all
candidate Pods; Experiment hashes isolate both sides. Go metrics do not gain
namespace, Pod, node, IP, UID, release ID, or request ID labels.

Production and comparison queries sum request counters across every Pod in a
revision. Minimum sample means 20 requests across the candidate, not per Pod.
Ratios aggregate numerator and denominator separately. P95 aggregates buckets
with `sum by (le)` after revision filtering. Comparisons aggregate each revision
before comparing its SLI.

## Validation and limitations

Implemented: exact chart/operator/image pins, topology/configuration, governed
monitor selectors, 15-day retention, datasource/dashboard, stable Service,
chart/environment renders, CRD presence, and a pinned PromQL parser workflow.
The pinned Prometheus 3.13.2 image was pulled successfully on 2026-08-25 and
`promtool` parsed all nine analysis rules successfully.
Fixtures substitute deterministic values for Argo placeholders and will prove
syntax when the pinned image is available; they are not runtime evidence.

Runtime-pending: installation, namespace labels, discovery, scraping, enrichment,
ingestion rate, TSDB disk/memory, query latency, storage durability, HA/failover,
Grafana access/live panels, AnalysisRun execution, and Alertmanager delivery.
Long-term storage is deferred. This platform is not production-sized until these
are measured on a real cluster.

Arbitrary monitoring CRs can expose endpoints, leak data, or overload the plane.
Generated monitors and selectors are the current governance layer; enterprise
RBAC/admission enforcement remains later work.
