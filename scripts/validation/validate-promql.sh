#!/usr/bin/env bash

set -euo pipefail

readonly ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
readonly VERSION_FILE="${ROOT_DIR}/platform/observability/version.env"
readonly PRODUCTION="${ROOT_DIR}/platform/argo-rollouts/analysis/standard-production.yaml"
readonly COMPARISON="${ROOT_DIR}/platform/argo-rollouts/analysis/standard-comparison.yaml"

# shellcheck disable=SC1090
source "${VERSION_FILE}"

for command in docker mktemp python3; do
  command -v "${command}" >/dev/null 2>&1 || { echo "required command not found: ${command}" >&2; exit 1; }
done
python3 -c 'import yaml' >/dev/null 2>&1 || { echo "required Python module not found: yaml" >&2; exit 1; }
docker info >/dev/null 2>&1 || { echo "Docker daemon is required for pinned promtool validation" >&2; exit 1; }

temporary_dir="$(mktemp -d)"
trap 'rm -rf "${temporary_dir}"' EXIT INT TERM
rules_file="${temporary_dir}/analysis-queries.yaml"

python3 - "${PRODUCTION}" "${COMPARISON}" "${rules_file}" <<'PY'
import sys
import yaml

groups = []
for source in sys.argv[1:3]:
    with open(source, encoding="utf-8") as stream:
        policy = yaml.safe_load(stream)
    rules = []
    for metric in policy["spec"]["metrics"]:
        query = metric["provider"]["prometheus"]["query"]
        replacements = {
            "{{ args.namespace }}": "demo-api-production",
            "{{ args.application-name }}": "progressive-demo-api",
            "{{ args.candidate-hash }}": "testcandidate",
            "{{ args.baseline-hash }}": "testbaseline",
        }
        for placeholder, value in replacements.items():
            query = query.replace(placeholder, value)
        rules.append({"record": f"stage13:{policy['metadata']['name']}:{metric['name']}", "expr": query})
    groups.append({"name": policy["metadata"]["name"], "rules": rules})
with open(sys.argv[3], "w", encoding="utf-8") as stream:
    yaml.safe_dump({"groups": groups}, stream, sort_keys=False)
PY

docker run --rm --entrypoint /bin/promtool "${PROMETHEUS_IMAGE}" --version
docker run --rm --entrypoint /bin/promtool \
  --volume "${rules_file}:/work/analysis-queries.yaml:ro" \
  "${PROMETHEUS_IMAGE}" check rules /work/analysis-queries.yaml

echo "PromQL parser validation passed with ${PROMETHEUS_IMAGE}."
