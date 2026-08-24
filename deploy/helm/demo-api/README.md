# Progressive Delivery Demo API chart

This Helm v3 application chart packages the existing Demo API container as one
Argo Rollouts Rollout with selectable Canary or Blue-Green delivery. Both reuse
the centrally owned automated-analysis policy. Canary renders one Service;
Blue-Green renders primary/active and preview Services. Neither uses a service
mesh.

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

No cluster installation was performed during Stages 5–10.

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
| `delivery.strategy` | `canary` | Delivery intent: `canary` or `blueGreen` |
| `delivery.profile` | `standard-production` | Approved central analysis profile; currently the only allowed value |
| `delivery.blueGreen.scaleDownDelaySeconds` | `30` | Delay before the old active ReplicaSet scales down; minimum 30 |
| `delivery.experiment.enabled` | `false` | Add the controlled baseline/candidate gate to Canary |
| `delivery.experiment.profile` | `standard-comparison` | Approved central comparative analysis profile |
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
passes namespace, application name, and the latest ReplicaSet as
`candidate-hash`. The chart
does not contain PromQL or thresholds. Raw custom step arrays are no longer a
public value because they could bypass the required production safety gates.

Without a traffic router, Argo Rollouts approximates requested weights through
ReplicaSet scaling. These values are not exact HTTP percentages, especially at
the default two replicas. The single Service continues selecting eligible Pods
by stable base labels. The manual `pause: {}` follows successful 50% analysis
and requires an operator promotion command in a future live environment.

### Optional Canary experiment

Enable the Stage 10 comparison gate explicitly:

```bash
helm template demo-api deploy/helm/demo-api \
  --set delivery.experiment.enabled=true
```

After successful 20% production analysis and before the 50% step, the controller
creates a five-minute Experiment with one stable baseline replica and one canary
candidate replica. It also creates their temporary Services and runs the
required central `standard-comparison` analysis with controller-resolved
baseline and candidate pod-template hashes. These resources are dynamic; the
chart does not render a standalone Experiment or extra Services.

Stage 10 installs no router or load generator. Both temporary Services require
deliberate, approximately equal synthetic requests for useful comparative
evidence; no `setWeight` value directs traffic to them. The schema rejects the
experiment for Blue-Green and rejects application-defined profiles, duration,
replicas, thresholds, or templates. See the
[Rollout Experiment contract](../../../docs/progressive-delivery/rollout-experiments.md).

### Blue-Green strategy

Render the alternative strategy without contacting Kubernetes:

```bash
helm template demo-api deploy/helm/demo-api \
  --set delivery.strategy=blueGreen
```

The primary Service keeps its normal name and becomes `activeService`. A second
`-preview` Service exposes the candidate before cutover. Both begin with the same
base selectors; Argo Rollouts adds and changes the ReplicaSet hash selector at
runtime. The chart never hardcodes that hash.

The preview runs at the full `replicaCount`; `previewReplicaCount` is omitted.
Pre-promotion `standard-production` analysis must receive at least 20 deliberate
requests through the preview Service. Production traffic cannot satisfy this
gate while it remains on the active Service, and Stage 9 does not install a load
generator.

After successful pre-promotion analysis, `autoPromotionEnabled: false` pauses
for a human. Promotion switches the primary Service, then runs the same policy
as post-promotion analysis. A failed or errored post-promotion run causes native
Argo Rollouts abort/restoration behavior. The old ReplicaSet remains for at least
the configured 30-second scale-down delay. During an update both full-sized
ReplicaSets may run, temporarily doubling application capacity.

On the first installation there is no previous stable version to switch away
from. The controller establishes the initial ReplicaSet and both Services
ultimately target it. Preview-versus-active promotion begins with a subsequent
Pod-template revision.

## Validation and current limitations

From the repository root, run:

```bash
make demo-api-chart-check
```

The values schema protects important public inputs. The validation suite checks
default, healthy, broken, slow, tag, and digest rendering; representative schema
failures; exact default and experiment-enabled Canary plus Blue-Green
strategies; Service names/selectors;
pre/post-promotion analysis and arguments; manual-promotion semantics; and
future-stage boundaries. Semantic inspection
requires Python 3 with PyYAML in addition to Helm.

This initial workload intentionally has no probes, resources, security contexts,
autoscaling, disruption policy, network policy, ingress, hooks, or CRDs. Runtime
hardening belongs to Stage 19. The central Prometheus endpoint and target labels
are unfulfilled runtime dependencies; the chart contains no analysis policy,
traffic router, static Experiment resource, or rollback window. See the
[automated-analysis contract](../../../docs/progressive-delivery/automated-analysis.md),
the [Blue-Green contract](../../../docs/progressive-delivery/blue-green-delivery.md),
and the [Rollout Experiment contract](../../../docs/progressive-delivery/rollout-experiments.md).
