.DEFAULT_GOAL := help

.PHONY: help status validate ci-local format test clean demo-api-run demo-api-metrics demo-api-format demo-api-test demo-api-vet demo-api-check demo-api-image-build demo-api-image-inspect demo-api-container-run demo-api-container-check demo-api-chart-lint demo-api-chart-render demo-api-chart-check argo-rollouts-analysis-check argo-rollouts-controller-render argo-rollouts-controller-check istio-platform-render istio-platform-check argocd-platform-render argocd-platform-check gitops-check observability-platform-render observability-platform-check otel-platform-check loki-platform-check tempo-platform-check telemetry-check feature-flags-check flagd-platform-check feature-flags-local-test promql-check supply-chain-check supply-chain-local kyverno-platform-check

DEMO_API_IMAGE ?= progressive-demo-api:local
IMAGE_REVISION ?= $(shell git rev-parse --verify HEAD 2>/dev/null || printf unknown)

help: ## List available foundation commands
	@awk 'BEGIN {FS = ":.*## "; printf "Progressive Delivery Platform targets:\n\n"} /^[a-zA-Z_-]+:.*## / {printf "  %-28s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

status: ## Show repository and implementation status
	@echo "Foundation: IMPLEMENTED (repository validation available)"
	@echo "Demo API: IMPLEMENTED (local validation available)"
	@echo "Application metrics contract: IMPLEMENTED (local validation available)"
	@echo "Container build and local runtime: VALIDATED (local Docker runtime)"
	@echo "CI quality gates: IMPLEMENTED (hosted CI validation pending)"
	@echo "Helm application packaging: IMPLEMENTED (local Helm validation)"
	@echo "Argo Rollouts foundation: IMPLEMENTED (offline render validation)"
	@echo "Canary delivery: IMPLEMENTED (offline structural validation)"
	@echo "Automated analysis: IMPLEMENTED (static policy/CRD validation)"
	@echo "Blue-Green delivery: IMPLEMENTED (offline strategy validation)"
	@echo "Rollout experiments: IMPLEMENTED (offline lifecycle validation)"
	@echo "Istio traffic management: IMPLEMENTED (offline routing validation)"
	@echo "GitOps and Argo CD: IMPLEMENTED (offline reconciliation contract)"
	@echo "Prometheus and Grafana platform: IMPLEMENTED (static validation; runtime pending)"
	@echo "Logging and OpenTelemetry: IMPLEMENTED (static/local validation; runtime pending)"
	@echo "Feature Flag Platform: IMPLEMENTED (static/local validation; cluster runtime pending)"
	@echo "Software Supply Chain Security: IMPLEMENTED (local/static validation; hosted signing and admission pending)"
	@echo "Remaining platform capabilities: PLANNED"
	@echo "Cluster integrations: PLANNED (not runtime validated)"
	@git status --short --branch

validate: ## Run cluster-independent repository validation
	@./scripts/validation/validate-repository.sh

ci-local: ## Run locally supported CI gates (excludes the hosted race gate)
	@$(MAKE) validate
	@git diff --check
	@./scripts/validation/validate-demo-api.sh
	@$(MAKE) demo-api-chart-check
	@$(MAKE) argo-rollouts-analysis-check
	@$(MAKE) gitops-check
	@$(MAKE) telemetry-check
	@$(MAKE) feature-flags-check
	@$(MAKE) flagd-platform-check
	@$(MAKE) supply-chain-check
	@$(MAKE) kyverno-platform-check
	@python3 scripts/validation/validate-dashboard-json.py platform/observability/grafana/dashboards/progressive-delivery.json
	@$(MAKE) demo-api-container-check

format: demo-api-format ## Format implemented source code

test: demo-api-test ## Run implemented test suites

clean: ## Report cleanup support status
	@echo "No generated build artifacts are managed at Foundation Stage; nothing to clean."

demo-api-run: ## Run the Demo API locally
	@cd apps/demo-api && go run ./cmd/server

demo-api-metrics: ## Scrape metrics from a locally running Demo API
	@curl --fail --silent --show-error http://localhost:8080/metrics

demo-api-format: ## Format Demo API Go source
	@cd apps/demo-api && gofmt -w $$(find . -type f -name '*.go')

