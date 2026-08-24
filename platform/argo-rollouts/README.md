# Argo Rollouts controller dependency

This directory defines the centrally owned Argo Rollouts controller dependency.
It does not vendor the upstream chart and does not install anything by itself.

## Version and installation contract

`version.env` is the machine-readable source for:

- Argo Rollouts application `v1.9.1`;
- official `argo-rollouts` Helm chart `2.41.1`;
- intended controller namespace `argo-rollouts`.

`values.yaml` configures an intended cluster-wide installation with CRD creation
and retention enabled, two controller replicas, and cluster RBAC. Provider-specific
traffic RBAC, the dashboard, the metrics Service, and ServiceMonitor are disabled.
No notification credentials, secrets, or traffic-router configuration exists.

The controller and Rollout CRDs are platform dependencies shared by application
namespaces. They must not be copied into every application chart.

Application charts now own and declare their ordered canary steps. This central
platform dependency supplies the controller that interprets those desired steps
and reconciles ReplicaSets; it does not prescribe each application's sequence.

## Local rendering

The validation command fetches the exact pinned official chart without adding a
Helm repository, verifies chart `2.41.1` maps to appVersion `v1.9.1`, includes
CRDs in the render, checks important controller/RBAC invariants, and validates
the rendered Demo API Rollout against the pinned CRD's OpenAPI schema:

```bash
make argo-rollouts-controller-check
make argo-rollouts-controller-render
```

The check requires Helm, Python 3 with PyYAML/jsonschema, and network access to
`https://argoproj.github.io/argo-helm`. The chart is downloaded into a temporary
directory and removed afterward; it is never vendored.

`make ci-local` intentionally excludes this dependency check so its existing
repository/application checks do not acquire a hidden network dependency. The
separate hosted CI job and explicit local target surface network failures.

## Runtime boundary

A future platform installation process will install this chart once per cluster
in the pinned namespace. That operation requires Kubernetes credentials,
appropriate cluster-wide RBAC authority, CRD admission, controller startup, and
reconciliation evidence. None of those actions occurred in Stage 6.

Stage 7 adds application canary steps only. Controller execution, timed-pause
behavior, manual promotion, abort, and traffic distribution remain pending live
cluster validation.

The dashboard is disabled because it is not required by the reconciliation
engine and the project has a separate future portal stage. Metrics exposure and
ServiceMonitor integration wait for the observability-platform stage.
