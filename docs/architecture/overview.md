# Architecture overview

## Delivery control flow

The intended delivery system separates artifact production from desired-state
reconciliation and runtime release progression:

```text
Developer
    ↓
GitHub
    ↓
GitHub Actions
    ↓
Test / Build / Scan / SBOM / Sign
    ↓
Container Registry
    ↓
GitOps desired-state change
    ↓
Argo CD
    ↓
Kubernetes
    ↓
Argo Rollouts
    ↓
Istio Traffic Management
    ↓
Stable + Candidate
    ↓
Prometheus / Observability
    ↓
Analysis
    ├── PASS → Promote
    └── FAIL → Abort / Rollback
```

This is the target platform architecture. The Demo API exposes a local
Prometheus application metrics contract and now has offline-rendered Argo CD,
Argo Rollouts, and Istio platform/workload contracts. None of those controllers
has been installed, integrated, or validated against Kubernetes.

## Feature-delivery flow

Feature exposure is an application concern with a provider-neutral boundary:

```text
Application
    ↓
OpenFeature
    ↓
Feature Flag Provider
    ↓
Targeting / Percentage Rollout / Kill Switch
```

A feature rollback changes runtime behavior without necessarily changing the
deployed artifact. A deployment rollback changes the running artifact or
configuration. Keeping these mechanisms separate reduces release coupling and
makes their risks and audit trails explicit.

## Separation of concerns

### Continuous integration

CI will test source, build immutable artifacts, scan them, produce an SBOM, and
attach provenance or signatures. It creates evidence and proposes desired-state
changes; it does not directly deploy production workloads.

### GitOps and continuous delivery

Git now holds the reviewed Demo API desired-state model for dev, staging, and
production. Argo CD is configured to detect drift and reconcile that state into
Kubernetes. Environment promotion and emergency changes must remain auditable;
runtime reconciliation is still pending.

### Progressive delivery

Argo Rollouts will coordinate candidate progression, pause points, analysis,
promotion, abort, and deployment rollback. Strategy definitions should be
reusable across services.

### Traffic management

Istio will shift traffic between stable and candidate revisions. Traffic
policy is distinct from rollout orchestration so each layer has a clear owner
and independently observable behavior.

### Observability

Metrics, logs, traces, and release events will provide both operator context
and machine-consumable analysis signals. A deployment cannot be considered
safe merely because Kubernetes accepted its resources.

### Feature delivery

OpenFeature provides an application-facing abstraction over targeting,
percentage rollout, and kill-switch behavior. Feature exposure can progress or
reverse independently of deployment traffic.

### Policy and security

Supply-chain verification and admission policy will enforce artifact and
workload requirements. Controls should be automated, versioned, testable, and
observable, with documented exception handling.

## Validation boundary

Static documentation, repository checks, and local application instrumentation
tests validate the current scope. Prometheus server ingestion, component
interoperability, traffic behavior, automated analysis, rollback, and policy
enforcement require future integration and live-cluster evidence.
