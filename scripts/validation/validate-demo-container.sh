#!/usr/bin/env bash

set -euo pipefail

readonly IMAGE_NAME="${DEMO_API_IMAGE:-progressive-demo-api:local}"
readonly ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
readonly CONTAINER_PREFIX="progressive-demo-api-check-$$"

active_containers=()

cleanup() {
  local container
  for container in "${active_containers[@]}"; do
    docker rm --force "${container}" >/dev/null 2>&1 || true
  done
}
trap cleanup EXIT INT TERM

require_command() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "required command not found: $1" >&2
    exit 1
  fi
}

start_container() {
  local name="$1"
  shift
  docker run --detach --name "${name}" --publish 127.0.0.1::8080 "$@" "${IMAGE_NAME}" >/dev/null
  active_containers+=("${name}")
}

container_port() {
  docker port "$1" 8080/tcp | awk -F: 'NR == 1 {print $NF}'
}

wait_ready() {
  local name="$1"
  local port="$2"
  local attempt
  for attempt in $(seq 1 50); do
    if curl --fail --silent "http://127.0.0.1:${port}/readyz" >/dev/null; then
      return 0
    fi
    if [ "$(docker inspect --format '{{.State.Running}}' "${name}")" != "true" ]; then
      echo "container ${name} exited before becoming ready" >&2
      docker logs "${name}" >&2
      return 1
    fi
    sleep 0.1
  done
  echo "container ${name} did not become ready" >&2
  docker logs "${name}" >&2
  return 1
}

assert_status() {
  local expected="$1"
  local url="$2"
  local actual
  actual="$(curl --silent --output /dev/null --write-out '%{http_code}' "${url}")"
  if [ "${actual}" != "${expected}" ]; then
    echo "expected HTTP ${expected} from ${url}, got ${actual}" >&2
    return 1
  fi
}

metric_value() {
  local metrics="$1"
  local pattern="$2"
  awk -v pattern="${pattern}" '$0 ~ pattern {sum += $NF; found = 1} END {if (!found) exit 1; print sum + 0}' <<<"${metrics}"
}

remove_container() {
  local name="$1"
  docker rm --force "${name}" >/dev/null
}

require_command docker
require_command curl
require_command awk

docker info >/dev/null

revision="$(git -C "${ROOT_DIR}" rev-parse --verify HEAD 2>/dev/null || printf unknown)"
echo "Building ${IMAGE_NAME} at revision ${revision}"
docker build \
  --build-arg "IMAGE_REVISION=${revision}" \
  --tag "${IMAGE_NAME}" \
  "${ROOT_DIR}/apps/demo-api"

configured_user="$(docker image inspect --format '{{.Config.User}}' "${IMAGE_NAME}")"
if [ -z "${configured_user}" ] || [ "${configured_user}" = "0" ] || [ "${configured_user}" = "root" ]; then
  echo "image is not configured with a non-root user: ${configured_user:-<empty>}" >&2
  exit 1
fi
echo "Verified configured non-root user: ${configured_user}"

healthy_name="${CONTAINER_PREFIX}-healthy"
start_container "${healthy_name}" \
  --read-only --memory 64m --cpus 0.50 \
  --env APP_VERSION=v1-container \
  --env RELEASE_ID=healthy-container \
  --env ERROR_RATE=0 \
  --env LATENCY_MS=0
healthy_port="$(container_port "${healthy_name}")"
wait_ready "${healthy_name}" "${healthy_port}"

for endpoint in / /healthz /readyz /version /api/demo /metrics; do
  assert_status 200 "http://127.0.0.1:${healthy_port}${endpoint}"
done
version_response="$(curl --fail --silent "http://127.0.0.1:${healthy_port}/version")"
grep -q '"version":"v1-container"' <<<"${version_response}"
grep -q '"releaseId":"healthy-container"' <<<"${version_response}"
healthy_metrics="$(curl --fail --silent "http://127.0.0.1:${healthy_port}/metrics")"
for family in \
  progressive_demo_api_build_info \
  progressive_demo_api_http_requests_total \
  progressive_demo_api_http_request_duration_seconds \
  progressive_demo_api_http_requests_in_flight \
  progressive_demo_api_simulated_failures_total \
  progressive_demo_api_feature_flag_evaluations_total; do
  grep -q "${family}" <<<"${healthy_metrics}"
done
if grep -Eq 'targeting|user|request_id|trace_id' <<<"$(grep '^progressive_demo_api_feature_flag_evaluations_total' <<<"${healthy_metrics}")"; then
  echo "feature evaluation metrics contain a forbidden high-cardinality label" >&2
  exit 1
