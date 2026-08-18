#!/usr/bin/env bash

set -euo pipefail

repository_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "${repository_root}"

failures=0

pass() {
  printf 'PASS: %s\n' "$1"
}

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  failures=$((failures + 1))
}

required_files=(
  README.md
  LICENSE
  Makefile
  .gitignore
  .editorconfig
  .env.example
  docs/architecture/overview.md
  docs/architecture/principles.md
  docs/roadmap.md
  docs/decisions/README.md
  docs/decisions/0000-template.md
  .github/pull_request_template.md
  .github/ISSUE_TEMPLATE/implementation-task.md
)

required_directories=(
  apps
  platform
  deploy
  gitops
  infra
  tests
  load-tests
  scripts
  docs
  .github
)

for required_file in "${required_files[@]}"; do
  if [[ -f "${required_file}" ]]; then
    pass "required file exists: ${required_file}"
  else
    fail "required file is missing: ${required_file}"
  fi
done

for required_directory in "${required_directories[@]}"; do
  if [[ -d "${required_directory}" ]]; then
    pass "required directory exists: ${required_directory}/"
  else
    fail "required directory is missing: ${required_directory}/"
  fi
done

if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  pass "repository is a Git work tree"
  printf 'INFO: Git status\n'
  git status --short --branch
else
  fail "repository is not a Git work tree"
fi

forbidden_tracked=()
while IFS= read -r tracked_file; do
  base_name="${tracked_file##*/}"
  case "${tracked_file}" in
    .env.example)
      ;;
    .env|*/.env|.env.*|*/.env.*|*.pem|*.key|kubeconfig|*/kubeconfig|kubeconfig.*|*/kubeconfig.*|*.tfstate|*.tfstate.*|*.tfplan|*/.terraform/*)
      forbidden_tracked+=("${tracked_file}")
      ;;
    */secrets.yaml|*/secrets.yml|secrets.yaml|secrets.yml)
      forbidden_tracked+=("${tracked_file}")
      ;;
    *)
      if [[ "${base_name}" == "credentials.json" ]]; then
        forbidden_tracked+=("${tracked_file}")
      fi
      ;;
  esac
done < <(git ls-files)

if ((${#forbidden_tracked[@]} == 0)); then
  pass "no obvious secret, kubeconfig, or Terraform state files are tracked"
else
  fail "forbidden sensitive or state files are tracked"
  printf '  %s\n' "${forbidden_tracked[@]}" >&2
fi

if ((failures > 0)); then
  printf 'Repository validation failed with %d error(s).\n' "${failures}" >&2
  exit 1
fi

printf 'Repository validation passed.\n'
