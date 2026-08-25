# Progressive Delivery Platform

A production-oriented, incrementally built platform for safe, observable, and
auditable application delivery on Kubernetes.

## The problem

Production releases often combine artifact creation, deployment, traffic
shifting, runtime analysis, and feature exposure into one fragile operation.
This project will provide reusable platform capabilities that separate those
concerns, measure release health, and make abort or rollback paths explicit.

## Goals

- Establish Git as the auditable source of desired state.
- Build immutable, scanned, signed, and traceable artifacts.
- Support canary, blue-green, and experimental delivery patterns.
- Automate health analysis, promotion, abort, and rollback.
- Make metrics, logs, traces, and release events available to operators.
- Separate deployment progression from feature-flag progression.
- Enforce reusable security and policy controls.
- Provide reproducible infrastructure and a developer-facing workflow.

## Architecture direction

The intended path is source control through CI quality and supply-chain gates,
an artifact registry, a GitOps desired-state update, Argo CD reconciliation,
and Argo Rollouts-managed delivery on Kubernetes. Istio will manage traffic;
Prometheus and the observability stack will provide analysis signals. Feature
delivery will use OpenFeature so applications are not coupled to one provider.

See [the architecture overview](docs/architecture/overview.md) and
[engineering principles](docs/architecture/principles.md).

## Planned capabilities

The roadmap includes a demo API, container packaging, CI gates, Helm, Argo CD,
Argo Rollouts, Istio, automated analysis, Prometheus, Grafana, Loki,
OpenTelemetry, feature flags, supply-chain security, Kyverno, notifications,
Terraform, a developer portal, load tests, failure injection, and operational
runbooks. These are planned capabilities, not claims about current behavior.

## Implementation status

Status terms have precise meanings:

- `PLANNED` — architecture or scope is agreed, but implementation has not started.
- `IMPLEMENTED` — code or configuration exists and available static or unit validation has passed.
- `VALIDATED` — functionality has been exercised in its required runtime or integration environment.

| Area | Status | Evidence |
| --- | --- | --- |
| Repository foundation | IMPLEMENTED | Structure, documentation, and repository-only validation |
| Demo API | IMPLEMENTED | Unit tests, static analysis, and local HTTP verification |
| Application metrics contract | IMPLEMENTED | Prometheus instrumentation, contract tests, and local exposition verification |
| Container build and local runtime | VALIDATED | Minimal non-root image and passing local Docker runtime suite |
| CI quality gates | IMPLEMENTED | Workflow, immutable action pins, local-equivalent checks; hosted execution pending |
| Helm application packaging | IMPLEMENTED | Schema-protected Rollout/Service chart and passing local Helm validation |
| Argo Rollouts foundation | IMPLEMENTED | Pinned controller/CRD and application workload contract validated offline |
| Canary delivery | IMPLEMENTED | Analyzed weight/pause sequence and manual gate validated structurally |
| Automated analysis | IMPLEMENTED | Central telemetry policy and inline Rollout gates validated statically |
| Blue-Green delivery | IMPLEMENTED | Selectable active/preview strategy and pre/post analysis validated offline |
| Rollout experiments | IMPLEMENTED | Optional Canary baseline/candidate lifecycle and comparative policy validated offline |
| Istio traffic management | IMPLEMENTED | Pinned control-plane contract and exact Canary routing topology validated offline |
| GitOps and Argo CD | IMPLEMENTED | Pinned reconciliation platform and constrained three-environment desired state validated offline |
| Prometheus and Grafana platform | IMPLEMENTED | Pinned stack, governed PodMonitor, dashboard, stable endpoint, and PromQL parser validated |
| Logging and OpenTelemetry | IMPLEMENTED | OTel application tracing, Collector, Loki, Tempo, and Grafana correlation contracts validated locally/static |
| Feature Flag Platform | IMPLEMENTED | OpenFeature application abstraction, isolated flagd definitions/manifests, targeting, and safe fallback validated locally/static |
| Software Supply Chain Security | IMPLEMENTED | Build-once digest, SBOM, vulnerability, provenance, keyless signing, GitOps immutability, and narrow Kyverno contracts validated locally/static; hosted signing and admission pending |
| Remaining platform capabilities | PLANNED | Defined after Stage 16 in the roadmap |
| Kubernetes integrations | PLANNED | Live cluster validation is unavailable |

