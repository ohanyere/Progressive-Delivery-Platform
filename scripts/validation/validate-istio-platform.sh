#!/usr/bin/env bash

set -euo pipefail

readonly ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
readonly PLATFORM_DIR="${ROOT_DIR}/platform/istio"
readonly VERSION_FILE="${PLATFORM_DIR}/version.env"
readonly CHART_REPOSITORY="https://istio-release.storage.googleapis.com/charts"

# shellcheck disable=SC1090
source "${VERSION_FILE}"

: "${ISTIO_VERSION:?ISTIO_VERSION is required}"
: "${ISTIO_NAMESPACE:?ISTIO_NAMESPACE is required}"

for command in helm mktemp python3; do
  if ! command -v "${command}" >/dev/null 2>&1; then
    echo "required command not found: ${command}" >&2
    exit 1
  fi
done
if ! python3 -c 'import jsonschema, yaml' >/dev/null 2>&1; then
  echo "required Python modules not found: jsonschema and yaml" >&2
  exit 1
fi

temporary_dir="$(mktemp -d)"
trap 'rm -rf "${temporary_dir}"' EXIT INT TERM
mkdir -p "${temporary_dir}/cache"

readonly HELM_REPOSITORY_CONFIG="/dev/null"
readonly HELM_REPOSITORY_CACHE="${temporary_dir}/cache"
export HELM_REPOSITORY_CONFIG HELM_REPOSITORY_CACHE

for chart in base istiod; do
  helm pull "${chart}" \
    --repo "${CHART_REPOSITORY}" \
    --version "${ISTIO_VERSION}" \
    --destination "${temporary_dir}" >/dev/null

  archive="${temporary_dir}/${chart}-${ISTIO_VERSION}.tgz"
  metadata="$(helm show chart "${archive}")"
  chart_version="$(awk '$1 == "version:" {print $2; exit}' <<<"${metadata}")"
  app_version="$(awk '$1 == "appVersion:" {print $2; exit}' <<<"${metadata}")"
  if [[ "${chart_version}" != "${ISTIO_VERSION}" || "${app_version}" != "${ISTIO_VERSION}" ]]; then
    echo "expected ${chart} chart/app version ${ISTIO_VERSION}, got ${chart_version}/${app_version}" >&2
    exit 1
  fi
done

base_manifest="${temporary_dir}/base.yaml"
istiod_manifest="${temporary_dir}/istiod.yaml"
application_manifest="${temporary_dir}/application.yaml"
blue_green_manifest="${temporary_dir}/blue-green.yaml"
helm template istio-base "${temporary_dir}/base-${ISTIO_VERSION}.tgz" \
  --namespace "${ISTIO_NAMESPACE}" \
  --values "${PLATFORM_DIR}/base-values.yaml" >"${base_manifest}"
helm template istiod "${temporary_dir}/istiod-${ISTIO_VERSION}.tgz" \
  --namespace "${ISTIO_NAMESPACE}" \
  --values "${PLATFORM_DIR}/istiod-values.yaml" >"${istiod_manifest}"
helm template demo-api "${ROOT_DIR}/deploy/helm/demo-api" >"${application_manifest}"
helm template demo-api "${ROOT_DIR}/deploy/helm/demo-api" \
  --set delivery.strategy=blueGreen >"${blue_green_manifest}"

if [[ "${1:-}" == "--render" ]]; then
  cat "${base_manifest}"
  echo "---"
  cat "${istiod_manifest}"
  exit 0
fi

python3 - "${base_manifest}" "${istiod_manifest}" "${application_manifest}" "${blue_green_manifest}" "${ISTIO_NAMESPACE}" <<'PY'
import sys
import jsonschema
import yaml

def resources(path):
    with open(path, encoding="utf-8") as stream:
        return [document for document in yaml.safe_load_all(stream) if document]

base = resources(sys.argv[1])
istiod = resources(sys.argv[2])
application = resources(sys.argv[3])
blue_green = resources(sys.argv[4])
namespace = sys.argv[5]

crds = {
    resource["metadata"]["name"]: resource
    for resource in base
    if resource.get("kind") == "CustomResourceDefinition"
}
assert "virtualservices.networking.istio.io" in crds
virtual_service_crd = crds["virtualservices.networking.istio.io"]
assert virtual_service_crd["spec"]["group"] == "networking.istio.io"
versions = {version["name"]: version for version in virtual_service_crd["spec"]["versions"]}
assert "v1" in versions and versions["v1"]["served"] is True
virtual_service_schema = versions["v1"].get("schema", {}).get("openAPIV3Schema")
assert virtual_service_schema
virtual_service = next(resource for resource in application if resource.get("kind") == "VirtualService")
jsonschema.Draft7Validator(virtual_service_schema).validate(virtual_service)
assert not any(resource.get("kind") == "VirtualService" for resource in blue_green)

# Installed by upstream base, but deliberately unused by the application chart.
assert "destinationrules.networking.istio.io" in crds

deployments = [resource for resource in istiod if resource.get("kind") == "Deployment"]
assert len(deployments) == 1
deployment = deployments[0]
assert deployment["metadata"]["namespace"] == namespace
assert deployment["metadata"]["name"] == "istiod"
assert any(resource.get("kind") == "HorizontalPodAutoscaler" for resource in istiod)
assert any(resource.get("kind") == "MutatingWebhookConfiguration" for resource in istiod)

forbidden = {
    "Gateway", "VirtualService", "DestinationRule", "ServiceEntry",
    "PeerAuthentication", "AuthorizationPolicy", "RequestAuthentication",
}
assert not any(resource.get("kind") in forbidden for resource in istiod)
assert not any(
    resource.get("kind") in {"Deployment", "DaemonSet"}
    and resource.get("metadata", {}).get("name", "").startswith(("istio-ingress", "ztunnel"))
    for resource in base + istiod
)
PY

echo "Verified Istio base and istiod charts ${ISTIO_VERSION}."
echo "Verified networking.istio.io/v1 VirtualService and DestinationRule CRDs."
echo "Istio platform rendering validation passed without contacting Kubernetes."
