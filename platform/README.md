# Platform components

Shared configuration for delivery, traffic, observability, policy, feature
flags, and notifications belongs here. `argo-rollouts/` now defines the pinned
Stage 6 controller dependency and offline rendering contract;
`observability/` defines the Stage 13 Prometheus/Grafana dependency, governed
monitor discovery, and static validation contract. Other components remain
deferred.
