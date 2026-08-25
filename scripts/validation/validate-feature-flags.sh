#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
python3 "$root/scripts/validation/validate-feature-flags.py" "$root/platform/feature-flags/definitions"
! rg -i 'password|api[_-]?key|token|secret' "$root/platform/feature-flags/definitions"
printf 'Feature flag definitions and lifecycle metadata validated\n'
