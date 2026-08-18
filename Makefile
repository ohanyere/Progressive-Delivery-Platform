.DEFAULT_GOAL := help

.PHONY: help status validate format test clean

help: ## List available foundation commands
	@awk 'BEGIN {FS = ":.*## "; printf "Progressive Delivery Platform targets:\n\n"} /^[a-zA-Z_-]+:.*## / {printf "  %-12s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

status: ## Show repository and implementation status
	@echo "Foundation: IMPLEMENTED (repository validation available)"
	@echo "Platform capabilities: PLANNED"
	@echo "Cluster integrations: PLANNED (not runtime validated)"
	@git status --short --branch

validate: ## Run cluster-independent repository validation
	@./scripts/validation/validate-repository.sh

format: ## Report formatting support status
	@echo "No source formatters are configured at Foundation Stage." >&2
	@echo "Add formatter commands with the component that owns them." >&2
	@exit 2

test: ## Report test-suite support status
	@echo "No application or platform test suites exist at Foundation Stage." >&2
	@echo "Run 'make validate' for the available repository checks." >&2
	@exit 2

clean: ## Report cleanup support status
	@echo "No generated build artifacts are managed at Foundation Stage; nothing to clean."
