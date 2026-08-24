#!/usr/bin/env bash

set -euo pipefail

readonly ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
readonly CHART_DIR="${ROOT_DIR}/deploy/helm/demo-api"
readonly TEST_DIGEST="sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"

temporary_dir="$(mktemp -d)"
trap 'rm -rf "${temporary_dir}"' EXIT INT TERM

require_command() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "required command not found: $1" >&2
    exit 1
  fi
}

assert_contains() {
  local file="$1"
  local expected="$2"
  if ! grep -Fq -- "${expected}" "${file}"; then
    echo "expected rendered manifest to contain: ${expected}" >&2
    exit 1
  fi
}

assert_rejected() {
  local name="$1"
  shift
  if helm template "invalid-${name}" "${CHART_DIR}" "$@" >"${temporary_dir}/${name}.out" 2>&1; then
    echo "invalid values unexpectedly rendered: ${name}" >&2
    exit 1
  fi
  if ! grep -q "values don't meet the specifications" "${temporary_dir}/${name}.out"; then
    echo "invalid values failed for an unexpected reason: ${name}" >&2
    cat "${temporary_dir}/${name}.out" >&2
    exit 1
  fi
}

assert_rollout_structure() {
  local manifest="$1"
  local expected_strategy="$2"
  local expected_scale_down_delay="${3:-30}"
  local expected_experiment="${4:-false}"
  python3 - "${manifest}" "${expected_strategy}" "${expected_scale_down_delay}" "${expected_experiment}" <<'PY'
import sys

import yaml

with open(sys.argv[1], encoding="utf-8") as stream:
    resources = [document for document in yaml.safe_load_all(stream) if document]

expected_strategy = sys.argv[2]
expected_scale_down_delay = int(sys.argv[3])
expected_experiment = sys.argv[4] == "true"
expected_kinds = (
    ["PodMonitor", "Rollout", "Service", "Service", "VirtualService"]
    if expected_strategy == "canary"
    else ["PodMonitor", "Rollout", "Service", "Service"]
)
assert sorted(resource["kind"] for resource in resources) == expected_kinds

rollout = next(resource for resource in resources if resource["kind"] == "Rollout")
services = [resource for resource in resources if resource["kind"] == "Service"]
virtual_services = [resource for resource in resources if resource["kind"] == "VirtualService"]
pod_monitors = [resource for resource in resources if resource["kind"] == "PodMonitor"]
assert rollout["apiVersion"] == "argoproj.io/v1alpha1"

selector = rollout["spec"]["selector"]["matchLabels"]
pod_labels = rollout["spec"]["template"]["metadata"]["labels"]
assert all(pod_labels[key] == value for key, value in selector.items())
assert all(service["spec"]["selector"] == selector for service in services)
assert all("rollouts-pod-template-hash" not in service["spec"]["selector"] for service in services)

assert len(pod_monitors) == 1
pod_monitor = pod_monitors[0]
assert pod_monitor["apiVersion"] == "monitoring.coreos.com/v1"
assert pod_monitor["metadata"]["labels"]["observability.platform.io/profile"] == "standard"
assert pod_monitor["spec"]["selector"]["matchLabels"] == selector
endpoint = pod_monitor["spec"]["podMetricsEndpoints"][0]
assert endpoint["port"] == "http"
assert endpoint["path"] == "/metrics"
assert endpoint["interval"] == "15s"
relabelings = endpoint["relabelings"]
assert relabelings == [
    {"action": "replace", "sourceLabels": ["__meta_kubernetes_namespace"], "targetLabel": "namespace"},
    {"action": "replace", "sourceLabels": ["__meta_kubernetes_pod_label_app_kubernetes_io_name"], "targetLabel": "app"},
    {"action": "replace", "sourceLabels": ["__meta_kubernetes_pod_label_rollouts_pod_template_hash"], "targetLabel": "rollouts_pod_template_hash"},
]
assert not {"pod", "pod_uid", "request_id", "ip", "release_id"}.intersection(
    item["targetLabel"] for item in relabelings
)

strategy = rollout["spec"]["strategy"]
assert set(strategy) == {expected_strategy}

analysis = {
    "templates": [{"templateName": "standard-production", "clusterScope": True}],
    "args": [
        {
            "name": "namespace",
            "valueFrom": {"fieldRef": {"fieldPath": "metadata.namespace"}},
        },
        {
            "name": "application-name",
            "valueFrom": {
                "fieldRef": {
                    "fieldPath": "metadata.labels['app.kubernetes.io/name']"
                }
            },
        },
        {
            "name": "candidate-hash",
            "valueFrom": {"podTemplateHashValue": "Latest"},
        },
    ],
}

if expected_strategy == "canary":
    canary = strategy["canary"]
    stable_name = rollout["metadata"]["name"]
    canary_name = canary["canaryService"]
    virtual_service = virtual_services[0]
    route = virtual_service["spec"]["http"][0]
    assert canary["stableService"] == stable_name
    assert canary_name.endswith("-canary") and len(canary_name) <= 63
    assert {service["metadata"]["name"] for service in services} == {
        stable_name,
        canary_name,
    }
    assert virtual_service["apiVersion"] == "networking.istio.io/v1"
    assert virtual_service["metadata"]["name"].endswith("-traffic")
    assert len(virtual_service["metadata"]["name"]) <= 63
    assert virtual_service["spec"]["hosts"] == [stable_name]
    assert virtual_service["spec"]["gateways"] == ["mesh"]
    assert route["name"] == "primary"
    assert canary["trafficRouting"] == {
        "istio": {
            "virtualService": {
                "name": virtual_service["metadata"]["name"],
                "routes": [route["name"]],
            }
        }
    }
    destinations = route["route"]
    assert [item["destination"]["host"] for item in destinations] == [
        stable_name,
        canary_name,
    ]
    service_port = services[0]["spec"]["ports"][0]["port"]
    assert all(item["destination"]["port"]["number"] == service_port for item in destinations)
    weights = [item["weight"] for item in destinations]
    assert weights == [100, 0]
    assert all(isinstance(weight, int) and 0 <= weight <= 100 for weight in weights)
    assert sum(weights) == 100
    analysis_step = {"analysis": analysis}
    expected_steps = [
        {"setWeight": 5},
        {"pause": {"duration": "2m"}},
        analysis_step,
        {"setWeight": 20},
        {"pause": {"duration": "5m"}},
        analysis_step,
    ]
    if expected_experiment:
        expected_steps.append(
            {
                "experiment": {
                    "duration": "5m",
                    "templates": [
                        {
                            "name": "baseline",
                            "specRef": "stable",
                            "replicas": 1,
                            "weight": 5,
                            "service": {},
                        },
                        {
                            "name": "candidate",
                            "specRef": "canary",
                            "replicas": 1,
                            "weight": 5,
                            "service": {},
                        },
                    ],
                    "analyses": [
                        {
                            "name": "standard-comparison",
                            "templateName": "standard-comparison",
                            "clusterScope": True,
                            "requiredForCompletion": True,
                            "args": [
                                {
                                    "name": "namespace",
                                    "valueFrom": {
                                        "fieldRef": {
                                            "fieldPath": "metadata.namespace"
                                        }
                                    },
                                },
                                {
                                    "name": "application-name",
                                    "valueFrom": {
                                        "fieldRef": {
                                            "fieldPath": "metadata.labels['app.kubernetes.io/name']"
                                        }
                                    },
                                },
                                {
                                    "name": "baseline-hash",
                                    "value": "{{templates.baseline.podTemplateHash}}",
                                },
                                {
                                    "name": "candidate-hash",
                                    "value": "{{templates.candidate.podTemplateHash}}",
                                },
                            ],
                        }
                    ],
                }
            }
        )
    expected_steps.extend([
        {"setWeight": 50},
        {"pause": {"duration": "5m"}},
        analysis_step,
        {"pause": {}},
        {"setWeight": 75},
        {"pause": {"duration": "5m"}},
        analysis_step,
        {"setWeight": 100},
    ])
    assert canary["steps"] == expected_steps
    assert "analysis" not in canary, "background analysis is forbidden"
    manual_pause_index = 10 if expected_experiment else 9
    assert canary["steps"][manual_pause_index] == {"pause": {}}
    if expected_experiment:
        experiment = canary["steps"][6]["experiment"]
        assert [template["weight"] for template in experiment["templates"]] == [5, 5]
        assert sum(template["weight"] for template in experiment["templates"]) == 10
    else:
        assert all("experiment" not in step for step in canary["steps"])
else:
    blue_green = strategy["blueGreen"]
    active_name = rollout["metadata"]["name"]
    preview_name = blue_green["previewService"]
    assert preview_name != active_name
    assert preview_name.endswith("-preview")
    assert len(preview_name) <= 63
    assert {service["metadata"]["name"] for service in services} == {
        active_name,
        preview_name,
    }
    assert blue_green == {
        "activeService": active_name,
        "previewService": preview_name,
        "autoPromotionEnabled": False,
        "scaleDownDelaySeconds": expected_scale_down_delay,
        "prePromotionAnalysis": analysis,
        "postPromotionAnalysis": analysis,
    }
    assert "autoPromotionSeconds" not in blue_green
    assert "previewReplicaCount" not in blue_green
    assert "experiment" not in blue_green
    assert not virtual_services
    assert {"trafficRouting", "stableService", "canaryService"}.isdisjoint(blue_green)

assert "rollbackWindow" not in rollout["spec"]

forbidden_istio_kinds = {
    "Gateway", "DestinationRule", "ServiceEntry", "Sidecar",
    "PeerAuthentication", "AuthorizationPolicy", "RequestAuthentication",
    "EnvoyFilter",
}
assert not forbidden_istio_kinds.intersection(resource["kind"] for resource in resources)
PY
}