For CI, `PASS` means only that a commit satisfies the current build and quality
contract and is acceptable to become a release artifact. It does not mean an
image was published or an application was deployed.

The platform is being implemented code-first while live Kubernetes cluster
validation is temporarily unavailable. Nothing in this repository should be
interpreted as production-validated until its status is explicitly `VALIDATED`.

## Repository structure

| Path | Responsibility |
| --- | --- |
| `apps/` | Application and developer portal source |
| `platform/` | Shared platform component configuration |
| `deploy/` | Application packaging and delivery strategies |
| `gitops/` | Desired state organized by applications, platform, and environment |
| `infra/` | Reproducible infrastructure definitions |
| `tests/` | Unit through end-to-end verification |
| `load-tests/` | Performance and resilience workloads |
| `scripts/` | Bootstrap, validation, demo, and cleanup automation |
| `docs/` | Architecture, decisions, practices, and runbooks |
| `.github/` | Collaboration templates and CI configuration |

## Development philosophy

Work proceeds one roadmap stage at a time. Each change should be small,
reviewable, documented, and supported by the strongest validation currently
available. Runtime claims require runtime evidence; placeholders must never
report false success.

## Testing strategy

Fast static and unit checks will run before slower integration and manifest
tests. Delivery behavior, policy behavior, and end-to-end workflows will gain
dedicated suites. Cluster-dependent checks remain pending until a suitable
environment is available and their results can be recorded honestly.

## Security philosophy

Use least privilege, immutable artifacts, provenance, automated scanning,
policy enforcement, and secret-safe defaults. Credentials, kubeconfigs,
private keys, generated secrets, and Terraform state must never be committed.
Security controls will be testable and auditable rather than relying on manual
convention alone.

## GitOps philosophy

Git records reviewed desired-state changes and Argo CD is configured to
reconcile them once its runtime dependencies exist.
CI will build and verify artifacts but will not directly deploy production
workloads. Emergency procedures must preserve an auditable path back to the
declared desired state.

## Cluster-validation status

No live Kubernetes cluster validation has been performed. The Demo API and its
metrics contract have been exercised as both a local process and a local
distroless container. Its Helm chart and pinned Argo Rollouts and Istio
dependencies have been validated offline, but no CRD or controller was
installed, no sidecar was injected, no Git repository was connected, and no
workload or VirtualService was reconciled. The Stage 13 Prometheus/Grafana and
scrape-discovery contracts render and validate statically, but no server has
been installed and no samples have been scraped. Each future integration remains
`IMPLEMENTED` until exercised against its required environment.

## Roadmap

The staged delivery plan is maintained in [docs/roadmap.md](docs/roadmap.md).
Stages 0–16 establish the repository, local Demo API, application metrics
contract, production-oriented local container, automated CI contract, and Helm
application package using telemetry-gated Canary, Blue-Green, and optional
controlled-comparison contracts with host-level Istio routing and constrained
GitOps desired state, the central metrics platform contract, feature delivery,
and artifact trust through narrow admission policy.
Hosted release/OIDC execution, live Prometheus execution, and Kubernetes runtime validation
remain pending. Later platform capabilities remain planned.

## Development and contribution notes

Start with `make help`, then run `make ci-local` before proposing a change when
Docker is available. The local aggregate excludes the hosted race-detector gate.
Keep changes scoped to one roadmap objective, update status and evidence when
behavior changes, and document architecture-impacting choices with an ADR.
Never commit a local `.env`; copy `.env.example` when local configuration is
introduced in a future stage.
