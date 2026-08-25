#!/usr/bin/env bash

set -euo pipefail

readonly ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "${ROOT_DIR}/platform/supply-chain/version.env"
readonly IMAGE="progressive-demo-api:supply-chain-test"

for command in docker git mktemp python3; do
  command -v "${command}" >/dev/null 2>&1 || { echo "required command not found: ${command}" >&2; exit 1; }
done

temporary_dir="$(mktemp -d)"
trap 'rm -rf "${temporary_dir}"' EXIT INT TERM
chmod 0777 "${temporary_dir}"

revision="$(git -C "${ROOT_DIR}" rev-parse HEAD)"
docker build --build-arg "IMAGE_REVISION=${revision}" --tag "${IMAGE}" "${ROOT_DIR}/apps/demo-api"
image_id="$(docker image inspect --format '{{.Id}}' "${IMAGE}")"
[[ "${image_id}" == sha256:* ]]

docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
  -v "${temporary_dir}:/work" "anchore/syft:${SYFT_VERSION}" \
  "${IMAGE}" -o spdx-json=/work/demo-api.spdx.json

docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
  -v "${temporary_dir}:/work" "aquasec/trivy:${TRIVY_VERSION#v}" image \
  --format json --output /work/trivy.json --severity HIGH,CRITICAL \
  --ignore-unfixed --exit-code 1 "${IMAGE}"

docker run --rm "ghcr.io/sigstore/cosign/cosign:${COSIGN_VERSION}" version >/dev/null

python3 - "${temporary_dir}/demo-api.spdx.json" "${temporary_dir}/trivy.json" <<'PY'
import json
import pathlib
import sys

sbom = json.loads(pathlib.Path(sys.argv[1]).read_text())
report = json.loads(pathlib.Path(sys.argv[2]).read_text())
assert sbom["spdxVersion"].startswith("SPDX-2.")
assert sbom.get("packages"), "SBOM contains no discovered packages"
assert report.get("SchemaVersion", 0) >= 2
PY

echo "Local image ID: ${image_id}"
echo "Local image SBOM generation, vulnerability gate, and tool checks passed."