require_command helm
require_command grep
require_command mktemp
require_command python3
if ! python3 -c 'import yaml' >/dev/null 2>&1; then
  echo "required Python module not found: yaml" >&2
  exit 1
fi

helm lint "${CHART_DIR}"
helm lint "${CHART_DIR}" \
  --set image.repository=registry.example.com/team/demo-api \
  --set image.tag=v2 \
  --set application.version=v2 \
  --set application.errorRate=0 \
  --set application.latencyMs=0

default_manifest="${temporary_dir}/default.yaml"
healthy_manifest="${temporary_dir}/healthy.yaml"
broken_manifest="${temporary_dir}/broken.yaml"
slow_manifest="${temporary_dir}/slow.yaml"
tagged_manifest="${temporary_dir}/tagged.yaml"
digest_manifest="${temporary_dir}/digest.yaml"
blue_green_manifest="${temporary_dir}/blue-green.yaml"
blue_green_delay_manifest="${temporary_dir}/blue-green-delay.yaml"
blue_green_long_name_manifest="${temporary_dir}/blue-green-long-name.yaml"
blue_green_healthy_manifest="${temporary_dir}/blue-green-healthy.yaml"
blue_green_broken_manifest="${temporary_dir}/blue-green-broken.yaml"
blue_green_slow_manifest="${temporary_dir}/blue-green-slow.yaml"
blue_green_tagged_manifest="${temporary_dir}/blue-green-tagged.yaml"
blue_green_digest_manifest="${temporary_dir}/blue-green-digest.yaml"
experiment_manifest="${temporary_dir}/experiment.yaml"
canary_long_name_manifest="${temporary_dir}/canary-long-name.yaml"

