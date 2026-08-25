# Feature flag platform

Stage 15 pins flagd `v0.16.1`, OpenFeature Go `v1.18.0`, and the official Go flagd provider `v0.6.0`. Three central instances—`flagd-dev`, `flagd-staging`, and `flagd-production`—run in namespace `feature-flags`. Each exposes plaintext cluster-internal gRPC evaluation on port `8013` and management health on `8014`; no ingress, NodePort, LoadBalancer, credentials, or TLS certificates are fabricated.

Argo CD renders the central chart with one distinct Git-owned definition per environment. Each ConfigMap is mounted at `/etc/flagd/flags.flagd.json`, and flagd watches `file:/etc/flagd/flags.flagd.json`. Kubernetes projected ConfigMap updates and flagd file watching allow subsequent evaluations to change without restarting the Demo API. Projection and reload timing require live-cluster verification.

The OpenFeature Operator is deliberately absent. Central instances reduce process count and keep platform ownership explicit; no `FeatureFlag` or `FeatureFlagSource` CRDs are required. The Operator is cluster-wide and can resolve sources across namespaces, which requires additional multi-tenant trust-boundary analysis before adoption.

The chart provides non-root security settings, read-only root filesystem, bounded resources, `/healthz` liveness, and `/readyz` readiness. These probes assess flagd only and never gate Demo API readiness. Run `make feature-flags-check`, `make flagd-platform-check`, and the separate networked `make feature-flags-local-test`.
