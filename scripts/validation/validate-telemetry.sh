#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
"$root/scripts/validation/validate-otel-platform.sh"
"$root/scripts/validation/validate-loki-platform.sh"
"$root/scripts/validation/validate-tempo-platform.sh"
rg -q 'matcherRegex:.*trace_id' "$root/platform/observability/values.yaml"
rg -q 'datasourceUid: tempo' "$root/platform/observability/values.yaml"
rg -q 'filterByTraceID: true' "$root/platform/observability/values.yaml"
! rg -q 'TEMPO_URL|LOKI_URL' "$root/apps/demo-api" "$root/deploy/helm/demo-api"
printf 'Telemetry and Grafana correlation contracts validated\n'