helm template demo-api "${CHART_DIR}" >"${default_manifest}"
helm template healthy "${CHART_DIR}" \
  --set application.version=v2 \
  --set application.releaseId=healthy-candidate \
  --set application.errorRate=0 \
  --set application.latencyMs=0 >"${healthy_manifest}"
helm template broken "${CHART_DIR}" \
  --set application.version=v3-broken \
  --set application.releaseId=broken \
  --set application.errorRate=1 \
  --set application.latencyMs=0 >"${broken_manifest}"
helm template slow "${CHART_DIR}" \
  --set application.version=v4-slow \
  --set application.releaseId=slow \
  --set application.errorRate=0 \
  --set application.latencyMs=300 >"${slow_manifest}"
helm template tagged "${CHART_DIR}" \
  --set image.repository=registry.example.com/team/demo-api \
  --set image.tag=v2 >"${tagged_manifest}"
helm template digest "${CHART_DIR}" \
  --set image.repository=registry.example.com/team/demo-api \
  --set image.tag=ignored \
  --set-string "image.digest=${TEST_DIGEST}" >"${digest_manifest}"
helm template blue-green "${CHART_DIR}" \
  --set delivery.strategy=blueGreen >"${blue_green_manifest}"
helm template blue-green-delay "${CHART_DIR}" \
  --set delivery.strategy=blueGreen \
  --set delivery.blueGreen.scaleDownDelaySeconds=60 >"${blue_green_delay_manifest}"
