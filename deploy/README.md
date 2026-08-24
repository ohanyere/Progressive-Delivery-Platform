# Deployment assets

`helm/demo-api` contains the Stage 5 Kubernetes application package. It renders
one ordinary Deployment and one Service; see the chart README and the
[application-packaging contract](../docs/architecture/application-packaging.md).

Canary, blue-green, experiment, and analysis definitions remain deferred. No
progressive-delivery resources exist in this directory yet.
