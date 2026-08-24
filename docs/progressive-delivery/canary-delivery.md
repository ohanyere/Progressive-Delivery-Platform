# Canary delivery

Stage 7 turns the Demo API Rollout into a time- and operator-driven progressive
canary. A stable revision continues serving while a candidate is introduced in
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

## Replica-weighted limitation

Stage 7 has no traffic router. Argo Rollouts implements `setWeight` by adjusting
stable and candidate ReplicaSet counts, and the single Service selects eligible
Pods through their shared base labels:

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
does not inflate replica count merely to make percentages appear exact. Stage 11
will add Istio so traffic weight can be controlled independently of Pod counts.

## Observation is not analysis

Timed pauses only wait. They do not query Prometheus, evaluate health, or abort a
bad release. The application already exposes request, latency, simulated-failure,
and build-information metrics, but Stage 7 deliberately does not consume them:

```text
Stage 7: setWeight -> wait -> continue or human decision
Stage 8: setWeight -> collect telemetry -> pass/continue or fail/abort
```

Automated analysis, conditions, and metric-triggered abort belong to Stage 8.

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

## Reusable configuration

The ordered step list lives under `rollout.canary.steps` in chart values rather
than being hardcoded in the template. A release can provide another schema-valid
sequence without changing `rollout.yaml`. Stage 7 proves a smaller custom
10 → 30-second pause → 50 → manual gate → 100 sequence, but does not introduce a
full delivery-profile framework.

The values schema intentionally supports only `setWeight` and `pause` steps.
Weights must be integers from 0 through 100. A pause may contain a Go-style
duration such as `30s`, `2m`, or `1h30m`, or it may be empty for manual control.

## Progress deadline review

The existing `progressDeadlineSeconds: 600` remains unchanged. Argo Rollouts
accounts for explicit paused state separately from active rollout progress, so
the configured observation and manual pauses are not a reason by themselves to
inflate the deadline. Cluster behavior will still require runtime validation.

## Remaining boundaries

The application still renders exactly one Rollout and one Service. It contains
no traffic routing, stable/canary Services, analysis, blue-green strategy,
Experiment, automatic rollback window, or notifications. Those capabilities
remain assigned to their later roadmap stages.

The networked controller dependency check validates the rendered Rollout against
the OpenAPI schema embedded in the pinned `v1.9.1` Rollout CRD. This is stronger
than template inspection but still does not reproduce Kubernetes admission,
defaulting, controller reconciliation, or runtime behavior.