helm template blue-green-long-name "${CHART_DIR}" \
  --set delivery.strategy=blueGreen \
  --set fullnameOverride=progressive-demo-api-production-name-near-maximum-length-123456 >"${blue_green_long_name_manifest}"
helm template blue-green-healthy "${CHART_DIR}" \
  --set delivery.strategy=blueGreen \
  --set application.version=v2 \
  --set application.releaseId=healthy-candidate \
  --set application.errorRate=0 \
  --set application.latencyMs=0 >"${blue_green_healthy_manifest}"
helm template blue-green-broken "${CHART_DIR}" \
  --set delivery.strategy=blueGreen \
  --set application.version=v3-broken \
  --set application.releaseId=broken \
  --set application.errorRate=1 \
  --set application.latencyMs=0 >"${blue_green_broken_manifest}"
helm template blue-green-slow "${CHART_DIR}" \
  --set delivery.strategy=blueGreen \
  --set application.version=v4-slow \
  --set application.releaseId=slow \
  --set application.errorRate=0 \
  --set application.latencyMs=300 >"${blue_green_slow_manifest}"
helm template blue-green-tagged "${CHART_DIR}" \
  --set delivery.strategy=blueGreen \
  --set image.repository=registry.example.com/team/demo-api \
  --set image.tag=v2 >"${blue_green_tagged_manifest}"
helm template blue-green-digest "${CHART_DIR}" \
  --set delivery.strategy=blueGreen \
  --set image.repository=registry.example.com/team/demo-api \
  --set image.tag=ignored \
  --set-string "image.digest=${TEST_DIGEST}" >"${blue_green_digest_manifest}"
helm template experiment "${CHART_DIR}" \
  --set delivery.experiment.enabled=true >"${experiment_manifest}"
helm template canary-long-name "${CHART_DIR}" \
  --set fullnameOverride=progressive-demo-api-production-name-near-maximum-length-123456 >"${canary_long_name_manifest}"
for manifest in \
  "${default_manifest}" "${healthy_manifest}" "${broken_manifest}" \
  "${slow_manifest}" "${tagged_manifest}" "${digest_manifest}"; do
  assert_rollout_structure "${manifest}" canary
done
assert_rollout_structure "${blue_green_manifest}" blueGreen
assert_rollout_structure "${blue_green_delay_manifest}" blueGreen 60
assert_rollout_structure "${blue_green_long_name_manifest}" blueGreen
assert_rollout_structure "${experiment_manifest}" canary 30 true
assert_rollout_structure "${canary_long_name_manifest}" canary
for manifest in \
  "${blue_green_healthy_manifest}" "${blue_green_broken_manifest}" \
  "${blue_green_slow_manifest}" "${blue_green_tagged_manifest}" \
  "${blue_green_digest_manifest}"; do
  assert_rollout_structure "${manifest}" blueGreen
