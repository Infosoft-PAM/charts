# Makefile for Infosoft-PAM Umbrella (Mother) Chart

# Configuration
CHART_NAME := pam-charts
DOCKER_HUB_USER := amitbbd
REGISTRY_URL := registry-1.docker.io
OCI_REPO := oci://$(REGISTRY_URL)/$(DOCKER_HUB_USER)

# Extract version from Chart.yaml
VERSION := $(shell grep '^version:' Chart.yaml | awk '{print $$2}')
PACKAGE := $(CHART_NAME)-$(VERSION).tgz

.PHONY: all
all: help

## help: Show this help message
.PHONY: help
help:
	@echo "Available commands:"
	@sed -n 's/^##//p' Makefile | column -t -s ':' |  sed -e 's/^/ /'

## login: Login to Docker Hub Helm registry (Requires DOCKER_TOKEN environment variable)
.PHONY: login
login:
	@if [ -z "$$DOCKER_TOKEN" ]; then \
		echo "Error: DOCKER_TOKEN environment variable is not set"; \
		exit 1; \
	fi
	@echo "Logging into $(REGISTRY_URL) as $(DOCKER_HUB_USER)..."
	@echo $$DOCKER_TOKEN | helm registry login $(REGISTRY_URL) -u $(DOCKER_HUB_USER) --password-stdin

## build: Update helm dependencies (OCI sub-charts)
.PHONY: build
build:
	@echo "Updating dependencies for $(CHART_NAME)..."
	helm dependency update

## package: Build the mother chart into a .tgz package
.PHONY: package
package: build
	@echo "Packaging $(CHART_NAME) version $(VERSION)..."
	helm package .

## push: Package and push the mother chart to Docker Hub OCI registry
.PHONY: push
push: login package
	@echo "Pushing $(PACKAGE) to $(OCI_REPO)..."
	helm push $(PACKAGE) $(OCI_REPO)

## clean: Remove charts/ directory and packaged .tgz files
.PHONY: clean
clean:
	@echo "Cleaning up workspace..."
	rm -rf charts/
	rm -f *.tgz
	rm -f Chart.lock

## clean-infra: Uninstall Helm charts, delete namespaces and cert-manager CRDs from Kubernetes cluster
.PHONY: clean-infra
clean-infra:
	@bash ./clean_infra.sh

## clean-all: Perform both workspace clean and Kubernetes infrastructure cleanup
.PHONY: clean-all
clean-all: clean clean-infra
