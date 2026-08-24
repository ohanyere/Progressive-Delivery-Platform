# CI quality gates

Stage 4 defines the checks a commit must pass before it can be considered for
release work. The workflow validates source and a disposable production image;
it neither publishes an artifact nor deploys anything.

## Workflow contract

`.github/workflows/ci.yml` runs for pull requests, pushes to `main`, and manual
`workflow_dispatch` requests. It has seven jobs:

```text
Commit / Pull Request
        |
        v
Repository Validation
        |---------------|---------------|---------------|---------------|
        v               v               v               v               v
Demo API Quality  Helm Validation  Rollouts Platform  Istio Platform  Argo CD/GitOps
        |-- formatting                |-- lint and schema
        |-- module verification       |-- representative renders
        |-- tests                     |-- tag and digest images
        |-- vet                       `-- stage-boundary checks
        `-- race detector
        |
        v
Container Validation
        |-- build production image
        `-- application/runtime scenarios
        |
        v
      CI PASS
```

`CI PASS` does not mean the application was deployed. It means only that the
commit satisfies the current build and quality contract and is acceptable to
become a release artifact. Packaging, publishing, and deployment are separate
future stages.

The dependency chain avoids spending container-runner time when repository or
Go correctness has already failed. Every command is a required gate: the
workflow has no `continue-on-error` or failure-masking fallback.

### Repository validation

The first job calls `make validate` so repository invariants remain owned by
the repository rather than copied into workflow YAML. `git diff --check` adds a
read-only whitespace-error gate.

### Demo API quality

The quality job reads Go 1.25 from `apps/demo-api/go.mod` through the official
setup action and keys its supported module/build cache from `go.sum`. Commands
run in `apps/demo-api` and require:

- no output from `gofmt -l cmd internal`;
- `go mod verify`;
- `go test ./...`;
- `go vet ./...`;
- `CGO_ENABLED=1 go test -race ./...`.

The normal tests and race tests are deliberately separate. The local WSL
environment has CGO disabled and no GCC, so the race gate is defined but has
not passed locally. It remains pending until the workflow executes on a hosted
Linux runner.

### Container validation

After both earlier jobs pass, `make demo-api-container-check` builds the Stage 3
Dockerfile and runs the existing portable runtime suite. It checks healthy,
forced-failure, latency, invalid-configuration, metrics, scrape-exclusion,
non-root, read-only, resource-constrained, and graceful-shutdown behavior. The
image exists only in that job's local Docker daemon and is never pushed.

### Helm chart validation

After repository validation, an independent job installs the pinned Helm 3
version and calls `make demo-api-chart-check`. It lints and renders the
application package, verifies its values schema, default and experiment-enabled
Canary plus Blue-Green strategies, Service/selector relationships, experiment
lifecycle/weight contract, VirtualService wiring, and resource boundary, and
does not contact Kubernetes or
publish the chart.

### Argo Rollouts platform

Another independent job loads the centralized version pins, downloads the exact
official Argo Rollouts chart, validates the shared analysis policy, verifies
chart/application metadata, renders controller RBAC and CRDs, and validates both
Rollout strategies, both central ClusterAnalysisTemplates, and the Experiment
schema contract against pinned CRDs. It requires network
access to the official chart repository but no cluster, credentials, or write
permissions.

### Istio platform

The Stage 11 job fetches the exact official Istio `base` and `istiod` charts,
verifies their `1.30.3` chart/application versions, renders the committed values,
checks the required networking CRDs and control-plane boundary, and validates
the application VirtualService against the pinned `networking.istio.io/v1`
schema. It uses no credentials and never contacts Kubernetes.

### Argo CD and GitOps platform

The Stage 12 job validates the local AppProject, focused ApplicationSet,
environment values/renders, automated sync policy, source/destination boundaries,
and narrow Rollout-owned field exclusions. It then fetches official Argo CD
chart `10.4.0`, verifies appVersion `v3.5.1`, renders the minimal control plane,
checks its CRDs/exposure boundary, and validates Project, ApplicationSet, and
generated Application objects against the pinned schemas. The placeholder
repository is deliberately unreachable. No credentials, cluster access, sync,
or repository write occurs.

## Workflow controls

- Global permissions are limited to `contents: read`; no secrets are required.
- Concurrency is scoped to the workflow plus pull-request number or full Git
  ref. A newer run cancels an obsolete run for the same PR or ref without
  cancelling unrelated work.
- Repository validation has a 5-minute timeout, chart validation has 10 minutes,
  and Go, container, and controller-dependency jobs each have 15 minutes. These
  bounds allow downloads and uncached builds without permitting an indefinite
  hang.
- Official actions are pinned to immutable release commit SHAs. Broader action
  dependency policy and automated pin maintenance belong to the later
  supply-chain-security stage.
- Go module and build caching uses the supported `setup-go` cache. No registry
  or registry-backed Docker cache is configured.

## Failure and mutation semantics

CI reports failures without repairing or committing the worktree. It does not
run formatters in write mode, edit module files, generate source, push commits,
publish releases, authenticate to a registry, or use deployment credentials.
A failure must be fixed in a new source commit and checked again.

CI still excludes image or chart publishing, vulnerability scanning, SBOMs,
signing, provenance, cluster access, repository mutation, Argo CD sync, and
deployment. Those remain separately staged roadmap work.

## Local and hosted evidence

Run the largest practical local equivalent from the repository root:

```bash
make ci-local
```

This performs repository validation, whitespace checks, formatting, module
verification, ordinary tests, vet, Helm chart and GitOps environment validation,
and the complete Docker runtime suite. Helm is an explicit local prerequisite from Stage 5
onward. The aggregate explicitly excludes the race detector because this
workstation lacks the local CGO/GCC prerequisites.

The networked Rollouts, Istio, and Argo CD dependency checks remain explicit
separate commands: `make argo-rollouts-controller-check`, `make
istio-platform-check`, and `make argocd-platform-check`. This avoids hidden
downloads in `ci-local`.

Local parsing and command execution can validate most of the workflow contract,
but only GitHub can validate event handling, action execution, cache behavior,
and the hosted race gate. Until a remote exists and a run passes, Stage 4 is
`IMPLEMENTED`; it is not `HOSTED CI VALIDATED`.
