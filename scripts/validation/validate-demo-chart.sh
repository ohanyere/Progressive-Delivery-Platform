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

require_command helm
require_command awk
require_command grep
require_command mktemp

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

kinds="$(awk '$1 == "kind:" {print $2}' "${default_manifest}" | sort | tr '\n' ' ')"
if [[ "${kinds}" != "Rollout Service " ]]; then
  echo "expected exactly one Rollout and one Service, got: ${kinds}" >&2
  exit 1
fi

for forbidden_kind in \
  Deployment AnalysisTemplate Experiment VirtualService DestinationRule \
  ServiceMonitor HorizontalPodAutoscaler PodDisruptionBudget NetworkPolicy Ingress; do
  if grep -Eq "^kind: ${forbidden_kind}$" "${default_manifest}"; then
    echo "future-stage resource rendered unexpectedly: ${forbidden_kind}" >&2
    exit 1
  fi
done

assert_contains "${default_manifest}" 'apiVersion: argoproj.io/v1alpha1'
assert_contains "${default_manifest}" 'kind: Rollout'
assert_contains "${default_manifest}" 'strategy:'
assert_contains "${default_manifest}" 'canary:'
assert_contains "${default_manifest}" 'maxSurge: "25%"'
assert_contains "${default_manifest}" 'maxUnavailable: 0'

if grep -Eq '^[[:space:]]+(steps|trafficRouting|stableService|canaryService|analysis):' "${default_manifest}"; then
  echo "Stage 7 or later Rollout behavior rendered unexpectedly" >&2
  exit 1
fi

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
if grep -Fq 'demo-api:ignored@' "${digest_manifest}"; then
  echo "digest rendering incorrectly included the image tag" >&2
  exit 1
fi

selector_context="$(grep -A4 'selector:' "${default_manifest}")"
if grep -Eq 'app.kubernetes.io/version|releaseId|image:' <<<"${selector_context}"; then
  echo "Rollout or Service selector contains an unstable value" >&2
  exit 1
fi

assert_rejected error-rate --set application.errorRate=2
assert_rejected latency --set application.latencyMs=-100
assert_rejected pull-policy --set image.pullPolicy=Sometimes
assert_rejected replicas --set replicaCount=0
assert_rejected digest --set-string image.digest=sha256:not-a-digest
assert_rejected revision-history --set rollout.revisionHistoryLimit=0
assert_rejected progress-deadline --set rollout.progressDeadlineSeconds=0
assert_rejected max-surge --set-string rollout.maxSurge=101%

echo "Demo API Helm chart validation passed."
