# Rollout experiments

Stage 10 adds an optional controlled baseline-versus-candidate gate to Canary.
It is implemented and validated statically, but no Experiment, temporary
ReplicaSet, Service, AnalysisRun, or traffic flow has been exercised in a live
cluster.

## Why experiments are optional

Ordinary Canary answers whether a candidate is objectively healthy while its
exposure grows. An Experiment asks a different question: under comparable
conditions, is the candidate materially worse than the current stable version?
That comparison adds two temporary ReplicaSets, Services, traffic requirements,
and compute cost, so it is disabled by default.

```yaml
delivery:
  strategy: canary
  profile: standard-production
  experiment:
    enabled: true
    profile: standard-comparison
```

Experiments are supported only for Canary. Enabling one with Blue-Green is a
schema error; Blue-Green continues using pre- and post-promotion analysis.

## Placement and lifecycle

The optional gate runs after the candidate passes 20% absolute-health analysis
and before exposure increases to 50%:

```text
5 -> soak -> standard-production
20 -> soak -> standard-production
OPTIONAL EXPERIMENT: baseline vs candidate -> standard-comparison
50 -> soak -> standard-production -> manual gate
75 -> soak -> standard-production
100
```

At runtime the intended lifecycle is:

```text
Rollout reaches experiment step
        |
Argo creates Experiment
        |
Experiment creates baseline and candidate ReplicaSets
        |
Experiment creates one generated Service for each
        |
both ReplicaSets become available
        |
approximately equal synthetic traffic reaches both Services
        |
comparative AnalysisRun executes
        +-- fail/error -> Experiment fails -> Rollout aborts
        `-- success + 5m duration -> Experiment succeeds -> Rollout continues
        |
temporary ReplicaSets scale to zero
```

The Helm chart renders only its normal Rollout and Service. The `experiment:`
step is embedded in the Rollout; the controller dynamically creates the
Experiment, two ReplicaSets, generated Services, and AnalysisRun. `service: {}`
lets Argo choose collision-safe names per Experiment rather than using one
global application-specific Service name. Runtime tooling will discover these
Services through the Experiment and Argo Rollouts resources.

## Experiment topology and traffic

The baseline uses `specRef: stable`; the candidate uses `specRef: canary`. Each
runs one replica and requests a generated Service. No `weight` is configured.
Without Istio or another traffic router, production requests are not
automatically divided between these Services.

A future validation system must deliberately send approximately equal traffic:

```text
synthetic generator
  +---> generated baseline Service
  `---> generated candidate Service
```

Both sides must receive at least 20 `/api/demo` requests over the two-minute
lookback. Zero traffic cannot pass, and low/ambiguous traffic remains
failed/inconclusive under the central evidence policy. Stage 10 does not add a
load generator or curl loop; systematic load and failure injection belong to
Stage 22. Stage 11 will add exact router-controlled traffic capabilities.

## Hash identity

Experiment ReplicaSets receive their own Pod-template hashes. Those hashes can
differ from the main Rollout's stable/latest hashes even when the PodSpecs are
equivalent. The experiment analysis therefore passes the controller-generated
placeholders literally:

```text
{{templates.baseline.podTemplateHash}}
{{templates.candidate.podTemplateHash}}
```

It does not use `podTemplateHashValue: Stable` or `Latest`. Helm escaping and
structural tests prove both placeholders survive rendering unchanged.

## Central comparison policy

The platform-owned `ClusterAnalysisTemplate/standard-comparison` accepts
`namespace`, `application-name`, `baseline-hash`, and `candidate-hash`. It uses
the same stable Prometheus endpoint and bounded
`rollouts_pod_template_hash` scrape label as `standard-production`.

| Gate | Required result |
| --- | --- |
| Baseline sample | at least 20 requests over 2m |
| Candidate sample | at least 20 requests over 2m |
| Error-rate degradation | candidate error rate ≤ baseline + 0.005 |
| Success-rate degradation | candidate success rate ≥ baseline − 0.005 |
| P95 latency ratio | candidate p95 ≤ baseline p95 × 1.20 |

All metrics run up to five times at 30-second intervals, require three
consecutive successes, and fail after more than two failed measurements. Empty,
NaN, zero-denominator, or otherwise unusable evidence does not become success.
The earlier `standard-production` gates remain in place, so comparative evidence
supplements rather than replaces absolute candidate health.

The experiment analysis is `requiredForCompletion: true`. The five-minute
experiment duration cannot let the Rollout continue while analysis is
unfinished. ReplicaSet readiness failure or a failed/errored comparative
AnalysisRun fails the Experiment and aborts the Rollout; successful analysis and
duration completion allow Canary progression. These are configured semantics,
not observed runtime results.

## Cost and current boundaries

The one-replica baseline and one-replica candidate are additional to the normal
Rollout ReplicaSets for the experiment lifetime. This temporary compute cost is
why the capability remains opt-in. Stage 22 may introduce richer load and
performance experiments, but ordinary applications cannot change the duration,
replica counts, thresholds, sample requirements, or traffic weights in Stage 10.

There is no statically rendered `kind: Experiment`, Istio, `trafficRouting`,
VirtualService, DestinationRule, A/B targeting, Prometheus installation,
ServiceMonitor, rollback window, or weighted experiment traffic. Offline checks
validate the experiment-enabled Rollout against the pinned v1.9.1 Rollout CRD,
confirm the Experiment CRD is present, and validate both central analysis
policies. PromQL parsing/execution, controller materialization, generated Service
discovery, synthetic traffic, comparison results, cleanup, and abort behavior
remain pending their runtime dependencies.
