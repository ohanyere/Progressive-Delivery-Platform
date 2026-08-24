# GitOps delivery with Argo CD

Stage 12 establishes Git as desired-state authority and Argo CD as the
continuous reconciliation layer. The manifests and policies are implemented and
validated offline; there is no Argo CD installation, repository connection,
cluster credential, sync, health, prune, or self-heal runtime evidence.

## Delivery control flow

```text
CI validates source and artifacts
        |
reviewed Git desired-state change
        |
Argo CD detects and reconciles Git
        |
Kubernetes API stores the Rollout and routing topology
        |
Argo Rollouts executes Canary/Blue-Green progression and analysis
        |
Istio/Envoy enforces routed traffic
```

CI is not the deployment reconciler. Normal delivery must not use GitHub Actions
to run `kubectl apply`, `helm upgrade`, or `argocd app sync`. Argo CD reconciles
desired resources; it does not execute Canary or Blue-Green logic. Argo Rollouts
watches the reconciled Rollout and performs progressive delivery.

## Packaging and environment ownership

[`deploy/helm/demo-api`](../../deploy/helm/demo-api) owns templates, schema, and
deployment mechanics. [`gitops/environments`](../../gitops/environments) owns
the intended image reference, release identity, replica count, delivery
strategy, and environment configuration.

| Environment | Replicas | Strategy | Experiment | Image state |
| --- | ---: | --- | --- | --- |
| dev | 1 | Canary | disabled | explicit non-live dev placeholder |
| staging | 2 | Canary | enabled | explicit non-live staging placeholder |
| production | 3 | Canary | disabled | explicit non-live production placeholder |

All three use `standard-production`; staging exercises the approved comparison
profile. Blue-Green remains supported but is not enabled merely to demonstrate
every feature. No environment file contains credentials or a `latest` tag.

Production currently has no real artifact, so its tag is visibly a placeholder
and digest is empty. Before live use, production desired state must use a
verified `repository@sha256:digest`. Future release automation may propose a
reviewed Git change to that digest; Stage 12 does not edit Git, create promotion
PRs, install Image Updater, or fabricate provenance.

## Project and ApplicationSet

`AppProject/progressive-delivery` accepts only the unmistakably non-live source
`https://example.invalid/progressive-delivery.git` and the in-cluster API server.
It restricts destinations to `demo-api-dev`, `demo-api-staging`, and
`demo-api-production`. Namespaced Git-managed kinds are limited to Service,
Rollout, and VirtualService. It grants no cluster-resource whitelist, so the
application domain cannot create Namespaces, CRDs, ClusterRoles, or central
platform controllers.

The placeholder repository must be replaced before live use. The environment
platform—not the application chart or `CreateNamespace`—must provision each
namespace and its Istio injection/revision labels.

A focused list-generator ApplicationSet removes three mostly identical
Applications while leaving each environment and namespace explicit. It uses
`targetRevision: main` as the intended future branch contract. Production
maturity may introduce protected release references or path-specific approval,
but no SHA or remote is invented now. Cluster/SCM generators and App-of-Apps add
no value for this single-service model.

At larger scale, a service catalog or platform declaration can generate GitOps
metadata consumed by ApplicationSet generators across service, environment,
cluster, and region. Operators should not hand-author thousands of Applications.

## Reconciliation policy

Dev, staging, and production all enable automatic sync with `prune: true` and
`selfHeal: true`. Production approval happens before a desired-state change is
merged; clicking Sync is not the primary approval mechanism.

```text
Git-owned resource deleted -> Argo CD prune -> live resource removed
manual Git-owned field edit -> drift -> Argo CD self-heals from Git
```

`FailOnSharedResource=true` rejects accidental shared ownership.
`ApplyOutOfSyncOnly=true` avoids reapplying already-synced resources.
`RespectIgnoreDifferences=true` prevents sync from overwriting the narrowly
ignored controller-owned fields on resources that already exist.

No `resources-finalizer.argocd.argoproj.io` is set. Automated pruning inside an
active Application remains enabled, but deleting an Application/ApplicationSet
does not silently claim a cascading workload-deletion policy. Destructive
application lifecycle and propagation semantics require explicit future
governance.

## Field and resource ownership

| Owner | Responsibility |
| --- | --- |
| Git and Argo CD | Rollout desired spec, Service base configuration, VirtualService topology, environment values |
| Argo Rollouts | ReplicaSets, AnalysisRuns, Experiments, Rollout status, dynamic Service hash selectors, VirtualService traffic weights |
| Istio | Envoy configuration distribution and runtime traffic enforcement |
| Kubernetes controllers | Pods, ReplicaSet reconciliation, and Service endpoint membership |

Generated ReplicaSets, AnalysisRuns, and Experiments never appear under
`gitops/`. Platform installations for Argo CD, Argo Rollouts, and Istio are also
separate from the Demo API Application lifecycle.

### Drift categories

1. Illegitimate drift, such as a manually changed replica count, is visible and
   self-healed from Git.
2. Controller-owned state is ignored only at its precise field: the
   `rollouts-pod-template-hash` Service selector key and weights under the named
   `primary` VirtualService route. Base selectors and all other routing topology
   remain Git-governed.
3. Generated resources are owned by their controllers and are not desired-state
   objects in this Application.

Path-based rules are narrower and easier to audit than ignoring every field
written by a managed-fields manager. The rules follow the Argo Rollouts Istio
integration guidance and combine with `RespectIgnoreDifferences` and
`ApplyOutOfSyncOnly` to prevent Argo CD from restoring 100/0 during progression.

Argo CD `v3.5.1` already bundles Rollout health logic for Healthy, Progressing,
Degraded, and Suspended/paused states. No redundant central Lua override is
required. Actual Application health remains untested without a cluster.

## Two approval controls

- Desired-state approval asks whether release X should enter an environment.
  That belongs to Git review and branch/path governance.
- Rollout promotion approval asks whether an already-reconciled candidate should
  pass its 50% Canary pause or Blue-Green cutover gate. Argo Rollouts owns it.

Merging approved production state permits Argo CD to reconcile automatically;
it does not bypass the separate runtime promotion gate.

## Bootstrap and current boundaries

Argo CD cannot reconcile itself before it exists. A future bootstrap mechanism
must install the pinned central chart, configure a real repository and cluster
credentials through secret management, create/enroll destination namespaces,
and then submit the Project/ApplicationSet. Self-management can follow later.

Stage 12 adds no sync waves because Argo Rollouts and Istio are explicit platform
prerequisites, no image automation, no secrets, no multi-cluster inventory, and
no deployment from CI. Repository access, initial sync, pruning, self-healing,
health propagation, dynamic-field coexistence, and Rollout behavior remain
pending live validation.

Stage 13 adds the application-owned `PodMonitor` to each environment render and
the AppProject namespaced allowlist. The project does not allow Prometheus,
Alertmanager, PrometheusRule, or CRDs; these remain centrally owned under
`platform/observability`, outside the Demo API Application lifecycle.
