#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
source "$root/platform/feature-flags/version.env"
work=$(mktemp -d)
container="stage15-flagd-integration"
cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; rm -rf "$work"; }
trap cleanup EXIT
python3 - "$root/platform/feature-flags/definitions/production.yaml" "$work/flags.flagd.json" <<'PY'
import json, sys, yaml
with open(sys.argv[1], encoding="utf-8") as source:
    values = yaml.safe_load(source)
with open(sys.argv[2], "w", encoding="utf-8") as target:
    json.dump({"$schema": "https://flagd.dev/schema/v0/flags.json", "flags": values["flags"]}, target)
PY
chmod 755 "$work"
chmod 644 "$work/flags.flagd.json"
docker run --detach --rm --name "$container" --publish 127.0.0.1:8013:8013 --publish 127.0.0.1:8014:8014 \
  --volume "$work:/etc/flagd:ro" "ghcr.io/open-feature/flagd:$FLAGD_VERSION" start --uri file:/etc/flagd/flags.flagd.json >/dev/null
for _ in $(seq 1 30); do
  if curl --fail --silent http://127.0.0.1:8014/readyz >/dev/null; then break; fi
  sleep 1
done
curl --fail --silent http://127.0.0.1:8014/readyz >/dev/null
cd "$root/apps/demo-api"
FLAGD_INTEGRATION=1 FLAGD_DEFINITION_PATH="$work/flags.flagd.json" FLAGD_HOST=127.0.0.1 FLAGD_PORT=8013 FLAGD_TLS=false go test ./internal/features -run TestFlagdIntegration -count=1
