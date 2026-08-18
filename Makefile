.DEFAULT_GOAL := help

.PHONY: help status validate format test clean demo-api-run demo-api-metrics demo-api-format demo-api-test demo-api-vet demo-api-check

help: ## List available foundation commands
	@awk 'BEGIN {FS = ":.*## "; printf "Progressive Delivery Platform targets:\n\n"} /^[a-zA-Z_-]+:.*## / {printf "  %-12s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

status: ## Show repository and implementation status
	@echo "Foundation: IMPLEMENTED (repository validation available)"
	@echo "Demo API: IMPLEMENTED (local validation available)"
	@echo "Application metrics contract: IMPLEMENTED (local validation available)"
	@echo "Remaining platform capabilities: PLANNED"
	@echo "Cluster integrations: PLANNED (not runtime validated)"
	@git status --short --branch

validate: ## Run cluster-independent repository validation
	@./scripts/validation/validate-repository.sh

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

demo-api-check: demo-api-test demo-api-vet ## Run all Demo API checks
	@unformatted="$$(cd apps/demo-api && gofmt -l $$(find . -type f -name '*.go'))"; \
	if [ -n "$$unformatted" ]; then \
		echo "Demo API files require gofmt:" >&2; \
		echo "$$unformatted" >&2; \
		exit 1; \
	fi
