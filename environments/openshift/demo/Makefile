# The demo of La Suite numérique on an OpenShift 4.22 cluster (WP-0013 L2): a platform `demo` with its own managed Keycloak and one Suite with Docs, Drive and Messages in one realm.
# Run it from this folder with KUBECONFIG pointing at the cluster of the demo (the script refuses to guess, and refuses your default kubeconfig).
#   make demo-preflight                    read-only check of the prerequisites
#   make demo-deploy [CONFIRM=yes]         deploy (idempotent; asks for confirmation unless CONFIRM=yes)
#   make demo-mailbox                      after the FIRST sign-in of the demo user to Messages: create its Messages mailbox (without it Messages shows "No access")
#   make demo-status                       what runs, and the HTTP answer of the four hosts
#   make demo-destroy [CONFIRM=yes] [EMPTY_BUCKETS=yes]
#                                          remove the demo: the Suite, the platform 'demo', the two namespaces. Never deletes a bucket; the objects in the buckets only with EMPTY_BUCKETS=yes
#   make DRY_RUN=yes demo-deploy           print and validate, change nothing (also for demo-destroy)
# Needs lsn-operator v0.7 or later (the Suite creates its apps). Settings (environment): PLATFORM_NS, SUITE_NS, DOMAIN, REGION, DEMO_PREFIX, SUITE_VERSION, RHBK_CSV; see scripts/demo.sh.
SHELL := /bin/bash
SCRIPT := scripts/demo.sh
DRY := $(if $(filter yes,$(DRY_RUN)),--dry-run,)

.PHONY: help demo-preflight demo-deploy demo-status demo-destroy demo-mailbox
help:
	@sed -n '2,10p' Makefile | sed 's/^# \{0,1\}//'
demo-preflight:
	@$(SCRIPT) preflight
demo-deploy:
	@$(SCRIPT) deploy $(DRY)
demo-status:
	@$(SCRIPT) status
demo-mailbox:
	@$(SCRIPT) mailbox
demo-destroy:
	@$(SCRIPT) destroy $(DRY)
