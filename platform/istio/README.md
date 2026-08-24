# Istio platform dependency

Istio provides the mesh traffic control required for exact Canary percentages.
The platform pins Istio `1.30.3` in [`version.env`](version.env) and consumes the
official charts directly from `https://istio-release.storage.googleapis.com/charts`.
No chart archive or generated upstream manifest is committed.

## Installation contract

The intended central installation order is:

```text
istio/base in istio-system
  -> networking CRDs and cluster-scoped foundation
istio/istiod in istio-system
  -> control plane and sidecar injection webhook
platform-managed namespace enrollment
  -> Envoy sidecars on participating callers and workloads
application Rollout, Services, and VirtualService
```

The base chart owns Istio CRDs, including
`virtualservices.networking.istio.io`. The `istiod` chart owns the control
plane. Application charts must not install either dependency. Stage 11 does not
install an ingress gateway, telemetry add-ons, CNI, ztunnel/ambient mode, an
external control plane, or multi-cluster components.

`istiod` is the control plane: it watches mesh and service configuration and
distributes proxy configuration. Envoy sidecars are the data plane and process
the actual requests. The committed values retain autoscaling with a conservative
two-replica minimum, disable automatic enrollment of every namespace, and avoid
premature resource or topology tuning. Detailed HA and resource design belongs
to platform-runtime hardening.

## Compatibility and enrollment

Istio 1.30 is tested upstream with Kubernetes 1.32, 1.33, 1.34, 1.35, and 1.36.
The repository has no selected live cluster, so the version pin is
`IMPLEMENTED` while target-cluster compatibility is `PENDING`. Before any
installation, operators must compare the target Kubernetes version with that
supported range.

Exact mesh routing requires both the workload and its callers to be enrolled.
Stage 11 uses conventional Envoy sidecars. The Demo API chart deliberately does
not create or label a Namespace. A future environment/runtime layer must own the
namespace and its Istio injection or revision label so enrollment is consistent
and auditable. Production upgrades should eventually use revision-aware control
plane rollout and namespace enrollment; Stage 11 establishes only one default
revision.

## Offline rendering

Run the networked dependency check without contacting Kubernetes:

```bash
make istio-platform-check
```

It downloads the exact `base` and `istiod` chart versions into a temporary
directory, verifies chart metadata, renders the committed values, validates the
VirtualService CRD/API family, and checks the intended control-plane boundary.
It does not install anything. Live control-plane startup, webhook operation,
sidecar injection, proxy convergence, and traffic behavior remain pending.
