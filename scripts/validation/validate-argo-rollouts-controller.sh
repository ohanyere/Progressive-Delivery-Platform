#!/usr/bin/env bash

set -euo pipefail

readonly ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
readonly PLATFORM_DIR="${ROOT_DIR}/platform/argo-rollouts"
readonly APPLICATION_CHART_DIR="${ROOT_DIR}/deploy/helm/demo-api"
readonly PRODUCTION_POLICY_FILE="${PLATFORM_DIR}/analysis/standard-production.yaml"
readonly COMPARISON_POLICY_FILE="${PLATFORM_DIR}/analysis/standard-comparison.yaml"
readonly VERSION_FILE="${PLATFORM_DIR}/version.env"
readonly CHART_REPOSITORY="https://argoproj.github.io/argo-helm"

# shellcheck disable=SC1090
source "${VERSION_FILE}"

: "${ARGO_ROLLOUTS_VERSION:?ARGO_ROLLOUTS_VERSION is required}"
: "${ARGO_ROLLOUTS_HELM_CHART_VERSION:?ARGO_ROLLOUTS_HELM_CHART_VERSION is required}"
: "${ARGO_ROLLOUTS_NAMESPACE:?ARGO_ROLLOUTS_NAMESPACE is required}"

temporary_dir="$(mktemp -d)"
trap 'rm -rf "${temporary_dir}"' EXIT INT TERM
mkdir -p "${temporary_dir}/cache"

readonly HELM_REPOSITORY_CONFIG="/dev/null"
readonly HELM_REPOSITORY_CACHE="${temporary_dir}/cache"
export HELM_REPOSITORY_CONFIG HELM_REPOSITORY_CACHE

helm pull argo-rollouts \
  --repo "${CHART_REPOSITORY}" \
  --version "${ARGO_ROLLOUTS_HELM_CHART_VERSION}" \
  --destination "${temporary_dir}" >/dev/null

chart_archive="${temporary_dir}/argo-rollouts-${ARGO_ROLLOUTS_HELM_CHART_VERSION}.tgz"
chart_metadata="$(helm show chart "${chart_archive}")"
actual_chart_version="$(awk '$1 == "version:" {print $2; exit}' <<<"${chart_metadata}")"
actual_app_version="$(awk '$1 == "appVersion:" {print $2; exit}' <<<"${chart_metadata}")"

if [[ "${actual_chart_version}" != "${ARGO_ROLLOUTS_HELM_CHART_VERSION}" ]]; then
  echo "expected chart ${ARGO_ROLLOUTS_HELM_CHART_VERSION}, got ${actual_chart_version}" >&2
  exit 1
fi
if [[ "${actual_app_version}" != "${ARGO_ROLLOUTS_VERSION}" ]]; then
  echo "expected appVersion ${ARGO_ROLLOUTS_VERSION}, got ${actual_app_version}" >&2
  exit 1
fi

rendered_manifest="${temporary_dir}/controller.yaml"
helm template argo-rollouts "${chart_archive}" \
  --namespace "${ARGO_ROLLOUTS_NAMESPACE}" \
  --include-crds \
  --values "${PLATFORM_DIR}/values.yaml" >"${rendered_manifest}"

if [[ "${1:-}" == "--render" ]]; then
  cat "${rendered_manifest}"
  exit 0
fi

if ! python3 -c 'import jsonschema, yaml' >/dev/null 2>&1; then
  echo "required Python modules not found: jsonschema and yaml" >&2
  exit 1
fi

"${ROOT_DIR}/scripts/validation/validate-analysis-policy.sh"

application_manifest="${temporary_dir}/application.yaml"
blue_green_manifest="${temporary_dir}/blue-green-application.yaml"
experiment_manifest="${temporary_dir}/experiment-application.yaml"
helm template demo-api "${APPLICATION_CHART_DIR}" >"${application_manifest}"
helm template demo-api "${APPLICATION_CHART_DIR}" \
  --set delivery.strategy=blueGreen >"${blue_green_manifest}"
helm template demo-api "${APPLICATION_CHART_DIR}" \
  --set delivery.experiment.enabled=true >"${experiment_manifest}"
python3 - "${rendered_manifest}" "${application_manifest}" "${blue_green_manifest}" "${experiment_manifest}" "${PRODUCTION_POLICY_FILE}" "${COMPARISON_POLICY_FILE}" <<'PY'
import sys

import jsonschema
import yaml

with open(sys.argv[1], encoding="utf-8") as stream:
    controller_resources = [document for document in yaml.safe_load_all(stream) if document]
