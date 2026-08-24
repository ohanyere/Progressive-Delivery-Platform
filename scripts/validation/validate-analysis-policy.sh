#!/usr/bin/env bash

set -euo pipefail

readonly ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
readonly PRODUCTION_POLICY_FILE="${ROOT_DIR}/platform/argo-rollouts/analysis/standard-production.yaml"
readonly COMPARISON_POLICY_FILE="${ROOT_DIR}/platform/argo-rollouts/analysis/standard-comparison.yaml"

if ! command -v python3 >/dev/null 2>&1; then
  echo "required command not found: python3" >&2
  exit 1
fi
if ! python3 -c 'import yaml' >/dev/null 2>&1; then
  echo "required Python module not found: yaml" >&2
  exit 1
fi

python3 - "${PRODUCTION_POLICY_FILE}" "${COMPARISON_POLICY_FILE}" <<'PY'
import re
import sys

import yaml

with open(sys.argv[1], encoding="utf-8") as stream:
    policy = yaml.safe_load(stream)
with open(sys.argv[2], encoding="utf-8") as stream:
    comparison_policy = yaml.safe_load(stream)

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
    assert "sum(" in query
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
assert "sum by (le, " not in latency_query

queries = "\n".join(
    metric["provider"]["prometheus"]["query"] for metric in metrics.values()
)
assert set(re.findall(r"\[(\d+[smh])\]", queries)) == {"2m"}

assert comparison_policy["apiVersion"] == "argoproj.io/v1alpha1"
assert comparison_policy["kind"] == "ClusterAnalysisTemplate"
assert comparison_policy["metadata"] == {"name": "standard-comparison"}
assert [arg["name"] for arg in comparison_policy["spec"]["args"]] == [
    "namespace",
    "application-name",
    "baseline-hash",
    "candidate-hash",
]

comparison_metrics = {
    metric["name"]: metric for metric in comparison_policy["spec"]["metrics"]
}
assert set(comparison_metrics) == {
    "baseline-request-sample",
    "candidate-request-sample",
    "error-rate-degradation",
    "success-rate-degradation",
    "p95-latency-ratio",
}
for metric in comparison_metrics.values():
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
    assert "sum(" in query
    assert 'route="/api/demo"' in query
    assert 'namespace="{{ args.namespace }}"' in query
    assert 'app="{{ args.application-name }}"' in query
    assert "istio_" not in query and "trafficRouting" not in query
    assert "release_id=" not in query and "pod=" not in query

for name in ("baseline-request-sample", "candidate-request-sample"):
    sample = comparison_metrics[name]
    assert ">= 20" in sample["successCondition"]
    assert "== 0" in sample["failureCondition"]

error_degradation = comparison_metrics["error-rate-degradation"]
assert "<= 0.005" in error_degradation["successCondition"]
assert "> 0.005" in error_degradation["failureCondition"]
assert 'status_code=~"5.."' in error_degradation["provider"]["prometheus"]["query"]

success_degradation = comparison_metrics["success-rate-degradation"]
assert "<= 0.005" in success_degradation["successCondition"]
assert "> 0.005" in success_degradation["failureCondition"]
assert 'status_code=~"2.."' in success_degradation["provider"]["prometheus"]["query"]

latency_ratio = comparison_metrics["p95-latency-ratio"]
assert "<= 1.20" in latency_ratio["successCondition"]
assert "> 1.20" in latency_ratio["failureCondition"]
assert latency_ratio["provider"]["prometheus"]["query"].count("histogram_quantile(") == 2
assert latency_ratio["provider"]["prometheus"]["query"].count("sum by (le)") == 2

comparison_queries = "\n".join(
    metric["provider"]["prometheus"]["query"]
    for metric in comparison_metrics.values()
)
assert 'rollouts_pod_template_hash="{{ args.baseline-hash }}"' in comparison_queries
assert 'rollouts_pod_template_hash="{{ args.candidate-hash }}"' in comparison_queries
assert set(re.findall(r"\[(\d+[smh])\]", comparison_queries)) == {"2m"}
PY

echo "Argo Rollouts production and comparison analysis policy validation passed."
