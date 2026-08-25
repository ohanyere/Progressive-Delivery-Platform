#!/usr/bin/env bash

set -euo pipefail

readonly ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

for command in python3; do
  command -v "${command}" >/dev/null 2>&1 || { echo "required command not found: ${command}" >&2; exit 1; }
done
python3 -c 'import yaml' >/dev/null 2>&1 || { echo "required Python module not found: yaml" >&2; exit 1; }

python3 "${ROOT_DIR}/scripts/validation/validate-supply-chain.py"