done

assert_contains "${default_manifest}" 'maxSurge: "25%"'
assert_contains "${default_manifest}" 'maxUnavailable: 0'

assert_contains "${default_manifest}" 'image: "progressive-demo-api:local"'
assert_contains "${default_manifest}" 'containerPort: 8080'
assert_contains "${default_manifest}" 'targetPort: http'
assert_contains "${healthy_manifest}" 'value: "v2"'
assert_contains "${healthy_manifest}" 'value: "healthy-candidate"'
assert_contains "${broken_manifest}" 'value: "v3-broken"'
assert_contains "${broken_manifest}" 'value: "broken"'
assert_contains "${broken_manifest}" 'value: "1"'
assert_contains "${slow_manifest}" 'value: "v4-slow"'
assert_contains "${slow_manifest}" 'value: "slow"'
assert_contains "${slow_manifest}" 'value: "300"'
assert_contains "${tagged_manifest}" 'image: "registry.example.com/team/demo-api:v2"'
assert_contains "${digest_manifest}" "image: \"registry.example.com/team/demo-api@${TEST_DIGEST}\""
assert_contains "${blue_green_healthy_manifest}" 'value: "v2"'
assert_contains "${blue_green_healthy_manifest}" 'value: "healthy-candidate"'
assert_contains "${blue_green_broken_manifest}" 'value: "v3-broken"'
assert_contains "${blue_green_broken_manifest}" 'value: "broken"'
assert_contains "${blue_green_broken_manifest}" 'value: "1"'
assert_contains "${blue_green_slow_manifest}" 'value: "v4-slow"'
assert_contains "${blue_green_slow_manifest}" 'value: "slow"'
assert_contains "${blue_green_slow_manifest}" 'value: "300"'
assert_contains "${blue_green_tagged_manifest}" 'image: "registry.example.com/team/demo-api:v2"'
assert_contains "${blue_green_digest_manifest}" "image: \"registry.example.com/team/demo-api@${TEST_DIGEST}\""
for manifest in "${digest_manifest}" "${blue_green_digest_manifest}"; do
  if grep -Fq 'demo-api:ignored@' "${manifest}"; then
    echo "digest rendering incorrectly included the image tag" >&2
    exit 1
  fi
done

assert_rejected error-rate --set application.errorRate=2
assert_rejected latency --set application.latencyMs=-100
assert_rejected pull-policy --set image.pullPolicy=Sometimes
assert_rejected replicas --set replicaCount=0
assert_rejected digest --set-string image.digest=sha256:not-a-digest
assert_rejected revision-history --set rollout.revisionHistoryLimit=0
assert_rejected progress-deadline --set rollout.progressDeadlineSeconds=0
assert_rejected max-surge --set-string rollout.maxSurge=101%
assert_rejected delivery-strategy --set delivery.strategy=rolling
assert_rejected delivery-profile --set delivery.profile=unapproved
assert_rejected scale-down-delay --set delivery.blueGreen.scaleDownDelaySeconds=29
assert_rejected scale-down-delay-type --set-string delivery.blueGreen.scaleDownDelaySeconds=thirty
assert_rejected blue-green-experiment --set delivery.strategy=blueGreen --set delivery.experiment.enabled=true
assert_rejected experiment-profile --set delivery.experiment.profile=unapproved
assert_rejected experiment-enabled-type --set-string delivery.experiment.enabled=true
assert_rejected experiment-weight --set delivery.experiment.weight=50
assert_rejected experiment-threshold --set delivery.experiment.maxErrorDelta=0.5
assert_rejected experiment-structure --set-json 'delivery.experiment.templates=[{"name":"unsafe"}]'
assert_rejected legacy-canary-profile --set rollout.canary.profile=standard-production
assert_rejected legacy-raw-steps --set-json 'rollout.canary.steps=[{"setWeight":100}]'

echo "Demo API Helm chart validation passed."
