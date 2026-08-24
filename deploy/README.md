# Deployment assets

`helm/demo-api` contains the Kubernetes application package. Canary renders one
Argo Rollouts Rollout, two Services, and one Istio VirtualService; Blue-Green
renders one Rollout and two Services. See the chart README and the
[application-packaging contract](../docs/architecture/application-packaging.md).

The chart supports the Stage 8 analyzed Canary, Stage 9 Blue-Green, and optional
Stage 10 controlled baseline/candidate Canary experiment. Both analysis
policies are centrally owned under `platform/argo-rollouts/analysis`; the
controller creates experiment workloads and Services dynamically. The Istio
control plane and CRDs remain central dependencies under `platform/istio`; the
application chart never installs them.
