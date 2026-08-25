# Kyverno supply-chain boundary

Stage 16 pins Kyverno `v1.18.2` through official Helm chart `3.8.2`. Only the
admission controller and report visibility needed to introduce image trust are
enabled; background mutation and cleanup are disabled. This is not a general
governance platform.

`policies/verify-demo-api.yaml` is deliberately non-live. Its repository and
workflow subject is a visible placeholder because this repository has no Git
remote. Replace the image repository and exact GitHub Actions certificate
subject, validate in Audit mode, inspect PolicyReports, exercise signed and
unsigned images, and only then retain the declared Enforce mode.

The policy matches only digest-qualified Demo API images in
`demo-api-production`. It does not match Istio, Argo CD, Prometheus, Kyverno, or
other system images. `mutateDigest` is false: GitOps owns the immutable digest;
admission verifies it and never rewrites desired state.

