# Deployment assets

`helm/demo-api` contains the Kubernetes application package. It renders one
Argo Rollouts Rollout and one ordinary Service; see the chart README and the
[application-packaging contract](../docs/architecture/application-packaging.md).

The current Rollout contains the Stage 8 analyzed progressive canary sequence.
The analysis policy is centrally owned under `platform/argo-rollouts/analysis`;
blue-green and experiments remain deferred.
