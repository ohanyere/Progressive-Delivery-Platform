# Shared analysis policies

This directory contains cluster-scoped progressive-delivery policies owned by
the platform team. Applications reference an approved policy by name; they do
not copy its PromQL or override its production thresholds.

`standard-production.yaml` defines the initial `standard-production` profile.
It uses the Demo API's bounded request and latency metrics to require sufficient
candidate traffic, at most 1% HTTP errors, at least 99% HTTP success, and p95
latency no greater than 0.500 seconds.

`standard-comparison.yaml` defines the opt-in experiment policy. It requires
sufficient baseline and candidate samples, then rejects candidate degradation
greater than 0.5 percentage points for error/success rates or a candidate p95
latency more than 1.20 times the baseline.

The resource is raw Kubernetes YAML rather than part of an application Helm
chart. A future platform deployment mechanism will install it after the Argo
Rollouts CRDs and will make the stable Prometheus endpoint
`http://prometheus.monitoring.svc.cluster.local:9090` available. Stage 8 only
validates the policy offline; it does not install the resource or Prometheus.

Prometheus discovery must attach `namespace`, `app`, and
`rollouts_pod_template_hash` target labels to scraped application series. The
application itself remains responsible only for bounded application labels such
as route, method, and status code.

The strategy-neutral `candidate-hash` argument selects either a Canary candidate
or a Blue-Green preview. Canary inline analysis and Blue-Green pre/post-promotion
analysis intentionally reuse the same policy.