fi

counter_pattern='^progressive_demo_api_http_requests_total[{].*route="/api/demo".*status_code="200"'
counter_before="$(metric_value "${healthy_metrics}" "${counter_pattern}")"
for _ in 1 2 3; do
  curl --fail --silent "http://127.0.0.1:${healthy_port}/metrics" >/dev/null
done
metrics_after_scrapes="$(curl --fail --silent "http://127.0.0.1:${healthy_port}/metrics")"
counter_after="$(metric_value "${metrics_after_scrapes}" "${counter_pattern}")"
if [ "${counter_before}" != "${counter_after}" ]; then
  echo "/metrics scrapes changed the application request counter" >&2
  exit 1
fi
echo "Verified healthy endpoints, release identity, metrics, read-only filesystem, resource limits, and scrape self-exclusion"

docker stop --time 12 "${healthy_name}" >/dev/null
if [ "$(docker inspect --format '{{.State.ExitCode}}' "${healthy_name}")" != "0" ]; then
  echo "healthy container did not exit cleanly" >&2
  docker logs "${healthy_name}" >&2
  exit 1
fi
healthy_logs="$(docker logs "${healthy_name}" 2>&1)"
grep -q 'shutdown started' <<<"${healthy_logs}"
grep -q 'shutdown completed' <<<"${healthy_logs}"
remove_container "${healthy_name}"
echo "Verified SIGTERM graceful shutdown"

failure_name="${CONTAINER_PREFIX}-failure"
start_container "${failure_name}" \
  --env APP_VERSION=v2-broken \
  --env RELEASE_ID=failure-container \
  --env ERROR_RATE=1 \
  --env LATENCY_MS=0
failure_port="$(container_port "${failure_name}")"
wait_ready "${failure_name}" "${failure_port}"
assert_status 500 "http://127.0.0.1:${failure_port}/api/demo"
for endpoint in /healthz /readyz /version /metrics; do
  assert_status 200 "http://127.0.0.1:${failure_port}${endpoint}"
done
failure_metrics="$(curl --fail --silent "http://127.0.0.1:${failure_port}/metrics")"
metric_value "${failure_metrics}" '^progressive_demo_api_http_requests_total[{].*route="/api/demo".*status_code="500"' | grep -Eq '^[1-9][0-9]*$'
metric_value "${failure_metrics}" '^progressive_demo_api_simulated_failures_total ' | grep -Eq '^[1-9][0-9]*$'
remove_container "${failure_name}"
echo "Verified controlled failure and 500 metrics"

slow_name="${CONTAINER_PREFIX}-slow"
start_container "${slow_name}" \
  --env APP_VERSION=v3-slow \
  --env RELEASE_ID=slow-container \
  --env ERROR_RATE=0 \
  --env LATENCY_MS=300
slow_port="$(container_port "${slow_name}")"
wait_ready "${slow_name}" "${slow_port}"
demo_time="$(curl --fail --silent --output /dev/null --write-out '%{time_total}' "http://127.0.0.1:${slow_port}/api/demo")"
health_time="$(curl --fail --silent --output /dev/null --write-out '%{time_total}' "http://127.0.0.1:${slow_port}/healthz")"
awk -v elapsed="${demo_time}" 'BEGIN {exit !(elapsed >= 0.20)}'
awk -v elapsed="${health_time}" 'BEGIN {exit !(elapsed < 0.20)}'
slow_metrics="$(curl --fail --silent "http://127.0.0.1:${slow_port}/metrics")"
metric_value "${slow_metrics}" '^progressive_demo_api_http_request_duration_seconds_bucket[{].*route="/api/demo".*le="0.5"' | grep -Eq '^[1-9][0-9]*$'
remove_container "${slow_name}"
echo "Verified configured latency (${demo_time}s), fast management endpoint (${health_time}s), and histogram observation"

invalid_name="${CONTAINER_PREFIX}-invalid"
set +e
docker run --name "${invalid_name}" --env ERROR_RATE=2 "${IMAGE_NAME}" >/dev/null 2>&1
invalid_exit=$?
set -e
active_containers+=("${invalid_name}")
if [ "${invalid_exit}" -eq 0 ]; then
  echo "invalid configuration unexpectedly exited successfully" >&2
  exit 1
fi
invalid_logs="$(docker logs "${invalid_name}" 2>&1)"
grep -q 'ERROR_RATE must be between 0 and 1' <<<"${invalid_logs}"
remove_container "${invalid_name}"
echo "Verified invalid configuration exits non-zero with an understandable error"

echo "Container runtime validation passed"
