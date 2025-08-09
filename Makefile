# Microservices Platform Makefile

# Default environment
ENV ?= dev

# Default region
REGION ?= us-west-2

# Default cluster name
CLUSTER_NAME ?= microservices-$(ENV)

# Colors for output
RED := \033[0;31m
GREEN := \033[0;32m
YELLOW := \033[0;33m
BLUE := \033[0;34m
NC := \033[0m # No Color

.PHONY: help
help: ## Show this help message
	@echo "$(BLUE)Microservices Platform - Available Commands$(NC)"
	@echo ""
	@awk 'BEGIN {FS = ":.*##"; printf "Usage: make \033[36m<target>\033[0m\n\nTargets:\n"} /^[a-zA-Z_-]+:.*?##/ { printf "  \033[36m%-20s\033[0m %s\n", $$1, $$2 }' $(MAKEFILE_LIST)

# Infrastructure Management
.PHONY: deploy-infra
deploy-infra: ## Deploy infrastructure (ENV=dev|staging|prod)
	@echo "$(BLUE)Deploying infrastructure for $(ENV) environment...$(NC)"
	cd infrastructure/terraform/environments/$(ENV) && \
	terraform init && \
	terraform plan -out=tfplan && \
	terraform apply tfplan
	@echo "$(GREEN)Infrastructure deployment completed!$(NC)"

.PHONY: destroy-infra
destroy-infra: ## Destroy infrastructure (ENV=dev|staging|prod)
	@echo "$(RED)Destroying infrastructure for $(ENV) environment...$(NC)"
	@read -p "Are you sure? [y/N] " -n 1 -r; \
	echo; \
	if [[ $$REPLY =~ ^[Yy]$$ ]]; then \
		cd infrastructure/terraform/environments/$(ENV) && \
		terraform destroy; \
	fi

.PHONY: plan-infra
plan-infra: ## Plan infrastructure changes (ENV=dev|staging|prod)
	@echo "$(BLUE)Planning infrastructure changes for $(ENV) environment...$(NC)"
	cd infrastructure/terraform/environments/$(ENV) && \
	terraform init && \
	terraform plan

# Platform Components
.PHONY: install-platform
install-platform: install-istio install-kong install-monitoring ## Install all platform components
	@echo "$(GREEN)Platform installation completed!$(NC)"

.PHONY: install-istio
install-istio: ## Install Istio service mesh
	@echo "$(BLUE)Installing Istio service mesh...$(NC)"
	./scripts/setup/install-istio.sh
	kubectl apply -f infrastructure/k8s-manifests/istio/

.PHONY: install-kong
install-kong: ## Install Kong API Gateway
	@echo "$(BLUE)Installing Kong API Gateway...$(NC)"
	./scripts/setup/install-kong.sh
	kubectl apply -f infrastructure/k8s-manifests/kong/

.PHONY: install-monitoring
install-monitoring: ## Install monitoring stack (Prometheus, Grafana, Jaeger)
	@echo "$(BLUE)Installing monitoring stack...$(NC)"
	./scripts/setup/install-monitoring.sh
	kubectl apply -f infrastructure/k8s-manifests/monitoring/

# Application Deployment
.PHONY: deploy-apps
deploy-apps: ## Deploy sample microservices
	@echo "$(BLUE)Deploying sample applications...$(NC)"
	./scripts/deploy/deploy-apps.sh $(ENV)
	@echo "$(GREEN)Applications deployed successfully!$(NC)"

.PHONY: deploy-app
deploy-app: ## Deploy specific application (APP=user-service|product-service|etc.)
	@echo "$(BLUE)Deploying $(APP)...$(NC)"
	cd applications/$(APP) && \
	docker build -t $(APP):latest . && \
	kubectl apply -f k8s/

.PHONY: undeploy-apps
undeploy-apps: ## Remove all sample applications
	@echo "$(RED)Removing sample applications...$(NC)"
	./scripts/deploy/undeploy-apps.sh

# Development
.PHONY: local-dev
local-dev: ## Start local development environment
	@echo "$(BLUE)Starting local development environment...$(NC)"
	docker-compose -f docker-compose/local-dev/docker-compose.yml up -d
	@echo "$(GREEN)Local environment started!$(NC)"

.PHONY: local-stop
local-stop: ## Stop local development environment
	@echo "$(YELLOW)Stopping local development environment...$(NC)"
	docker-compose -f docker-compose/local-dev/docker-compose.yml down

.PHONY: build-all
build-all: ## Build all application Docker images
	@echo "$(BLUE)Building all application images...$(NC)"
	for app in applications/*/; do \
		if [ -f "$$app/Dockerfile" ]; then \
			echo "Building $$(basename $$app)..."; \
			cd $$app && docker build -t $$(basename $$app):latest .; \
			cd ../..; \
		fi \
	done
	@echo "$(GREEN)All images built successfully!$(NC)"

# Testing
.PHONY: test-integration
test-integration: ## Run integration tests
	@echo "$(BLUE)Running integration tests...$(NC)"
	cd tests/integration && go test -v ./...

.PHONY: test-performance
test-performance: ## Run performance tests
	@echo "$(BLUE)Running performance tests...$(NC)"
	cd tests/performance && go test -v ./...

.PHONY: test-chaos
test-chaos: ## Run chaos engineering tests
	@echo "$(BLUE)Running chaos engineering tests...$(NC)"
	cd tests/chaos && go test -v ./...

.PHONY: test-all
test-all: test-integration test-performance ## Run all tests
	@echo "$(GREEN)All tests completed!$(NC)"

# Validation and Health Checks
.PHONY: validate-deployment
validate-deployment: ## Validate platform deployment
	@echo "$(BLUE)Validating deployment...$(NC)"
	./scripts/utilities/validate-deployment.sh
	@echo "$(GREEN)Validation completed!$(NC)"

.PHONY: health-check
health-check: ## Check health of all services
	@echo "$(BLUE)Checking service health...$(NC)"
	./scripts/utilities/health-check.sh

.PHONY: get-status
get-status: ## Get status of all platform components
	@echo "$(BLUE)Platform Status:$(NC)"
	@echo "$(YELLOW)Istio Status:$(NC)"
	kubectl get pods -n istio-system
	@echo "$(YELLOW)Kong Status:$(NC)"
	kubectl get pods -n kong
	@echo "$(YELLOW)Monitoring Status:$(NC)"
	kubectl get pods -n monitoring
	@echo "$(YELLOW)Applications Status:$(NC)"
	kubectl get pods -n default

# Utilities
.PHONY: clean
clean: ## Clean up temporary files and caches
	@echo "$(YELLOW)Cleaning up...$(NC)"
	find . -name "*.log" -delete
	find . -name "*.tmp" -delete
	docker system prune -f
	@echo "$(GREEN)Cleanup completed!$(NC)"

.PHONY: logs
logs: ## View logs from all services (SERVICE=service-name for specific service)
ifdef SERVICE
	kubectl logs -f deployment/$(SERVICE)
else
	@echo "$(BLUE)Available services:$(NC)"
	kubectl get deployments --no-headers -o custom-columns=":metadata.name"
	@echo "$(YELLOW)Use: make logs SERVICE=<service-name>$(NC)"
endif

.PHONY: shell
shell: ## Get shell access to a service (SERVICE=service-name required)
ifdef SERVICE
	kubectl exec -it deployment/$(SERVICE) -- /bin/bash
else
	@echo "$(RED)SERVICE parameter required$(NC)"
	@echo "$(YELLOW)Use: make shell SERVICE=<service-name>$(NC)"
endif

.PHONY: port-forward
port-forward: ## Port forward to services (SERVICE=service-name PORT=local-port required)
ifdef SERVICE
ifdef PORT
	kubectl port-forward service/$(SERVICE) $(PORT):80
else
	@echo "$(RED)PORT parameter required$(NC)"
	@echo "$(YELLOW)Use: make port-forward SERVICE=<service-name> PORT=<local-port>$(NC)"
endif
else
	@echo "$(RED)SERVICE parameter required$(NC)"
	@echo "$(YELLOW)Use: make port-forward SERVICE=<service-name> PORT=<local-port>$(NC)"
endif

# Monitoring and Observability
.PHONY: dashboard
dashboard: ## Open monitoring dashboards
	@echo "$(BLUE)Opening monitoring dashboards...$(NC)"
	@echo "$(YELLOW)Grafana: http://localhost:3000$(NC)"
	kubectl port-forward -n monitoring service/grafana 3000:80 &
	@echo "$(YELLOW)Prometheus: http://localhost:9090$(NC)"
	kubectl port-forward -n monitoring service/prometheus 9090:9090 &
	@echo "$(YELLOW)Jaeger: http://localhost:16686$(NC)"
	kubectl port-forward -n monitoring service/jaeger 16686:16686 &

.PHONY: metrics
metrics: ## View key platform metrics
	@echo "$(BLUE)Platform Metrics:$(NC)"
	./scripts/utilities/get-metrics.sh

# Documentation
.PHONY: docs
docs: ## Generate and serve documentation
	@echo "$(BLUE)Serving documentation...$(NC)"
	cd docs && python -m http.server 8000

.PHONY: generate-docs
generate-docs: ## Generate API documentation
	@echo "$(BLUE)Generating documentation...$(NC)"
	./scripts/utilities/generate-docs.sh

# Security
.PHONY: security-scan
security-scan: ## Run security scans
	@echo "$(BLUE)Running security scans...$(NC)"
	./scripts/utilities/security-scan.sh

.PHONY: update-certs
update-certs: ## Update TLS certificates
	@echo "$(BLUE)Updating certificates...$(NC)"
	./scripts/utilities/update-certs.sh

# Backup and Restore
.PHONY: backup
backup: ## Backup platform configuration
	@echo "$(BLUE)Creating backup...$(NC)"
	./scripts/utilities/backup.sh $(ENV)

.PHONY: restore
restore: ## Restore platform configuration (BACKUP_FILE required)
ifdef BACKUP_FILE
	@echo "$(BLUE)Restoring from $(BACKUP_FILE)...$(NC)"
	./scripts/utilities/restore.sh $(BACKUP_FILE)
else
	@echo "$(RED)BACKUP_FILE parameter required$(NC)"
	@echo "$(YELLOW)Use: make restore BACKUP_FILE=<backup-file>$(NC)"
endif
