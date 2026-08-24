# Progressive Delivery Demo API chart

This Helm v3 application chart packages the existing Demo API container as a
normal Kubernetes Deployment and one Service. Stage 5 defines packaging only;
progressive-delivery behavior is intentionally introduced in subsequent stages.

## Prerequisites

- Helm 3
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

No cluster installation was performed as part of Stage 5.

## Public values

| Value | Default | Purpose |
| --- | --- | --- |
| `replicaCount` | `2` | Number of Deployment replicas |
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

The Deployment passes all six existing non-secret Demo API settings directly as
environment variables. A ConfigMap or Secret would add indirection without a
current requirement.

## Validation and current limitations

From the repository root, run:

```bash
make demo-api-chart-check
```

The values schema protects important public inputs. The validation suite checks
default, healthy, broken/slow, tag, and digest rendering; representative schema
failures; stable resource kinds; and the absence of future-stage resources.

This initial workload intentionally has no probes, resources, security contexts,
autoscaling, disruption policy, network policy, ingress, hooks, or CRDs. Runtime
hardening belongs to Stage 19. Stage 6 will separately design the replacement of
the Deployment with an Argo Rollouts resource; this chart contains no rollout,
traffic-splitting, promotion, or analysis configuration.