demo-api-test: ## Run Demo API unit tests
	@cd apps/demo-api && go test ./...

demo-api-vet: ## Run Go static analysis for the Demo API
	@cd apps/demo-api && go vet ./...

demo-api-check: ## Run formatting, module, test, and vet checks
	@./scripts/validation/validate-demo-api.sh

demo-api-image-build: ## Build the local Demo API container image
	@docker build --build-arg IMAGE_REVISION=$(IMAGE_REVISION) --tag $(DEMO_API_IMAGE) apps/demo-api

demo-api-image-inspect: ## Inspect the local Demo API container image
	@docker image inspect $(DEMO_API_IMAGE)

demo-api-container-run: ## Run the Demo API container on localhost:8080
	@docker run --rm --read-only --publish 8080:8080 \
		--env APP_VERSION=v1 --env RELEASE_ID=local-container \
		--env ERROR_RATE=0 --env LATENCY_MS=0 $(DEMO_API_IMAGE)

demo-api-container-check: ## Build and validate the Demo API container locally
	@DEMO_API_IMAGE=$(DEMO_API_IMAGE) ./scripts/validation/validate-demo-container.sh

demo-api-chart-lint: ## Lint the Demo API Helm chart
	@helm lint deploy/helm/demo-api

demo-api-chart-render: ## Render the Demo API Helm chart with default values
	@helm template demo-api deploy/helm/demo-api

demo-api-chart-check: ## Validate the Demo API chart and rendered contract
	@./scripts/validation/validate-demo-chart.sh

argo-rollouts-analysis-check: ## Validate the shared automated-analysis policy
	@./scripts/validation/validate-analysis-policy.sh

argo-rollouts-controller-render: ## Render the pinned Argo Rollouts controller chart
	@./scripts/validation/validate-argo-rollouts-controller.sh --render

argo-rollouts-controller-check: ## Validate the pinned Argo Rollouts controller contract
	@./scripts/validation/validate-argo-rollouts-controller.sh

istio-platform-render: ## Render the pinned Istio base and control-plane charts
	@./scripts/validation/validate-istio-platform.sh --render

istio-platform-check: ## Validate the network-fetched pinned Istio platform contract
	@./scripts/validation/validate-istio-platform.sh

argocd-platform-render: ## Render the pinned Argo CD control-plane chart
	@./scripts/validation/validate-argocd-platform.sh --render

argocd-platform-check: ## Validate the network-fetched pinned Argo CD platform contract
	@./scripts/validation/validate-argocd-platform.sh

gitops-check: ## Validate local GitOps desired state and environment renders
	@./scripts/validation/validate-gitops.sh

observability-platform-render: ## Render the network-fetched pinned observability platform
	@./scripts/validation/validate-observability-platform.sh --render

observability-platform-check: ## Validate the pinned Prometheus and Grafana platform contract
	@./scripts/validation/validate-observability-platform.sh

otel-platform-check: ## Render and validate Collector agent and gateway contracts
	@./scripts/validation/validate-otel-platform.sh

loki-platform-check: ## Render and validate the Loki backend contract
	@./scripts/validation/validate-loki-platform.sh

tempo-platform-check: ## Render and validate the Tempo backend contract
	@./scripts/validation/validate-tempo-platform.sh

telemetry-check: ## Validate logs, traces, backends, and Grafana correlation
	@./scripts/validation/validate-telemetry.sh

feature-flags-check: ## Validate environment flag definitions and metadata
	@./scripts/validation/validate-feature-flags.sh

flagd-platform-check: ## Render and validate the environment-isolated flagd platform
	@./scripts/validation/validate-flagd-platform.sh

feature-flags-local-test: ## Run the networked pinned flagd integration test
	@./scripts/validation/test-feature-flags-local.sh

promql-check: ## Parse release-analysis PromQL with the pinned Prometheus container
	@./scripts/validation/validate-promql.sh

supply-chain-check: ## Validate release, artifact trust, digest, and policy contracts
	@./scripts/validation/validate-supply-chain.sh

supply-chain-local: ## Build and scan the actual local image with pinned tools
	@./scripts/validation/test-supply-chain-local.sh

kyverno-platform-check: ## Render pinned Kyverno and validate narrow image admission policy
	@./scripts/validation/validate-kyverno-platform.sh
