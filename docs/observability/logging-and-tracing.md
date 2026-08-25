# Logging and OpenTelemetry

Stage 14 extends the existing Prometheus metrics platform with logs and traces while preserving the boundary: applications emit standard telemetry; the platform chooses the backends.

## Signal responsibilities

- Metrics answer “what is happening overall?” through request rate, error rate, and latency distributions in Prometheus.
- Logs answer “what did the application say happened?” through bounded JSON events in Loki.
- Traces answer “what happened to this request?” through OpenTelemetry spans in Tempo.

The Demo API retains Prometheus-native metrics and JSON stdout logs. It uses the OpenTelemetry Go SDK and OTLP/gRPC, never Loki or Tempo client libraries. The primary internal endpoint is `otel-gateway.monitoring.svc.cluster.local:4317`; it is not externally exposed. Export failures do not affect readiness, and tracer shutdown is bounded.

## Data paths

Kubernetes container logs are read from `/var/log/pods` by a contrib Collector DaemonSet using the chart's supported log-collection preset. The preset handles CRI/container formats, excludes Collector logs to prevent recursion, and checkpoints offsets on the node. `k8sattributes` adds selected workload metadata without copying all labels or annotations. The agent forwards OTLP to a central Collector Deployment.

Applications send traces to the same gateway. Its distinct logs and traces pipelines batch and export logs through Loki's supported OTLP endpoint and traces through OTLP to Tempo. Loki `18.11.2` maps directly to Loki `3.7.6`. Collector chart `0.170.0` is overridden to contrib `0.159.0` because the chart's bundled app version is `0.158.0`. Tempo single-binary chart `2.2.4` is explicitly overridden to Tempo `3.0.2`; the supplied config uses Tempo 3 monolithic `target: all`, which requires no Kafka. These overrides require cluster verification before production use.

Loki uses a single-binary, filesystem-backed, ephemeral contract. Tempo uses monolithic local storage. These are reproducible portfolio defaults, not durable or highly available production designs. Object storage, HA, retention sizing, and capacity for 1,000–2,000 engineers remain pending.

## Correlation workflow

A canary error-rate increase appears in the existing Grafana Prometheus dashboard. An operator narrows Loki logs by bounded labels such as namespace, service, environment, and container. A failed request log contains `trace_id` and `span_id` fields; Grafana's derived field opens the matching Tempo trace. Tempo can query related Loki logs using `service.name`, `k8s.namespace.name`, and the trace ID. Trace IDs remain log fields/structured metadata, never indexed stream labels.

The inverse workflow is also provisioned: a Tempo span can open a narrow Loki query around its start/end time. Trace-to-Prometheus linking uses the existing Prometheus datasource without introducing trace-generated metrics.

Feature evaluation can explain why two requests to the same deployed version behave differently. Stage 15 records bounded flag/variant/reason metrics, but never puts personally identifying targeting keys into metrics, logs, or traces.

## Sampling and cardinality

The chart selects the standard parent-based trace-ID-ratio sampler. Development and staging sample `1.0`; production starts at `0.10`. Head sampling cannot recover an unsampled request after it fails, so this does not guarantee retaining every production error. Tail sampling is deliberately deferred.

Prometheus labels remain very strictly bounded. Loki stream labels are bounded and exclude trace IDs, span IDs, request IDs, pod UIDs, and user IDs. Trace attributes are more flexible but still controlled; arbitrary headers and Kubernetes labels are not copied.

## Security and ownership

Never log or attach passwords, tokens, authorization headers, session cookies, secrets, full request bodies, or sensitive user data. Correlation is not permission to expand captured data.

The application chart owns only OTel environment configuration and Downward API identity. The platform owns Collectors, Loki, Tempo, Prometheus, and the existing Grafana. No OpenTelemetry Operator or application-facing CRDs are introduced; future Operator adoption could add `OpenTelemetryCollector` and `Instrumentation` resources. All services remain internal ClusterIP services with no public ingress.

## Validation status

Locally testable contracts cover Go spans and contextual log IDs, Helm rendering, pipeline separation, version pins, internal services, and Grafana datasource correlation. Without a Kubernetes cluster, filelog collection, real in-cluster OTLP traffic, Loki/Tempo ingestion, live queries/correlation, backend persistence, HA, and production sizing remain runtime pending.
