#!/usr/bin/env bash

set -euo pipefail

readonly ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
readonly PLATFORM_DIR="${ROOT_DIR}/platform/argo-rollouts"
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

assert_contains() {
  local expected="$1"
  if ! grep -Fq -- "${expected}" "${rendered_manifest}"; then
    echo "expected controller render to contain: ${expected}" >&2
    exit 1
  fi
}

assert_contains "kind: CustomResourceDefinition"
assert_contains "name: rollouts.argoproj.io"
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
echo "Argo Rollouts controller rendering validation passed."
