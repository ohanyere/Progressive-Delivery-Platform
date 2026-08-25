#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
source "$root/platform/feature-flags/version.env"
chart="$root/platform/feature-flags/helm/flagd"
for environment in dev staging production; do
  render=$(mktemp)
  helm lint "$chart" -f "$root/platform/feature-flags/definitions/$environment.yaml" >/dev/null
  helm template "flagd-$environment" "$chart" --namespace "$FEATURE_FLAG_NAMESPACE" -f "$root/platform/feature-flags/definitions/$environment.yaml" >"$render"
  rg -q "name: flagd-$environment" "$render"
  rg -q 'ghcr.io/open-feature/flagd:v0.16.1' "$render"
  rg -q 'file:/etc/flagd/flags.flagd.json' "$render"
  rg -q 'path: /healthz' "$render"
  rg -q 'path: /readyz' "$render"
  rg -q 'type: ClusterIP' "$render"
  ! rg -q 'kind: Ingress|type: (LoadBalancer|NodePort)' "$render"
  app_render=$(mktemp)
  helm template demo-api "$root/deploy/helm/demo-api" -f "$root/gitops/environments/$environment/demo-api-values.yaml" >"$app_render"
  rg -q "flagd-$environment.feature-flags.svc.cluster.local" "$app_render"
  rg -q 'name: FEATURE_FLAGS_ENABLED' "$app_render"
  ! rg -q 'LAUNCHDARKLY|UNLEASH|FLAGD.*(PASSWORD|TOKEN|SECRET)' "$app_render"
  rm "$app_render"
  rm "$render"
done
rg -q 'name: feature-flags' "$root/gitops/projects/feature-flags.yaml"
rg -q 'namespace: feature-flags' "$root/gitops/projects/feature-flags.yaml"
rg -Fq 'name: flagd-{{ .environment }}' "$root/gitops/applications/feature-flags.yaml"
rg -Fq '../../definitions/{{ .environment }}.yaml' "$root/gitops/applications/feature-flags.yaml"
! rg -q 'clusterResourceWhitelist|kind: Ingress' "$root/gitops/projects/feature-flags.yaml" "$root/gitops/applications/feature-flags.yaml"
printf 'Environment-isolated flagd platform manifests validated\n'
