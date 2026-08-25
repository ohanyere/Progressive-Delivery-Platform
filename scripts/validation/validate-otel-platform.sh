#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
source "$root/platform/observability/version.env"
agent=$(mktemp)
gateway=$(mktemp)
trap 'rm -f "$agent" "$gateway"' EXIT
helm template otel-agent open-telemetry/opentelemetry-collector --version "$OTEL_COLLECTOR_CHART_VERSION" --namespace "$MONITORING_NAMESPACE" -f "$root/platform/observability/otel/agent-values.yaml" >"$agent"
helm template otel-gateway open-telemetry/opentelemetry-collector --version "$OTEL_COLLECTOR_CHART_VERSION" --namespace "$MONITORING_NAMESPACE" -f "$root/platform/observability/otel/gateway-values.yaml" >"$gateway"
rg -q 'kind: DaemonSet' "$agent"
rg -q 'file_log' "$agent"
rg -q 'k8s_attributes' "$agent"
rg -q 'otel-gateway.monitoring.svc.cluster.local:4317' "$agent"
rg -q 'kind: Deployment' "$gateway"
rg -q 'otlphttp/loki' "$gateway"
rg -q 'otlp/tempo' "$gateway"
! rg -q 'kind: Ingress|type: (LoadBalancer|NodePort)' "$agent" "$gateway"
printf 'OpenTelemetry Collector platform contract validated\n'
