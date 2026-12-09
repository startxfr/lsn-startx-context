# Local kind environment (WP-0001, ADR-0006). Run `make help`.
# KIND_CLUSTER (default: lsn) names the cluster and its kubectl context (kind-<name>).
export KIND_CLUSTER ?= lsn
S := scripts
# DOCS_CHART=<absolute path of a chart directory>: install that Docs chart instead of the released one (WP-0004)
# DRIVE_CHART=<absolute path of lsn-drive/src/helm/drive>: the same for Drive (WP-0005)
# MESSAGES_CHART=<absolute path of lsn-messages/src/helm/messages>: the same for Messages (WP-0006)
HELMFILE := helmfile --state-values-file versions.yaml $(if $(DOCS_CHART),--state-values-set docs.chartPath=$(DOCS_CHART)) $(if $(DRIVE_CHART),--state-values-set drive.chartPath=$(DRIVE_CHART)) $(if $(MESSAGES_CHART),--state-values-set messages.chartPath=$(MESSAGES_CHART)) -f helmfile.yaml.gotmpl
KUBECTL := kubectl --context kind-$(KIND_CLUSTER)

.PHONY: help doctor up-bare up tls status urls down versions
.DEFAULT_GOAL := help

help: ## List the targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | sed 's/:.*## /\t/' | column -t -s "$$(printf '\t')"

doctor: ## Check this workstation (read-only) and print the fix for each problem; DOCTOR_ARGS=--bare for up-bare
	@$(S)/doctor.sh $(DOCTOR_ARGS)

up-bare: ## Bare cluster and local registry only (no ingress, TLS or ports 80/443): for operator e2e tests
	@$(S)/doctor.sh --bare
	@$(S)/cluster.sh up --bare

up: ## Full environment: cluster, registry, ingress-nginx, mkcert TLS, dev-backend, Docs, Drive
	@$(S)/doctor.sh
	@$(S)/cluster.sh up
	@$(S)/tls.sh certs
	@$(S)/tls.sh cluster
	@$(HELMFILE) sync
	@$(S)/cluster.sh coredns
	@$(KUBECTL) apply -f manifests/connections.yaml
	@$(MAKE) --no-print-directory urls

tls: ## Create the mkcert certificate and its Secret and ConfigMap in an existing cluster
	@$(S)/tls.sh certs
	@$(S)/tls.sh cluster

status: ## Cluster, nodes and pods that are not completed
	@kind get clusters | grep -qx "$(KIND_CLUSTER)" || { echo "no cluster $(KIND_CLUSTER): run make up"; exit 1; }
	@$(KUBECTL) get nodes
	@$(KUBECTL) get pods -A --field-selector=status.phase!=Succeeded

urls: ## Addresses and logins
	@d=$$(yq -r .domain versions.yaml); \
	echo "Docs      https://docs.$$d           login docs / docs"; \
	echo "Drive     https://drive.$$d          login docs / docs"; \
	echo "Messages  https://messages.$$d       login docs / docs  (mail: kubectl -n lasuite-dev-messages port-forward svc/messages-pymta 2525:25)"; \
	echo "Keycloak  https://docs-keycloak.$$d   admin / pass"; \
	echo "Registry  localhost:$$(yq -r .registry.hostPort versions.yaml) (in cluster: $$(yq -r .registry.name versions.yaml):5000)"

down: ## Delete the cluster and the registry
	@$(S)/cluster.sh down

versions: ## Show the pinned versions
	@cat versions.yaml