with open(sys.argv[2], encoding="utf-8") as stream:
    application_resources = [document for document in yaml.safe_load_all(stream) if document]
with open(sys.argv[3], encoding="utf-8") as stream:
    blue_green_resources = [document for document in yaml.safe_load_all(stream) if document]
with open(sys.argv[4], encoding="utf-8") as stream:
    experiment_resources = [document for document in yaml.safe_load_all(stream) if document]
with open(sys.argv[5], encoding="utf-8") as stream:
    production_policy = yaml.safe_load(stream)
with open(sys.argv[6], encoding="utf-8") as stream:
    comparison_policy = yaml.safe_load(stream)

def crd_schema(name):
    crd = next(
        resource
        for resource in controller_resources
        if resource.get("kind") == "CustomResourceDefinition"
        and resource["metadata"]["name"] == name
    )
    version = next(version for version in crd["spec"]["versions"] if version["name"] == "v1alpha1")
    return version["schema"]["openAPIV3Schema"]

rollout_schema = crd_schema("rollouts.argoproj.io")
for resources in (application_resources, blue_green_resources, experiment_resources):
    rollout = next(resource for resource in resources if resource.get("kind") == "Rollout")
    jsonschema.Draft7Validator(rollout_schema).validate(rollout)
analysis_schema = crd_schema("clusteranalysistemplates.argoproj.io")
for policy in (production_policy, comparison_policy):
    jsonschema.Draft7Validator(analysis_schema).validate(policy)

# The controller materializes Experiment resources from a schema-validated
# Rollout experiment step; ensure the pinned dependency supplies that CRD.
crd_schema("experiments.argoproj.io")

provider_rules = [
    rule
    for resource in controller_resources
    if resource.get("kind") in {"Role", "ClusterRole"}
    for rule in resource.get("rules", [])
    if "networking.istio.io" in rule.get("apiGroups", [])
]
assert len(provider_rules) == 1
assert set(provider_rules[0]["resources"]) == {"virtualservices", "destinationrules"}
assert set(provider_rules[0]["verbs"]) == {"watch", "get", "update", "patch", "list"}

unrelated_provider_groups = {
    "split.smi-spec.io", "getambassador.io", "x.getambassador.io",
    "elbv2.k8s.aws", "appmesh.k8s.aws", "traefik.containo.us", "traefik.io",
    "apisix.apache.org", "projectcontour.io", "networking.gloo.solo.io",
    "gateway.networking.k8s.io",
}
rendered_groups = {
    group
    for resource in controller_resources
    if resource.get("kind") in {"Role", "ClusterRole"}
    for rule in resource.get("rules", [])
    for group in rule.get("apiGroups", [])
}
assert unrelated_provider_groups.isdisjoint(rendered_groups)
PY

assert_contains() {
  local expected="$1"
  if ! grep -Fq -- "${expected}" "${rendered_manifest}"; then
    echo "expected controller render to contain: ${expected}" >&2
    exit 1
  fi
}

assert_contains "kind: CustomResourceDefinition"
assert_contains "name: rollouts.argoproj.io"
assert_contains "name: experiments.argoproj.io"
assert_contains "kind: Deployment"
assert_contains "app.kubernetes.io/component: rollouts-controller"
assert_contains "kind: ServiceAccount"
assert_contains "kind: ClusterRole"
assert_contains "kind: ClusterRoleBinding"
assert_contains "replicas: 2"
assert_contains "quay.io/argoproj/argo-rollouts:${ARGO_ROLLOUTS_VERSION}"

if grep -Eq '^kind: (Rollout|ServiceMonitor)$' "${rendered_manifest}"; then
  echo "controller chart rendered an application Rollout or ServiceMonitor" >&2
  exit 1
fi
if grep -Fq 'app.kubernetes.io/component: rollouts-dashboard' "${rendered_manifest}"; then
  echo "disabled Argo Rollouts dashboard rendered unexpectedly" >&2
  exit 1
fi
if grep -Fq 'app.kubernetes.io/component: rollouts-metrics' "${rendered_manifest}"; then
  echo "disabled controller metrics service rendered unexpectedly" >&2
  exit 1
fi

echo "Verified Argo Rollouts chart ${actual_chart_version} with appVersion ${actual_app_version}."
echo "Verified Istio-only provider RBAC without unrelated traffic-provider permissions."
echo "Verified routed default/experimental Canary, Blue-Green, analysis policies, and Experiment CRD contracts."
echo "Argo Rollouts controller rendering validation passed."
