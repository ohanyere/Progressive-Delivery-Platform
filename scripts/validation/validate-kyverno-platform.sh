#!/usr/bin/env bash

set -euo pipefail

readonly ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
readonly PLATFORM_DIR="${ROOT_DIR}/platform/kyverno"
source "${PLATFORM_DIR}/version.env"

for command in docker helm mktemp python3; do
  command -v "${command}" >/dev/null 2>&1 || { echo "required command not found: ${command}" >&2; exit 1; }
done
python3 -c 'import yaml' >/dev/null 2>&1 || { echo "required Python module not found: yaml" >&2; exit 1; }

temporary_dir="$(mktemp -d)"
trap 'rm -rf "${temporary_dir}"' EXIT INT TERM

helm repo add kyverno https://kyverno.github.io/kyverno/ >/dev/null 2>&1 || true
helm repo update kyverno >/dev/null
chart_line="$(helm search repo kyverno/kyverno --version "${KYVERNO_HELM_CHART_VERSION}" | tail -n +2 | head -1)"
grep -Eq "kyverno/kyverno[[:space:]]+${KYVERNO_HELM_CHART_VERSION}[[:space:]]+v?${KYVERNO_VERSION#v}" <<<"${chart_line}"

helm template kyverno kyverno/kyverno \
  --version "${KYVERNO_HELM_CHART_VERSION}" \
  --namespace "${KYVERNO_NAMESPACE}" \
  --include-crds \
  --values "${PLATFORM_DIR}/values.yaml" >"${temporary_dir}/rendered.yaml"

python3 - "${temporary_dir}/rendered.yaml" "${PLATFORM_DIR}/policies/verify-demo-api.yaml" <<'PY'
import pathlib
import sys
import yaml

rendered = [x for x in yaml.safe_load_all(pathlib.Path(sys.argv[1]).read_text()) if x]
policy = yaml.safe_load(pathlib.Path(sys.argv[2]).read_text())
assert any(x.get("kind") == "CustomResourceDefinition" and x["metadata"]["name"] == "clusterpolicies.kyverno.io" for x in rendered)
deployments = [x for x in rendered if x.get("kind") == "Deployment"]
names = {x["metadata"]["name"] for x in deployments}
assert "kyverno-admission-controller" in names
assert "kyverno-reports-controller" in names
assert not any("background-controller" in name or "cleanup-controller" in name for name in names)
admission = next(x for x in deployments if x["metadata"]["name"] == "kyverno-admission-controller")
assert admission["spec"]["replicas"] == 2
assert policy["apiVersion"] == "kyverno.io/v1" and policy["kind"] == "ClusterPolicy"
assert [rule["name"] for rule in policy["spec"]["rules"]] == [
    "require-immutable-demo-api-digest", "verify-approved-keyless-signature"
]
PY

docker run --rm "ghcr.io/kyverno/kyverno-cli:${KYVERNO_VERSION}" version >/dev/null
echo "Kyverno ${KYVERNO_VERSION} chart ${KYVERNO_HELM_CHART_VERSION} and narrow policy contract passed."
