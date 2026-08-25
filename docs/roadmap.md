# Development roadmap

The platform is delivered in dependency order. A stage is complete only when
its deliverables exist and its stated evidence is recorded. Cluster-dependent
behavior remains `IMPLEMENTED`, not `VALIDATED`, until an integration environment
is available.

Current progress: Stages 0, 1, 2, and 4–16 are `IMPLEMENTED`, and Stage 3 is
`VALIDATED` in the local Docker runtime. Stage 4 has local-equivalent evidence,
but hosted GitHub Actions and its race-detector gate remain pending until a
remote is available. Stage 5 has local Helm lint, schema, and render evidence,
and Stage 6 has pinned controller/application rendering evidence, but the Demo
API has not been reconciled on Kubernetes or integrated with a Prometheus
server. Stage 7 has offline sequence/schema evidence, and Stage 8 has static
policy, PromQL-contract, and pinned-CRD evidence. Stage 9 has offline Canary and
Blue-Green strategy, Service, promotion-analysis, and CRD evidence. Stage 10 has
offline experiment lifecycle, comparative policy, values-schema, and pinned-CRD
evidence. Stage 11 has offline Istio chart/CRD, provider-RBAC, exact routing,
weighted Experiment, and Blue-Green regression evidence. Stage 12 has offline
Argo CD chart/CRD, Project/ApplicationSet, environment render, sync-policy, and
controller-field ownership evidence. Stage 13 has an exact
kube-prometheus-stack/Operator pin, static topology and CRD checks, governed
PodMonitor and target-label contracts, dashboard JSON, and a pinned promtool
check. Local Prometheus 3.13.2 `promtool` execution parsed all nine rules successfully on 2026-08-25. Installation,
scraping, queries, storage, HA, and UI behavior remain
runtime-pending. Stage 14 logging and OpenTelemetry and Stage 15 feature flags
are locally/static validated. Stage 16 has a local image and SBOM plus static
vulnerability, workflow, digest, provenance, signature, Kyverno chart, and
policy evidence. The local Trivy database transfer was network-blocked;
registry publication, hosted OIDC signing, OCI referrers, a real production
digest, and admission also remain runtime-pending. Later stages remain `PLANNED`.

A Stage 4 CI pass means that the source commit satisfies the current build and
quality contract. It does not imply artifact publishing, packaging, or
deployment; those capabilities belong to later stages.

