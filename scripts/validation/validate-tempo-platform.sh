#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
source "$root/platform/observability/version.env"
render=$(mktemp); trap 'rm -f "$render"' EXIT
helm template tempo grafana-community/tempo --version "$TEMPO_CHART_VERSION" --namespace "$MONITORING_NAMESPACE" -f "$root/platform/observability/tempo/values.yaml" >"$render"
rg -q 'grafana/tempo:3.0.2' "$render"
rg -q 'target: all' "$render"
rg -q 'endpoint: 0.0.0.0:4317' "$render"
! rg -qi 'kind: Ingress|kafka|amazonaws|access_key|secret_key' "$render"
printf 'Tempo platform contract validated\n'
