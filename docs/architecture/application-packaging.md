# Application packaging contract

Stage 5 defines how a validated Demo API container is represented as reusable
Kubernetes resources. It establishes packaging, not delivery automation.

```text
Application source
        |
        v
Container image
        |
        v
Helm chart
        |
        v
Rendered workload + Service
```

Each boundary has a distinct responsibility:

- The application source defines runtime behavior and configuration semantics.
- The container image packages the executable and its minimal runtime.
- The Helm chart maps an image and public values into Kubernetes resources.
- Rendered manifests are desired-state input; rendering does not apply them.

## Helm's responsibility

Helm answers how the application is represented in Kubernetes. The Demo API
chart owns resource naming, stable labels and selectors, the image reference,
replica count, Service exposure, and translation of the existing six runtime
settings into environment variables. Its JSON Schema protects that public
values contract before rendering.

The chart supports mutable `repository:tag` references for local workflows and
immutable `repository@sha256:digest` references for future production GitOps.
When a digest exists it takes precedence; Helm never combines it with the tag.
`Chart.yaml`'s `appVersion` is package metadata, not the immutable deployed
artifact identity.

The application port is intentionally singular. `application.port` drives the
container's named `http` port and `PORT`; the Service targets the port by name.
This prevents configuration drift while leaving the externally visible Service
port configurable.

## Delivery boundaries

These tools solve different problems:

- **Helm** defines how an application is rendered as Kubernetes resources.
- **Argo CD** will define how reviewed desired state reaches and is reconciled
  with a cluster.
- **Argo Rollouts** will define how a new version progressively receives traffic
  and how promotion or abort occurs.

Helm rendering is therefore neither continuous delivery nor progressive
delivery. A successful Stage 5 check proves chart structure and values behavior;
it does not prove that Kubernetes accepted, scheduled, or served the workload.

## Current workload boundary

Stage 5 initially rendered an ordinary `apps/v1` Deployment. Stage 6 replaces
that workload with one `argoproj.io/v1alpha1` Rollout while retaining the core
`v1` Service and every packaging input. Selectors use only application name and
Helm release instance, so changing an application version, release ID, tag, or
digest cannot mutate the Rollout selector.

The workload deliberately omits probes, resources, security contexts,
autoscaling, disruption controls, topology policy, network policy, ingress,
hooks, ConfigMaps, Secrets, and CRDs. Stage 19 will design workload hardening.
Stage 6 adds only basic rolling bounds to a step-free canary strategy. Explicit
progression, traffic routing, and analysis remain outside the packaging contract.

## Validation evidence

On 2026-08-24, Helm v3.20.1 successfully linted and rendered the chart locally.
Repository checks verified default, healthy, broken/slow, tag, and digest cases;
representative invalid schema values; stable resource kinds and selectors; and
the absence of future-stage resources. No Kubernetes cluster was contacted.

Stage 6 reran these checks after the workload migrated to a step-free Rollout
and separately reproduced the pinned controller chart and Rollout CRD render.

Neither kubeconform nor kubeval is installed. Although kubectl is available,
its client-side apply validation can depend on API discovery and was not used
as an offline schema validator. Kubernetes OpenAPI and runtime validation remain
deferred until a suitable validator or cluster is deliberately in scope.
