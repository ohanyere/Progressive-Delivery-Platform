# Canary delivery

Stage 7 turned the Demo API Rollout into a time- and operator-driven progressive
canary. Stage 8 preserves that foundation and inserts inline automated analysis.
A stable revision continues serving while a candidate is introduced in
controlled increments.

## Standard progression

The chart's default production sequence is:

```text
requested candidate weight 5
            |
            v
        observe 2m
            |
            v
requested candidate weight 20
            |
            v
        observe 5m
            |
            v
requested candidate weight 50
            |
            v
   MANUAL PROMOTION GATE
            |
            v
requested candidate weight 75
            |
            v
        observe 5m
            |
            v
requested candidate weight 100
```

The pause after 50 is an actual empty `pause: {}` step. It has no timer and
blocks automatic progression until an operator explicitly resumes the Rollout.
The 2- and 5-minute pauses resume automatically when their timers expire.

## Traffic-weight evolution

Stages 7–10 had no traffic router. Argo Rollouts implemented `setWeight` by
adjusting stable and candidate ReplicaSet counts, and the single Service selected
eligible Pods through their shared base labels:

```text
stable Pods    approximately 95%
      \             /
       \  Service  /
        \         /
candidate Pods approximately 5%
```

These are requested canary weights, not exact HTTP-request percentages. With the
default two replicas, many requested weights cannot be represented precisely,
so Argo Rollouts chooses the closest feasible ReplicaSet allocation. The chart
does not inflate replica count merely to make percentages appear exact.

Stage 11 now configures host-level Istio routing. The original Service is the
stable destination, a deterministic `-canary` Service is the candidate
destination, and Argo mutates the `primary` VirtualService route. Therefore
`setWeight: 20` means stable route weight 80 and candidate route weight 20,
independent of their replica ratio. See the complete
[Istio traffic-management contract](istio-traffic-management.md).

## Stage 7 observation boundary

Timed pauses only wait. They do not query Prometheus, evaluate health, or abort a
bad release. The application already exposes request, latency, simulated-failure,
and build-information metrics, but Stage 7 deliberately does not consume them:

```text
Stage 7: setWeight -> wait -> continue or human decision
Stage 8: setWeight -> collect telemetry -> pass/continue or fail/abort
```

That text describes the historical Stage 7 boundary. Stage 8 now implements the
static automated-analysis contract described below; runtime execution remains
unvalidated.

## Stage 8 progression

```text
5 -> pause 2m -> analysis
20 -> pause 5m -> analysis
OPTIONAL Experiment -> baseline/candidate comparative analysis
50 -> pause 5m -> analysis -> MANUAL PROMOTION GATE
75 -> pause 5m -> analysis
100
```

Each analysis references the central `standard-production` profile. Successful
analysis continues, failed analysis causes the controller to abort, and an
inconclusive result stops progression for investigation. The manual gate now
occurs after automated checks succeed at 50%. See the complete
[automated-analysis contract](automated-analysis.md).

The Experiment line appears only when `delivery.experiment.enabled: true`. It is
an additional gate after successful 20% analysis, not part of every Canary and
not a replacement for `standard-production`. See
[Rollout experiments](rollout-experiments.md).

## Initial deployment behavior

Argo Rollouts skips canary steps for the initial creation because there is no
stable revision to compare. In a future cluster test, the first install makes
`v1` the initial stable revision. Updating the image to `v2` then creates the
candidate and executes the configured steps.

## Operator controls

Once the Argo Rollouts kubectl plugin and a live cluster are deliberately in
scope, operators will use commands conceptually like:

```bash
kubectl argo rollouts get rollout <name> -w
kubectl argo rollouts promote <name>
kubectl argo rollouts abort <name>
kubectl argo rollouts retry rollout <name>
```

They were documented, not executed, in Stage 7; the plugin was not installed.
Promotion resumes an indefinite pause. If a candidate appears unhealthy, abort
stops progression and directs the controller to retain or restore the stable
revision's serving role. Retry is an explicit follow-up after the underlying
problem is understood. Runtime behavior remains unvalidated without a cluster.

## Profile configuration

Stage 7 exposed a raw step array for reusable rendering. Stage 8 retires that
escape hatch because arbitrary steps could bypass mandatory production
analysis. Values now select `delivery.strategy: canary` and
`delivery.profile: standard-production`, the only approved profile. Adding another profile later requires an explicit
platform policy and schema change rather than an application-local override.

## Progress deadline review

The existing `progressDeadlineSeconds: 600` remains unchanged. Argo Rollouts
accounts for explicit paused state separately from active rollout progress, so
the configured observation and manual pauses are not a reason by themselves to
inflate the deadline. Cluster behavior will still require runtime validation.

## Remaining boundaries

In Canary mode the application renders one Rollout, stable and canary Services,
and one `networking.istio.io/v1` VirtualService. It contains no DestinationRule,
Gateway, application-owned analysis policy, static Experiment, automatic
rollback window, or notifications. Analysis remains inline and references the
central cluster-scoped policy. Stage 9 Blue-Green remains a separate selectable
strategy; see its [delivery contract](blue-green-delivery.md).

The networked controller dependency check validates the rendered Rollout and
central ClusterAnalysisTemplate against OpenAPI schemas embedded in the pinned
`v1.9.1` CRDs. This is stronger than template inspection but still does not
reproduce Kubernetes admission, defaulting, reconciliation, Prometheus queries,
or runtime behavior. The separate Istio dependency check validates the
VirtualService against the pinned Istio 1.30.3 CRD.
