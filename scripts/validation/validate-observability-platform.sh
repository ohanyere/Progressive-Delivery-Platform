#!/usr/bin/env bash

set -euo pipefail

readonly ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
readonly PLATFORM_DIR="${ROOT_DIR}/platform/observability"
readonly VERSION_FILE="${PLATFORM_DIR}/version.env"
readonly CHART_REPOSITORY="https://prometheus-community.github.io/helm-charts"

# shellcheck disable=SC1090
source "${VERSION_FILE}"

for command in curl helm jq mktemp python3; do
  command -v "${command}" >/dev/null 2>&1 || { echo "required command not found: ${command}" >&2; exit 1; }
done
python3 -c 'import yaml, jsonschema' >/dev/null 2>&1 || { echo "required Python modules not found: yaml/jsonschema" >&2; exit 1; }

temporary_dir="$(mktemp -d)"
trap 'rm -rf "${temporary_dir}"' EXIT INT TERM
chart_file="${temporary_dir}/kube-prometheus-stack.tgz"
rendered="${temporary_dir}/observability.yaml"
crds_file="${temporary_dir}/crds.yaml"
application_render="${temporary_dir}/demo-api.yaml"
chart_url="https://github.com/prometheus-community/helm-charts/releases/download/kube-prometheus-stack-${KUBE_PROMETHEUS_STACK_VERSION}/kube-prometheus-stack-${KUBE_PROMETHEUS_STACK_VERSION}.tgz"

if [[ -n "${OBSERVABILITY_CHART_FILE:-}" ]]; then
  cp "${OBSERVABILITY_CHART_FILE}" "${chart_file}"
else
  curl --fail --location --silent --show-error --retry 3 "${chart_url}" --output "${chart_file}"
fi
chart_metadata="$(helm show chart "${chart_file}")"
grep -Fxq "version: ${KUBE_PROMETHEUS_STACK_VERSION}" <<<"${chart_metadata}"
grep -Fxq "appVersion: ${PROMETHEUS_OPERATOR_VERSION}" <<<"${chart_metadata}"

helm template "${HELM_RELEASE_NAME}" "${chart_file}" \
  --namespace "${MONITORING_NAMESPACE}" \
  --values "${PLATFORM_DIR}/values.yaml" >"${rendered}"
helm show crds "${chart_file}" >"${crds_file}"
helm template demo-api "${ROOT_DIR}/deploy/helm/demo-api" \
  --namespace demo-api-production >"${application_render}"
printf '\n---\n' >>"${rendered}"
cat "${PLATFORM_DIR}/prometheus-alias.yaml" >>"${rendered}"

python3 - "${rendered}" "${PLATFORM_DIR}/values.yaml" "${PLATFORM_DIR}/prometheus-alias.yaml" "${PROMETHEUS_IMAGE}" "${crds_file}" "${application_render}" <<'PY'
import sys
import re
import jsonschema
import yaml

def load(path):
    with open(path, encoding="utf-8") as stream:
        return [item for item in yaml.safe_load_all(stream) if item]

resources = load(sys.argv[1])
values = load(sys.argv[2])[0]
alias = load(sys.argv[3])[0]
kinds = {item["kind"] for item in resources}
for required in ("Prometheus", "Alertmanager", "Deployment", "DaemonSet", "Service"):
    assert required in kinds, required

with open(sys.argv[5], encoding="utf-8") as stream:
    crd_text = stream.read()
crd_names = set(re.findall(r"^  name: ([a-z0-9.-]+\.monitoring\.coreos\.com)$", crd_text, re.MULTILINE))
required_crds = {
    "prometheuses.monitoring.coreos.com",
    "alertmanagers.monitoring.coreos.com",
    "podmonitors.monitoring.coreos.com",
    "servicemonitors.monitoring.coreos.com",
    "prometheusrules.monitoring.coreos.com",
}
assert required_crds <= crd_names

class CrdLoader(yaml.SafeLoader):
    pass
CrdLoader.add_constructor(
    "tag:yaml.org,2002:value",
    lambda loader, node: loader.construct_scalar(node),
)
with open(sys.argv[5], encoding="utf-8") as stream:
    crds = [item for item in yaml.load_all(stream, Loader=CrdLoader) if item]
pod_monitor_crd = next(
    item for item in crds
    if item.get("kind") == "CustomResourceDefinition"
    and item["metadata"]["name"] == "podmonitors.monitoring.coreos.com"
)
pod_monitor_schema = next(
    item["schema"]["openAPIV3Schema"]
    for item in pod_monitor_crd["spec"]["versions"] if item["name"] == "v1"
)
pod_monitors = [item for item in load(sys.argv[6]) if item["kind"] == "PodMonitor"]
assert len(pod_monitors) == 1
jsonschema.Draft7Validator(pod_monitor_schema).validate(pod_monitors[0])

prometheus = next(item for item in resources if item["kind"] == "Prometheus")
spec = prometheus["spec"]
assert spec["replicas"] == 1 and spec["retention"] == "15d"
assert spec["podMonitorSelector"]["matchLabels"] == {"observability.platform.io/profile": "standard"}
assert spec["podMonitorNamespaceSelector"]["matchLabels"] == {"observability.platform.io/enabled": "true"}
image = spec["image"]
assert image == sys.argv[4], (image, sys.argv[4])

assert values["grafana"]["admin"]["existingSecret"] == "observability-grafana-admin"
assert values["grafana"]["sidecar"]["datasources"]["url"] == "http://prometheus.monitoring.svc.cluster.local:9090"
assert values["alertmanager"]["config"]["receivers"] == [{"name": "null"}]
assert not values["windowsMonitoring"]["enabled"] and not values["thanosRuler"]["enabled"]
assert values["prometheus"]["prometheusSpec"]["remoteWrite"] == []

assert alias["spec"]["type"] == "ExternalName"
assert alias["spec"]["externalName"] == "observability-prometheus.monitoring.svc.cluster.local"
assert alias["spec"]["ports"][0]["port"] == 9090

for item in resources:
    assert item["kind"] != "Ingress"
    if item["kind"] == "Service":
        assert item.get("spec", {}).get("type", "ClusterIP") not in {"LoadBalancer", "NodePort"}
PY

jq --exit-status '.uid == "progressive-delivery" and (.panels | length == 9) and (.templating.list | length == 3)' \
  "${PLATFORM_DIR}/grafana/dashboards/progressive-delivery.json" >/dev/null
grep -Fq 'grafana_dashboard: "1"' "${PLATFORM_DIR}/grafana/kustomization.yaml"

if [[ "${1:-}" == "--render" ]]; then
  cat "${rendered}"
else
  echo "Observability platform ${KUBE_PROMETHEUS_STACK_VERSION} (${PROMETHEUS_OPERATOR_VERSION}) validation passed."
fi
