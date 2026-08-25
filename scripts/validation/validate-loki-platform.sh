#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
source "$root/platform/observability/version.env"
render=$(mktemp); trap 'rm -f "$render"' EXIT
helm template loki grafana-community/loki --version "$LOKI_CHART_VERSION" --namespace "$MONITORING_NAMESPACE" -f "$root/platform/observability/loki/values.yaml" >"$render"
rg -q 'grafana/loki:3.7.6' "$render"
rg -q 'object_store: filesystem' "$render"
rg -q 'allow_structured_metadata: true' "$render"
! rg -qi 'kind: Ingress|amazonaws|access_key|secret_key' "$render"
printf 'Loki platform contract validated\n'
