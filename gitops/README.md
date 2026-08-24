# GitOps desired state

This directory declares the Demo API's Argo CD project, focused ApplicationSet,
and dev/staging/production Helm values:

```text
projects/progressive-delivery.yaml
applications/demo-api.yaml
environments/{dev,staging,production}/demo-api-values.yaml
```

Every source uses `https://example.invalid/progressive-delivery.git`. This is an
intentionally non-operational placeholder because the repository has no remote.
**Replace it before live use.** The environment namespaces must also be created
and mesh-enrolled by the runtime platform before reconciliation.

Run `make gitops-check` for local structure and environment rendering. The
networked `make argocd-platform-check` additionally validates these resources
against the pinned Argo CD CRDs. See the
[GitOps delivery contract](../docs/gitops/gitops-delivery.md).
