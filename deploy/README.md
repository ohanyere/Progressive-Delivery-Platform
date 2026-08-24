# Deployment assets

`helm/demo-api` contains the Kubernetes application package. At Stage 6 it
renders one Argo Rollouts Rollout and one ordinary Service; see the chart README and the
[application-packaging contract](../docs/architecture/application-packaging.md).

Explicit canary progression, blue-green, experiment, and analysis definitions
remain deferred. The current Rollout has a step-free basic canary strategy.
