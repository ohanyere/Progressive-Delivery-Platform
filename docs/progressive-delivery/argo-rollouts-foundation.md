# Argo Rollouts foundation

Stage 6 changes the Demo API workload controller without yet defining a real
progressive canary sequence.

```text
Stage 5                     Stage 6
Deployment                  Rollout
                               |
                               v
                         basic canary strategy
                               |
                               v
                        no progression steps

Stage 7
explicit replica-weighted canary progression: 5 -> 20 -> 50 -> 75 -> 100

Later stages
Prometheus analysis | Istio traffic routing | GitOps | Argo CD
```

Stage 6 intentionally stopped at this boundary. Stage 7 now implements the
step sequence described in the [canary delivery contract](canary-delivery.md),
and Stage 8 adds the central [automated-analysis contract](automated-analysis.md).
Stage 9 adds selectable [Blue-Green delivery](blue-green-delivery.md). Router-
weighted traffic remains absent.

## Controller relationship

Argo Rollouts is a Kubernetes controller and CRD system, not merely application
Helm YAML:

```text
Kubernetes API
      |
      v
Rollout custom resource
      |
      v
Argo Rollouts controller
      |
      v
ReplicaSets
      |
      v
Pods
```

The application chart renders the desired Rollout custom resource. The central
platform separately owns the pinned controller and CRDs that interpret it. The
Rollout cannot reconcile in a cluster until that dependency is installed.

## Ownership boundary

The application package owns:

- the Rollout specification and Pod template;
- image reference and runtime configuration;
- replica count and basic rolling bounds;
- the ordinary application Service.

The central platform owns:

- the Argo Rollouts controller and Rollout CRDs;
- future shared AnalysisTemplates and traffic integrations;
- platform policy and platform-level observability.

The controller is installed centrally rather than duplicated into application
charts. This keeps application releases independent from controller lifecycle
and cluster-wide RBAC.

## Stage 6 canary semantics

The Rollout has a canary strategy with `maxSurge` and `maxUnavailable`, but no
steps. In this mode the controller manages ReplicaSet scaling similarly to a
normal rolling update. The single Kubernetes Service selects Pods through the
same stable application name/instance labels used by the Rollout template.

Without a traffic router, request distribution is influenced by eligible Pod
replica counts. There is no exact service-mesh percentage guarantee and no
claim of 5%, 20%, or 50% traffic progression in Stage 6. Stable/canary Services,
explicit steps, and operational promotion behavior belong to Stage 7; Istio
traffic routing belongs to Stage 11; analysis belongs to Stage 8.

## Validation boundary

Local checks prove that the application chart renders exactly one Rollout and
one Service, and that the pinned upstream chart renders controller resources,
RBAC, and the Rollout CRD. They do not prove Kubernetes CRD admission,
controller availability, ReplicaSet reconciliation, Pod scheduling, traffic
behavior, promotion, abort, or rollback. No Kubernetes cluster was contacted.
