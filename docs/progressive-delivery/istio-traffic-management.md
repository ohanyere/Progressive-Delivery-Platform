# Istio traffic management

Stage 11 replaces replica-weight approximation with router-controlled mesh HTTP
percentages. The implementation is complete and validated offline; no Istio
component, sidecar, VirtualService reconciliation, or traffic split has been
exercised in Kubernetes.

## Intent and implementation boundary

An application developer selects the delivery behavior:

```yaml
delivery:
  strategy: canary
  profile: standard-production
```

The platform selects and wires the implementation:

```text
Argo Rollout
  +-- stable Service (the existing application name)
  +-- canary Service (<fullname>-canary)
  +-- Istio VirtualService (<fullname>-traffic, route primary)
  +-- standard-production ClusterAnalysisTemplate
  `-- centrally installed Argo Rollouts and Istio control planes
```

The developer does not choose Envoy, the provider, VirtualService shape, route
name, Istio namespace, or controller RBAC. Blue-Green remains a selector-cutover
strategy and does not render this VirtualService.

## Control flow

```text
Rollout setWeight
       |
Argo Rollouts controller
       | updates desired weights
networking.istio.io/v1 VirtualService
       |
istiod control plane
       | distributes proxy configuration
Envoy sidecars in mesh-enrolled callers/workloads
       |
stable and candidate Services
```

Argo Rollouts is the progressive-delivery controller. It reconciles Rollouts,
AnalysisRuns, Experiments, Service selectors, and VirtualService weights.
`istiod` is the Istio control plane: it watches networking configuration and
programs proxies. Envoy is the data plane and handles actual requests. A
VirtualService declares routing policy but does not itself proxy traffic.

## Host-level mesh routing

Stage 11 uses host-level routing: the `primary` HTTP route has one destination
for the stable Service and one for the canary Service. It uses the reserved
`mesh` gateway, so this contract applies to internal mesh traffic and introduces
no ingress Gateway. The committed initial topology is always stable `100` and
canary `0`; Helm never attempts to persist a rollout's transient step weight.

During reconciliation the intended changes are:

| Rollout step | Stable route | Canary route |
| --- | ---: | ---: |
| `setWeight: 5` | 95 | 5 |
| `setWeight: 20` | 80 | 20 |
| `setWeight: 50` | 50 | 50 |
| `setWeight: 75` | 25 | 75 |
| `setWeight: 100` | 0 | 100 |

Unlike Stages 7–10, these request percentages are independent of stable and
candidate replica counts. The table is configured intent, not live evidence.
Stage 11 does not add `setCanaryScale`; workload scaling and HPA interaction
remain future runtime design work.

Both static Services begin with the same base selector and no
`rollouts-pod-template-hash`. Argo Rollouts adds and changes that hash selector
at runtime. Preserving the original Service as `stableService` keeps the normal
application hostname stable for consumers.

## Routed experiments

When the optional Experiment is enabled, its stable baseline and canary
candidate templates each carry platform-owned `weight: 5`. Argo dynamically
creates a Service for each template and temporarily routes the intended split:

```text
ordinary stable stack   90%
experiment baseline      5%
experiment candidate     5%
                        ----
                        100%
```

Applications cannot override these weights. The existing minimum of 20 requests
per side over two minutes remains unchanged. Low-volume workloads can still
lack enough evidence and may eventually require another approved profile or
synthetic augmentation.

## Mesh enrollment and security boundary

Exact behavior requires participating callers and workloads to have sidecars.
The application chart does not create or label namespaces. A future environment
layer must centrally manage namespace injection/revision labels and verify proxy
readiness. Ambient mode is not used.

The Argo Rollouts controller has only the chart's Istio provider enabled. The
pinned upstream provider rule grants read/update/patch/list/watch for both
`virtualservices` and `destinationrules`; those resources are bundled by the
upstream chart even though Stage 11 creates no DestinationRule. RBAC for SMI,
Ambassador, AWS routers, App Mesh, Traefik, APISIX, Contour, Gloo, and Gateway
API is disabled.

## Explicit boundaries

The application chart renders no DestinationRule, Gateway, ServiceEntry,
Sidecar, PeerAuthentication, AuthorizationPolicy, RequestAuthentication, or
EnvoyFilter. DestinationRule subset routing remains a possible future design
for load balancing, connection pools, outlier detection, or subsets; it is not
needed for the explicit-host model.

Offline validation proves resource counts, cross-resource names, route shape,
initial weight invariants, pinned Rollout and VirtualService schemas, provider
RBAC, and Blue-Green isolation. Installation, sidecar injection, selector and
route mutation, proxy convergence, exact live 5/20/50/75 percentages, failure
behavior, and weighted Experiment traffic remain pending.

Stage 13 does not change this routing model. Istio/Envoy routes requests,
Prometheus observes workload behavior through PodMonitor, and Argo Rollouts uses
those observations when deciding progression. Traffic control and collection
remain separate control planes.
