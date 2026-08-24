# Deployment assets

`helm/demo-api` contains the Kubernetes application package. It renders one
Argo Rollouts Rollout and one ordinary Service; see the chart README and the
[application-packaging contract](../docs/architecture/application-packaging.md).

The chart supports the Stage 8 analyzed Canary and Stage 9 Blue-Green strategies.
The analysis policy is centrally owned under `platform/argo-rollouts/analysis`;
experiments remain deferred.