| Stage | Objective and major deliverables | Without a cluster | Cluster integration | Completion evidence |
| --- | --- | --- | --- | --- |
| **0 — Repository Foundation (`IMPLEMENTED`)** | Establish structure, project contracts, architecture, roadmap, ADR framework, hygiene, and local validation. | Validate files, layout, tracked-file safety, and tooling. | Nothing required. | Clean commits and passing repository validation. |
| **1 — Demo API (`IMPLEMENTED`)** | Build a small reference API with health, readiness, version, and configurable behavior. | Unit tests, static analysis, and local process tests passed. | Kubernetes probes and workload lifecycle wait. | Tested API contract, local HTTP evidence, and documented commands. |
| **2 — Application Observability Contract (`IMPLEMENTED`)** | Define Prometheus request, latency, concurrency, failure, and build-identity metrics for the Demo API. | Contract tests, static analysis, and local exposition checks passed. | Prometheus scraping, workload scoping, and cluster analysis wait. | Versioned metric/SLI contract with passing deterministic tests and local HTTP evidence. |
| **3 — Container Build and Local Runtime (`VALIDATED`)** | Add a minimal, non-root image, deterministic build, and local runtime workflow. | Multi-stage image build, inspection, and healthy/failure/latency/runtime validation passed locally. | Kubernetes runtime security waits. | Distroless non-root image and passing repeatable local container suite. |
| **4 — CI Quality Gates (`IMPLEMENTED`)** | Automate repository, formatting, module, test, vet, race, image-build, and container-runtime gates without publishing. | Local-equivalent gates pass; hosted race and Actions execution remain pending. | Nothing required. | Workflow contract and local checks pass; hosted validation awaits a remote. |
| **5 — Helm Application Packaging (`IMPLEMENTED`)** | Package the Demo API as a schema-protected ordinary Deployment and Service with tag/digest image support. | Helm lint, template, schema-failure, representative-render, and stage-boundary checks pass. | Kubernetes API acceptance, scheduling, and workload behavior wait. | Reproducible rendering and passing local chart validation. |
| **6 — Argo Rollouts Foundation (`IMPLEMENTED`)** | Pin the central controller/CRD dependency and replace the Demo API Deployment with a step-free basic-canary Rollout. | Pinned upstream controller and application Rollout render checks pass offline. | CRD admission, controller availability, reconciliation, and traffic behavior wait. | Controller chart metadata/CRDs and application Rollout boundaries are reproducibly validated. |
| **7 — Canary Delivery (`IMPLEMENTED`)** | Define reusable 5→20→50→75→100 canary weights, timed observation pauses, and a manual promotion gate. | Exact default/custom sequence, schema-failure, and stage-boundary checks pass offline. | Controller reconciliation, ReplicaSet scaling, pause/promotion/abort behavior, and traffic distribution wait. | Helm-rendered structural contract and operator semantics are documented and tested. |
| **8 — Automated Analysis (`IMPLEMENTED`)** | Add a central production analysis profile and gate canary progression with minimum-sample, error-rate, success-rate, and p95-latency evidence. | Policy/PromQL contracts, inline step placement, no-data semantics, and pinned CRD schemas pass offline. | Prometheus enrichment/query execution, AnalysisRun lifecycle, and automatic abort wait. | Deterministic structural checks and documented runtime acceptance scenarios. |
| **9 — Blue-Green Delivery (`IMPLEMENTED`)** | Add selectable Blue-Green active/preview Services, manual promotion, central pre/post analysis, and delayed old-ReplicaSet scale-down without replacing Canary. | Both strategies, exact resource/selector contracts, analysis references, values failures, and pinned CRD schemas pass offline. | Preview traffic, selector mutation, AnalysisRuns, cutover, restoration, and scale-down wait. | Structural and schema evidence plus documented runtime acceptance flow. |
| **10 — Rollout Experiments (`IMPLEMENTED`)** | Add an opt-in Canary-only stable-baseline/canary-candidate Experiment and central comparative analysis without introducing traffic routing. | Exact lifecycle placement, templates, hash arguments, schema failures, comparative PromQL contracts, and pinned CRD schemas pass offline. | Experiment/Service creation, scheduling, deliberate equal traffic, Prometheus execution, completion, and abort handling wait. | Deterministic structural and policy evidence plus a documented runtime acceptance flow. |
| **11 — Istio Traffic Management (`IMPLEMENTED`)** | Pin Istio base/istiod, add host-level stable/canary routing and route weighted Experiments, and grant the controller Istio-only provider RBAC. | Official chart metadata/rendering, CRD schemas, resource counts, cross-resource wiring, initial weights, provider RBAC, and Blue-Green isolation pass offline. | Installation, target Kubernetes compatibility, namespace enrollment, sidecars, VirtualService reconciliation, exact live 5/20/50/75 traffic, and weighted Experiment traffic wait. | Deterministic Helm/CRD contracts and documented runtime acceptance boundaries. |
| **12 — GitOps and Argo CD (`IMPLEMENTED`)** | Pin Argo CD, constrain the application domain with an AppProject, and generate explicit dev/staging/production Applications from reviewed environment values. | Official chart/CRD mapping, control-plane render, environment Helm renders, sync/prune/self-heal policy, source/destination boundaries, and narrow Rollout-owned field exclusions pass offline. | Bootstrap, repository and cluster credentials, namespaces, initial sync, health, prune, self-heal, drift recovery, and Rollout/Argo CD coexistence wait. | Deterministic platform and desired-state contracts with documented authority and approval boundaries. |
| **13 — Prometheus and Grafana (`IMPLEMENTED`)** | Pin kube-prometheus-stack and define governed Pod discovery, workload target labels, stable analysis endpoint, Grafana datasource/dashboard, and Alertmanager foundation. | Exact chart/operator/CRD render, application/environment structure, dashboard JSON, and all nine PromQL rules pass pinned Prometheus 3.13.2 `promtool`. | Installation, namespace enrollment, scraping/enrichment, TSDB durability/capacity, HA, live queries/panels, AnalysisRuns, and alert delivery wait. | Deterministic platform, PodMonitor, endpoint, dashboard, and PromQL contracts with explicit runtime boundaries. |
| **14 — Logging and OpenTelemetry (`IMPLEMENTED`)** | Add OTel HTTP tracing, correlated JSON logs, Collector agent/gateway, Loki, Tempo, and Grafana navigation. | Go in-memory span/log tests plus pinned Helm render and static pipeline/datasource checks pass. | Kubernetes filelog, in-cluster OTLP, backend ingestion/persistence/HA, live queries/correlation, and production sizing wait. | Standard backend-neutral telemetry and deterministic three-signal platform contracts. |
| **15 — Feature Flag Platform (`IMPLEMENTED`)** | Integrate OpenFeature, flagd, isolated Git definitions, targeting, percentages, safe defaults, and a feature kill switch. | Provider-neutral behavior tests, definition/metadata validation, and central chart/GitOps renders pass locally. | Kubernetes flagd, ConfigMap projection/reload, live RPC, traffic distribution, and emergency operations wait. | Deterministic feature-release contracts independent from deployment progression. |
| **16 — Software Supply Chain Security (`IMPLEMENTED`)** | Pin Syft, Trivy, Cosign, SLSA and Kyverno; define build-once digest identity, evidence, keyless signing, immutable promotion, and narrow Demo API admission. | Actual local image build/SBOM and static scan/workflow/chart/policy/identity/GitOps checks pass; the vulnerability DB transfer was network-blocked. | Registry push, GitHub OIDC, transparency/referrers, real digest, Audit rollout, signed acceptance, and unsigned rejection wait. | Deterministic artifact-integrity contracts with explicit non-live trust placeholders and runtime boundaries. |
| **17 — Kyverno Policy Enforcement** | Expand deliberately into general governance only when selected. | Unit-test policy fixtures and failure messages. | Admission, audit, and exception workflows wait. | Passing policy suites and observed admission decisions. |
| **18 — Notifications** | Send actionable rollout, analysis, abort, and sync events. | Validate templates and mocked payloads. | Controller event delivery waits. | Redacted, deduplicated messages from exercised events. |
| **19 — Kubernetes Workload Hardening** | Apply resource, security-context, disruption, topology, and availability controls. | Static policy and manifest tests. | Scheduling, eviction, scaling, and disruption wait. | Policy compliance plus resilience observations. |
| **20 — Terraform Infrastructure** | Create reusable modules and environment compositions for required infrastructure. | Format, validate, lint, security-scan, and test plans. | Provider apply and lifecycle behavior wait. | Reviewed plan and reproducible environment evidence. |
| **21 — Developer Portal** | Expose service ownership, templates, delivery status, and documentation. | UI/unit tests and mocked integrations. | Live platform integrations and permissions wait. | Usability workflow and authorized live data evidence. |
| **22 — Load Testing and Failure Injection** | Add k6 workloads, SLO assertions, and controlled failure scenarios. | Validate scripts and run local targets where practical. | Meaningful scale, network, pod, and dependency failures wait. | Repeatable reports demonstrating expected response. |
| **23 — End-to-End Cluster Validation** | Exercise build-to-promotion, abort, rollback, drift, policy, and feature reversal. | Prepare deterministic harness and evidence schema. | Entire stage requires representative cluster integration. | Timestamped environment, versions, logs, metrics, and results. |
| **24 — Documentation, Demo and Portfolio Hardening** | Finalize runbooks, diagrams, guided demo, operations, and evidence index. | Link, command, content, and rehearsal checks. | Rehearse cluster-dependent demo and runbooks. | Reproducible demo and reviewed operational documentation. |

## Stage status discipline

Stages may deliver code before their runtime dependency exists. In that case,
the deliverable can be `IMPLEMENTED` after available static and unit checks pass,
but cluster-dependent acceptance items stay open. Evidence should identify tool
versions, inputs, environment, time, and result so later validation is auditable.
