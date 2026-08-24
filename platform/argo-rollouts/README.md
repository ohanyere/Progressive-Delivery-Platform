# Argo Rollouts controller dependency

This directory defines the centrally owned Argo Rollouts controller dependency.
It does not vendor the upstream chart and does not install anything by itself.

## Version and installation contract

`version.env` is the machine-readable source for:

- Argo Rollouts application `v1.9.1`;
- official `argo-rollouts` Helm chart `2.41.1`;
- intended controller namespace `argo-rollouts`.

`values.yaml` configures an intended cluster-wide installation with CRD creation
and retention enabled, two controller replicas, and cluster RBAC. Stage 11
enables only the Istio provider; other traffic-provider RBAC, the dashboard, the
metrics Service, and ServiceMonitor are disabled. No notification credentials
or secrets exist.

The controller, CRDs, and the
[`standard-production`](analysis/standard-production.yaml) absolute-health and
[`standard-comparison`](analysis/standard-comparison.yaml) comparative analysis
policies are platform dependencies shared by application namespaces. They must
not be copied into every application chart.

Application charts own their Rollout, workload configuration, and reference to
an approved analysis profile. The platform owns the profile's PromQL,
thresholds, and stable Prometheus endpoint contract. This prevents each
application from silently weakening the standard production policy.

Applications may now declare Canary or Blue-Green intent. The controller
executes either strategy, mutates Blue-Green active/preview Service selectors,
and runs the same central policy before and after promotion.

For Canary, the controller also mutates stable/canary Service selectors and
Istio VirtualService route weights and manages optional Experiment lifecycles.
The upstream Istio provider RBAC rule grants access to VirtualServices and
DestinationRules as one bundle, although Stage 11 renders no DestinationRule.
RBAC validation proves unrelated traffic providers remain disabled.

## Local rendering

The validation command fetches the exact pinned official chart without adding a
Helm repository, verifies chart `2.41.1` maps to appVersion `v1.9.1`, includes
CRDs in the render, checks important controller/RBAC invariants, and validates
the Demo API Rollout and central ClusterAnalysisTemplate against their pinned
OpenAPI schemas:

```bash
make argo-rollouts-controller-check
make argo-rollouts-controller-render
make argo-rollouts-analysis-check
```

The controller check requires Helm, Python 3 with PyYAML/jsonschema, and network
access to `https://argoproj.github.io/argo-helm`. The chart is downloaded into a
temporary directory and removed afterward; it is never vendored.

`make ci-local` intentionally excludes this dependency check so its existing
repository/application checks do not acquire a hidden network dependency. The
separate hosted CI job and explicit local target surface network failures.

## Runtime boundary

A future platform installation process will install this chart once per cluster
in the pinned namespace. That operation requires Kubernetes credentials,
appropriate cluster-wide RBAC authority, CRD admission, controller startup, and
reconciliation evidence. None of those actions occurred in Stage 6.

Stage 8 adds the shared policy and application reference, not a running
observability stack. Controller execution, AnalysisRun creation, Prometheus
queries, automatic abort, manual promotion, and traffic distribution remain
pending live-cluster validation. Stage 13 now provides the static Prometheus
endpoint and scrape-label enrichment contracts; live execution remains pending.

The dashboard is disabled because it is not required by the reconciliation
engine and the project has a separate future portal stage. Metrics exposure and
ServiceMonitor integration wait for the observability-platform stage.
