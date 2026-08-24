# Deployment assets

`helm/demo-api` contains the Kubernetes application package. It renders one
Argo Rollouts Rollout and one ordinary Service; see the chart README and the
[application-packaging contract](../docs/architecture/application-packaging.md).

The current Rollout contains the Stage 7 progressive canary sequence.
Blue-green, experiments, and analysis remain deferred.
