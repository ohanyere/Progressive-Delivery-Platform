#!/usr/bin/env bash

set -euo pipefail

readonly ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
readonly PLATFORM_DIR="${ROOT_DIR}/platform/argocd"
readonly VERSION_FILE="${PLATFORM_DIR}/version.env"
readonly CHART_REPOSITORY="https://argoproj.github.io/argo-helm"

# shellcheck disable=SC1090
source "${VERSION_FILE}"

: "${ARGO_CD_VERSION:?ARGO_CD_VERSION is required}"
: "${ARGO_CD_HELM_CHART_VERSION:?ARGO_CD_HELM_CHART_VERSION is required}"
: "${ARGO_CD_NAMESPACE:?ARGO_CD_NAMESPACE is required}"

for command in helm mktemp python3; do
  if ! command -v "${command}" >/dev/null 2>&1; then
    echo "required command not found: ${command}" >&2
    exit 1
  fi
done
if ! python3 -c 'import yaml' >/dev/null 2>&1; then
  echo "required Python module not found: yaml" >&2
  exit 1
fi

temporary_dir="$(mktemp -d)"
trap 'rm -rf "${temporary_dir}"' EXIT INT TERM
mkdir -p "${temporary_dir}/cache"

readonly HELM_REPOSITORY_CONFIG="/dev/null"
readonly HELM_REPOSITORY_CACHE="${temporary_dir}/cache"
export HELM_REPOSITORY_CONFIG HELM_REPOSITORY_CACHE

helm pull argo-cd \
  --repo "${CHART_REPOSITORY}" \
  --version "${ARGO_CD_HELM_CHART_VERSION}" \
  --destination "${temporary_dir}" >/dev/null

chart_archive="${temporary_dir}/argo-cd-${ARGO_CD_HELM_CHART_VERSION}.tgz"
chart_metadata="${temporary_dir}/chart.yaml"
helm show chart "${chart_archive}" >"${chart_metadata}"
read -r actual_chart_version actual_app_version < <(
  python3 - "${chart_metadata}" <<'PY'
import sys
import yaml

with open(sys.argv[1], encoding="utf-8") as stream:
    metadata = yaml.safe_load(stream)
print(metadata["version"], metadata["appVersion"])
PY
)

if [[ "${actual_chart_version}" != "${ARGO_CD_HELM_CHART_VERSION}" ]]; then
  echo "expected chart ${ARGO_CD_HELM_CHART_VERSION}, got ${actual_chart_version}" >&2
  exit 1
fi
if [[ "${actual_app_version}" != "${ARGO_CD_VERSION}" ]]; then
  echo "expected appVersion ${ARGO_CD_VERSION}, got ${actual_app_version}" >&2
  exit 1
fi

rendered_manifest="${temporary_dir}/argocd.yaml"
helm template argocd "${chart_archive}" \
  --namespace "${ARGO_CD_NAMESPACE}" \
  --include-crds \
  --values "${PLATFORM_DIR}/values.yaml" >"${rendered_manifest}"

if [[ "${1:-}" == "--render" ]]; then
  cat "${rendered_manifest}"
  exit 0
fi

python3 - "${rendered_manifest}" "${ARGO_CD_NAMESPACE}" "${ARGO_CD_VERSION}" <<'PY'
import sys
import yaml

with open(sys.argv[1], encoding="utf-8") as stream:
    resources = [document for document in yaml.safe_load_all(stream) if document]
namespace, version = sys.argv[2:]

crd_names = {
    resource["metadata"]["name"]
    for resource in resources
    if resource.get("kind") == "CustomResourceDefinition"
}
assert {
    "applications.argoproj.io",
    "applicationsets.argoproj.io",
    "appprojects.argoproj.io",
}.issubset(crd_names)

workloads = [
    resource for resource in resources
    if resource.get("kind") in {"Deployment", "StatefulSet"}
]
names = {resource["metadata"]["name"] for resource in workloads}
required_names = {
    "argocd-application-controller",
    "argocd-applicationset-controller",
    "argocd-repo-server",
    "argocd-server",
    "argocd-redis",
}
assert required_names.issubset(names), required_names - names
assert not any("dex" in name or "notifications" in name for name in names)
assert all(resource["metadata"]["namespace"] == namespace for resource in workloads)
assert all(resource["spec"]["replicas"] == 1 for resource in workloads)

images = [
    container["image"]
    for resource in workloads
    for container in resource["spec"]["template"]["spec"]["containers"]
]
assert any(image.endswith(":" + version) for image in images)

server_service = next(
    resource for resource in resources
    if resource.get("kind") == "Service"
    and resource["metadata"]["name"] == "argocd-server"
)
assert server_service["spec"]["type"] == "ClusterIP"

forbidden_kinds = {
    "Ingress", "Gateway", "HTTPRoute", "ServiceMonitor", "PodMonitor",
    "Application", "ApplicationSet", "AppProject",
}
assert not forbidden_kinds.intersection(resource.get("kind") for resource in resources)

config = next(
    resource for resource in resources
    if resource.get("kind") == "ConfigMap"
    and resource["metadata"]["name"] == "argocd-cm"
)
assert config["data"]["application.resourceTrackingMethod"] == "annotation"
PY

"${ROOT_DIR}/scripts/validation/validate-gitops.sh" \
  --crd-manifest "${rendered_manifest}"

echo "Verified Argo CD chart ${actual_chart_version} with appVersion ${actual_app_version}."
echo "Verified Application, ApplicationSet, and AppProject CRDs."
echo "Argo CD platform rendering validation passed without contacting Kubernetes."
