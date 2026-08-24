# Progressive Delivery Demo API chart

This Helm v3 application chart packages the existing Demo API container as one
Argo Rollouts Rollout and one ordinary Kubernetes Service. Stage 8 gates its
progressive canary sequence with a centrally owned automated-analysis policy.
It still has no service-mesh traffic routing.

## Prerequisites

- Helm 3
- Argo Rollouts CRDs and controller when installing into a cluster
- access to a Kubernetes cluster only when installing; linting and rendering
  are fully local
- an image reference reachable by the target cluster when installing

## Render or install

Render without contacting a cluster:

```bash
helm lint deploy/helm/demo-api
helm template demo-api deploy/helm/demo-api
```

Install into the current Kubernetes context only when a cluster is deliberately
in scope:

```bash
helm install demo-api deploy/helm/demo-api
```

No cluster installation was performed during Stages 5–8.

## Public values

| Value | Default | Purpose |
| --- | --- | --- |
| `replicaCount` | `2` | Desired number of Rollout replicas |
| `image.repository` | `progressive-demo-api` | Image repository without tag or digest |
| `image.tag` | `local` | Mutable image tag used when no digest is set |
| `image.digest` | empty | Immutable `sha256:` digest; takes precedence over tag |
| `image.pullPolicy` | `IfNotPresent` | Kubernetes image pull policy |
| `service.type` | `ClusterIP` | Kubernetes Service type |
| `service.port` | `80` | Service-facing TCP port |
| `application.port` | `8080` | Container port and `PORT` value |
| `application.name` | `progressive-demo-api` | `APP_NAME` value |
| `application.version` | `dev` | `APP_VERSION` value and version label |
| `application.releaseId` | `local` | `RELEASE_ID` value |
| `application.errorRate` | `0` | `ERROR_RATE` value from 0 through 1 |
| `application.latencyMs` | `0` | Non-negative `LATENCY_MS` value |
| `rollout.revisionHistoryLimit` | `5` | ReplicaSet revisions retained by the Rollout |
| `rollout.progressDeadlineSeconds` | `600` | Deadline for rollout progress |
| `rollout.maxSurge` | `25%` | Basic canary rolling surge bound |
| `rollout.maxUnavailable` | `0` | Basic canary unavailability bound |
| `rollout.canary.profile` | `standard-production` | Approved central analysis profile; currently the only allowed value |
| `nameOverride` | empty | Override the chart-derived name |
| `fullnameOverride` | empty | Override the complete release resource name |

`Chart.yaml`'s `appVersion` is descriptive chart metadata; it is not an
immutable deployment identity. Set `application.version`, `application.releaseId`,
and the image reference explicitly for a real release.

### Tag and digest images

With no digest, the image renders as `repository:tag`:

```bash
helm template demo-api deploy/helm/demo-api \
  --set image.repository=registry.example.com/team/demo-api \
  --set image.tag=v2
```

When `image.digest` is non-empty, it takes precedence and renders
`repository@digest`; the tag is not appended. Production GitOps should prefer
this immutable form:

```bash
helm template demo-api deploy/helm/demo-api \
  --set image.repository=registry.example.com/team/demo-api \
  --set-string image.digest=sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
```

## Workload and Service behavior

The single `application.port` value drives the container's named `http` port and
the `PORT` environment variable. The Service maps its configurable port to that
named target, preventing numeric target-port drift. Stable selectors contain
only the release name and application name; application versions, release IDs,
and image references are labels or configuration, never selectors.

The Rollout Pod template passes all six existing non-secret Demo API settings directly as
environment variables. A ConfigMap or Secret would add indirection without a
current requirement.

The standard sequence requests 5%, waits 2 minutes, runs analysis; requests 20%,
waits 5 minutes, runs analysis; requests 50%, waits 5 minutes, runs analysis,
then waits at the indefinite manual gate; requests 75%, waits 5 minutes, runs
analysis; and finally requests 100%.

Each inline analysis references the central
`ClusterAnalysisTemplate/standard-production` with `clusterScope: true` and
passes namespace, application name, and the latest ReplicaSet hash. The chart
does not contain PromQL or thresholds. Raw custom step arrays are no longer a
public value because they could bypass the required production safety gates.

Without a traffic router, Argo Rollouts approximates requested weights through
ReplicaSet scaling. These values are not exact HTTP percentages, especially at
the default two replicas. The single Service continues selecting eligible Pods
by stable base labels. The manual `pause: {}` follows successful 50% analysis
and requires an operator promotion command in a future live environment.

## Validation and current limitations

From the repository root, run:

```bash
make demo-api-chart-check
```

The values schema protects important public inputs. The validation suite checks
default, healthy, broken, slow, tag, and digest rendering; representative schema
failures; the exact analyzed sequence and arguments; manual-pause semantics;
stable resource kinds; and future-stage boundaries. Semantic inspection
requires Python 3 with PyYAML in addition to Helm.

This initial workload intentionally has no probes, resources, security contexts,
autoscaling, disruption policy, network policy, ingress, hooks, or CRDs. Runtime
hardening belongs to Stage 19. The central Prometheus endpoint and target labels
are unfulfilled runtime dependencies; the chart contains no analysis policy,
traffic router, extra traffic Service, blue-green strategy, or rollback window.
See the [automated-analysis contract](../../../docs/progressive-delivery/automated-analysis.md).
