#!/usr/bin/env bash

set -euo pipefail

readonly ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
readonly POLICY_FILE="${ROOT_DIR}/platform/argo-rollouts/analysis/standard-production.yaml"

if ! command -v python3 >/dev/null 2>&1; then
  echo "required command not found: python3" >&2
  exit 1
fi
if ! python3 -c 'import yaml' >/dev/null 2>&1; then
  echo "required Python module not found: yaml" >&2
  exit 1
fi

python3 - "${POLICY_FILE}" <<'PY'
import re
import sys

import yaml

with open(sys.argv[1], encoding="utf-8") as stream:
    policy = yaml.safe_load(stream)

assert policy["apiVersion"] == "argoproj.io/v1alpha1"
assert policy["kind"] == "ClusterAnalysisTemplate"
assert policy["metadata"] == {"name": "standard-production"}
assert [arg["name"] for arg in policy["spec"]["args"]] == [
    "namespace",
    "application-name",
    "candidate-hash",
]

metrics = {metric["name"]: metric for metric in policy["spec"]["metrics"]}
assert set(metrics) == {
    "minimum-request-sample",
    "http-error-rate",
    "http-success-rate",
    "p95-request-latency",
}

for metric in metrics.values():
    assert metric["count"] == 5
    assert metric["interval"] == "30s"
    assert metric["failureLimit"] == 2
    assert metric["consecutiveSuccessLimit"] == 3
    assert "len(result) == 1" in metric["successCondition"]
    assert "!isNaN(result[0])" in metric["successCondition"]
    assert "len(result) == 1" in metric["failureCondition"]
    assert "!isNaN(result[0])" in metric["failureCondition"]
    prometheus = metric["provider"]["prometheus"]
    assert prometheus["address"] == "http://prometheus.monitoring.svc.cluster.local:9090"
    query = prometheus["query"]
    assert 'route="/api/demo"' in query
    assert 'namespace="{{ args.namespace }}"' in query
    assert 'app="{{ args.application-name }}"' in query
    assert 'rollouts_pod_template_hash="{{ args.candidate-hash }}"' in query
    assert "canary-hash" not in query
    assert "istio_" not in query
    assert "progressive_demo_api_simulated_failures_total" not in query
    assert "release_id=" not in query and "pod=" not in query

sample = metrics["minimum-request-sample"]
assert ">= 20" in sample["successCondition"]
assert "== 0" in sample["failureCondition"]
assert "increase(progressive_demo_api_http_requests_total" in sample["provider"]["prometheus"]["query"]

errors = metrics["http-error-rate"]
assert "<= 0.01" in errors["successCondition"]
assert "> 0.01" in errors["failureCondition"]
assert 'status_code=~"5.."' in errors["provider"]["prometheus"]["query"]

success = metrics["http-success-rate"]
assert ">= 0.99" in success["successCondition"]
assert "< 0.99" in success["failureCondition"]
assert 'status_code=~"2.."' in success["provider"]["prometheus"]["query"]

latency = metrics["p95-request-latency"]
assert "<= 0.500" in latency["successCondition"]
assert "> 0.500" in latency["failureCondition"]
latency_query = latency["provider"]["prometheus"]["query"]
assert "histogram_quantile(\n  0.95," in latency_query
assert "progressive_demo_api_http_request_duration_seconds_bucket" in latency_query
assert "sum by (le)" in latency_query

queries = "\n".join(
    metric["provider"]["prometheus"]["query"] for metric in metrics.values()
)
assert set(re.findall(r"\[(\d+[smh])\]", queries)) == {"2m"}
PY

echo "Argo Rollouts standard production analysis policy validation passed."
