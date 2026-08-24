# Blue-Green delivery

Stage 9 adds Blue-Green as a second delivery strategy without replacing Canary.
The application declares intent through `delivery.strategy`, while both
strategies reuse the central `ClusterAnalysisTemplate/standard-production`.
Only static rendering and pinned-CRD contracts are validated; no Service cutover
or AnalysisRun has been exercised in Kubernetes.

## Application intent

```yaml
delivery:
  strategy: blueGreen
  profile: standard-production
  blueGreen:
    scaleDownDelaySeconds: 30
```

`strategy` accepts only `canary` or `blueGreen`, and Canary remains the default.
`standard-production` is the only approved profile. Applications cannot supply
their own PromQL, thresholds, or arbitrary profile names.

## Services and controller ownership

Blue-Green renders two Services:

```text
primary/active Service  ---> stable ReplicaSet
preview Service         ---> candidate ReplicaSet
```

The primary Service retains the existing application name and therefore its
production DNS identity. The preview Service appends `-preview`. Both manifests
start with the same stable base selector; neither hardcodes
`rollouts-pod-template-hash`. At runtime the Argo Rollouts controller injects
and updates that dynamic selector to target the appropriate ReplicaSet.

Canary remains one Rollout and one Service. Blue-Green renders one Rollout and
exactly two Services; no stable/canary traffic-routing pair is introduced.

## Promotion lifecycle

```text
CURRENT
Active Service -> v1

UPDATE
v2 ReplicaSet created at full desired replica count
        |
Preview Service -> v2
        |
deliberate preview verification traffic
        |
pre-promotion standard-production analysis
        +-- Failed/Inconclusive -> abort or investigate; no cutover
        `-- Successful -> PAUSE
                            |
                     human promotion
                            |
                    Active Service -> v2
                            |
                   post-promotion analysis
                      +-- Failed/Error -> abort; active returns to v1
                      `-- Successful   -> v2 becomes stable
```

### Initial deployment

The first installation is not a version switch because no previous stable
ReplicaSet exists. Argo Rollouts establishes the initial ReplicaSet, and the
active and preview Services ultimately select that same initial revision. The
meaningful Blue-Green lifecycle begins only after a subsequent Pod-template
change creates a candidate alongside an already established stable revision.

`autoPromotionEnabled: false` creates the human gate after successful
pre-promotion analysis. No `autoPromotionSeconds` is configured. A future
operator will resume with `kubectl argo rollouts promote <name>` after reviewing
the preview evidence; that command was documented, not executed.

Future operators will use the kubectl Argo Rollouts plugin conceptually as:

```bash
kubectl argo rollouts get rollout <rollout-name> -w
kubectl argo rollouts promote <rollout-name>
kubectl argo rollouts abort <rollout-name>
```

The plugin was not installed and these commands were not executed. Normal
production promotion must not use `promote --full`: full promotion bypasses
remaining pauses and analysis steps and is an exceptional recovery override,
not the reviewed Blue-Green workflow.

Pre- and post-promotion analysis both pass `namespace`, `application-name`, and
the strategy-neutral `candidate-hash` sourced from
`podTemplateHashValue: Latest`. The shared policy selects the unchanged
`rollouts_pod_template_hash` Prometheus target label.

## Preview traffic is required

Production traffic remains on the active Service before promotion. A validation
system must therefore send deliberate smoke or load traffic to the preview
Service so the candidate produces request, status, and latency metrics. The
central minimum-sample gate still requires at least 20 candidate requests over
its two-minute lookback.

Zero or insufficient preview traffic must not be interpreted as health. The
existing failed/inconclusive evidence policy remains intact. Stage 9 does not
add a load generator; systematic traffic generation belongs to Stage 22, while
a future cluster exercise may generate preview requests manually.

## Post-promotion protection

After promotion, production traffic reaches the new ReplicaSet through the
active Service. Successful post-promotion analysis marks it stable. Under Argo
Rollouts Blue-Green semantics, a failed or errored post-promotion AnalysisRun
aborts the update and switches the active Service back to the previous stable
ReplicaSet. Stage 9 configures this native behavior; it does not add a separate
rollback controller or `rollbackWindow`.

## Capacity and scale-down tradeoff

No `previewReplicaCount` is configured. The preview reaches the full desired
replica count so analysis observes a topology comparable to production:

```text
steady state:       stable 2 + candidate 0 = 2 Pods
Blue-Green update:  stable 2 + candidate 2 = 4 Pods
```

This temporary capacity doubling is an expected Blue-Green cost. After cutover,
the old stable ReplicaSet remains available for at least the configured
`scaleDownDelaySeconds` (default 30) so Service-selector propagation can settle.
The schema rejects values below 30 seconds.

## Comparison with Canary

| Strategy | Exposure model | Best fit | Principal tradeoff |
| --- | --- | --- | --- |
| Canary | Candidate receives exact router-controlled mesh exposure | Gradual blast-radius control | Requires Istio control/data planes and mesh enrollment |
| Blue-Green | Candidate receives a parallel preview environment; production remains on stable until cutover | Strong pre-production verification and rapid switch/restoration | Stable and candidate environments temporarily consume capacity together |

Canary aborts during gradual candidate exposure and restores the stable serving
role. Blue-Green post-promotion failure is a distinct cutover path: pre-analysis
succeeds, an operator promotes, the active Service switches to the candidate,
post-analysis fails or errors, the Rollout aborts, and the active Service returns
to the previous stable ReplicaSet.

Stage 10 Rollout Experiment steps are intentionally Canary-only. Blue-Green
continues to use its existing pre- and post-promotion analysis lifecycle, and
the values schema rejects enabling an experiment with `strategy: blueGreen`.

## Boundaries and pending evidence

There is no Blue-Green Experiment, Canary VirtualService, notification, HPA,
PDB, NetworkPolicy, or rollback window. Structural tests prove both strategies, exact resource counts,
selectors, central analysis references, manual promotion, and stage boundaries.
Both Rollout variants pass the pinned Argo Rollouts v1.9.1 CRD schema offline.

Controller reconciliation, preview selector mutation, preview traffic,
AnalysisRun outcomes, manual promotion, active cutover, automatic restoration,
and delayed scale-down remain pending a live cluster and installed Prometheus
runtime. Stage 13's PodMonitor statically discovers active and preview Pods.
