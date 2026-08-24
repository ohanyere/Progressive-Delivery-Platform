# Argo CD platform dependency

Argo CD is the continuous reconciliation layer between reviewed Git desired
state and the Kubernetes API. The platform pins application version `v3.5.1`
and official Helm chart `10.4.0` in [`version.env`](version.env). The chart is
consumed from `https://argoproj.github.io/argo-helm`; it is not vendored.

## Installation contract

The intended bootstrap installs the chart once in `argocd` before downstream
GitOps resources are reconciled. CRDs are installed and retained centrally.
The rendered foundation contains the application controller, API/UI server,
repo-server, ApplicationSet controller, and a single Redis instance. Dex and
notifications are disabled. The server remains an internal ClusterIP with no
Ingress, Gateway API route, or TLS/public exposure configured.

Stage 12 deliberately chooses a minimal reproducible topology rather than
claiming production HA without a target cluster, availability objective, or
sizing evidence. Each enabled component has one replica and Redis is not HA.
Replica counts, Redis HA, pod disruption budgets, topology, resources, and
capacity for enterprise scale remain runtime-hardening decisions.

The ApplicationSet controller supports the focused Demo API × three-environment
model and provides a path toward future catalog-driven generation. No cluster
or SCM generator is configured.

## Security and bootstrap boundary

Argo CD is privileged: it reads Git and reconciles resources into authorized
destinations. AppProjects constrain sources, namespaces, and resource kinds;
they must not become a route to unrestricted cluster administration. Repository
or cluster credentials, admin passwords, tokens, and private keys must never be
committed. Their future secret-management integration is unresolved.

Argo CD cannot install itself from nothing. A future platform bootstrap must
install this pinned chart and establish repository/cluster credentials first;
only then can Argo CD own downstream workload reconciliation. Self-management
and App-of-Apps are deliberately deferred.

Argo CD `v3.5.1` already bundles an `argoproj.io/Rollout` health customization
that maps rollout status into Healthy, Progressing, Degraded, and Suspended.
No duplicate Lua customization is committed.

## Offline validation

```bash
make argocd-platform-check
make argocd-platform-render
```

The networked check fetches chart `10.4.0`, verifies its `v3.5.1` appVersion,
renders the committed values with CRDs, and inspects component, exposure, and
CRD boundaries without contacting Kubernetes. Installation, authentication,
repository access, initial sync, health, prune, and drift behavior remain
pending live infrastructure.
