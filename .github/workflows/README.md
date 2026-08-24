# Workflows

`ci.yml` implements source, Go, race-detector, disposable container, Helm,
Rollouts, Istio, Argo CD, and GitOps contract gates. It never deploys. See the
[CI quality-gate contract](../../docs/testing/ci-quality-gates.md) for triggers,
job dependencies, local equivalents, and the pending hosted-validation status.
