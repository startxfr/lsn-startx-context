# STARTX workflow on La Suite numérique: one target per lsn-* skill.
# Every target calls the scripts in scripts/ (rules: docs/rules.md, workflow:
# docs/workflow.md). Run `make` or `make help` for the list.
#
# REPO is a fork (docs, lsn-docs, …) or a STARTX repository (startx-context, operator).
# Examples:
#   make status
#   make branch REPO=docs BRANCH=feat/helm-extra-env-vars
#   make push   REPO=docs ALL=1 MSG="✨(helm) allow extra env vars on yhub"
#   make merge  REPO=docs BRANCH=feat/helm-extra-env-vars
#   make promote REPO=startx-context

SHELL := /usr/bin/env bash
.SHELLFLAGS := -euo pipefail -c
.DEFAULT_GOAL := help

ROOT    := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
SCRIPTS := $(ROOT)/scripts

# Parameters (empty by default).
REPO     ?=
BRANCH   ?=
UPSTREAM ?=
REBASE   ?=
MSG      ?=
BODY     ?=
ALL      ?=
NO_SYNC  ?=
NO_PUSH  ?=
NO_FETCH ?=
PUSH     ?=
SAVE     ?=
HTML     ?=
ACTIONS  ?=
# Commit texts go through the environment, so quotes and emojis stay intact.
export MSG BODY

# Optional flags, set to 1 to enable.
sync_flag  = $(if $(NO_SYNC),--no-sync)
push_flag  = $(if $(NO_PUSH),--no-push)
fetch_flag = $(if $(NO_FETCH),--no-fetch)

# require,VAR,example: stop with a usage message when VAR is empty.
require = $(if $($(1)),,$(error $(1) is required, e.g. make $@ $(2)))

.PHONY: help setup status progress sync fork clone clone-all devel branch push commit merge promote hooks scan review check

help: ## Show the targets and their parameters
	@printf 'Usage: make <target> [REPO=name] [BRANCH=type/slug] [...]\n\n'
	@awk 'BEGIN {FS = ":.*## "} /^[a-z-]+:.*## / { printf "  %-10s %s\n", $$1, $$2 }' $(MAKEFILE_LIST)
	@printf '\nREPO: a fork (docs, drive, …) or a STARTX repository (startx-context, operator).\n'
	@printf 'Flags (=1): ALL (stage everything), NO_SYNC, NO_PUSH, NO_FETCH, PUSH, SAVE, HTML, CHECK.\n'
	@printf 'Forks: %s\n' "$$(awk -F'\t' '!/^#/ && NF>=4 {printf "%s ", $$1}' $(ROOT)/forks.tsv)"
	@printf 'STARTX repositories: %s\n' "$$(awk -F'\t' '!/^#/ && NF>=4 {printf "%s ", $$1}' $(ROOT)/repos.tsv)"

setup: ## Prepare the workspace (CLAUDE.md, hook, skills); CLONE=1 also clones missing forks
	"$(SCRIPTS)/lsn-setup-workspace.sh" $(if $(CLONE),--clone)

status: ## lsn-status: state of every repository, or of REPO [NO_FETCH=1]
	"$(SCRIPTS)/lsn-status.sh" $(fetch_flag) $(REPO)

progress: ## lsn-progress: ADR and WP progress, changes since the last report [HTML=1 [ACTIONS=file.json] writes the HTML report] [SAVE=1 records the new baseline]
	"$(SCRIPTS)/lsn-progress.sh" $(if $(SAVE),--save) $(if $(HTML),--html $(if $(ACTIONS),--actions "$(ACTIONS)"))

sync: ## lsn-sync: update main and devel (all, or REPO) [NO_PUSH=1] [REBASE=type/slug with REPO]
	$(if $(REBASE),$(call require,REPO,REPO=docs REBASE=feat/my-change))
	"$(SCRIPTS)/lsn-sync.sh" $(push_flag) $(if $(REBASE),--rebase "$(REBASE)") $(REPO)

fork: ## lsn-fork: fork, clone and register UPSTREAM=owner/repo (with devel)
	$(call require,UPSTREAM,UPSTREAM=suitenumerique/find)
	"$(SCRIPTS)/lsn-fork.sh" "$(UPSTREAM)"

clone: ## lsn-fork: clone the registered fork REPO
	$(call require,REPO,REPO=docs)
	"$(SCRIPTS)/lsn-fork.sh" --clone-only "$(REPO)"

clone-all: ## lsn-fork: clone every registered fork missing locally
	"$(SCRIPTS)/lsn-fork.sh" --clone-only --all

devel: ## Create devel in REPO (or all); PUSH=1 publishes it
	"$(SCRIPTS)/lsn-devel.sh" $(if $(PUSH),--push) $(REPO)

branch: ## lsn-branch: start BRANCH=type/slug in REPO from a synced devel [NO_SYNC=1]
	$(call require,REPO,REPO=docs BRANCH=feat/my-change)
	$(call require,BRANCH,REPO=docs BRANCH=feat/my-change)
	"$(SCRIPTS)/lsn-branch.sh" $(sync_flag) "$(REPO)" "$(BRANCH)"

push: ## lsn-push: commit (if MSG) and push the current branch of REPO [ALL=1] [BODY=...]
	$(call require,REPO,REPO=docs MSG="✨(scope) title")
	"$(SCRIPTS)/lsn-push.sh" "$(REPO)" $(if $(ALL),-a) $(if $(MSG),-m "$$MSG") $(if $(BODY),-b "$$BODY")

commit: push ## Alias of push (commits only when MSG is set)

merge: ## lsn-merge: merge BRANCH into devel of REPO and push devel [NO_SYNC=1] [NO_PUSH=1]
	$(call require,REPO,REPO=docs BRANCH=feat/my-change)
	$(call require,BRANCH,REPO=docs BRANCH=feat/my-change)
	"$(SCRIPTS)/lsn-merge.sh" $(sync_flag) $(push_flag) "$(REPO)" "$(BRANCH)"

promote: ## lsn-promote: fast-forward main to devel in REPO and push main [NO_SYNC=1] [NO_PUSH=1]
	$(call require,REPO,REPO=startx-context)
	"$(SCRIPTS)/lsn-promote.sh" $(sync_flag) $(push_flag) "$(REPO)"

hooks: ## Install the secret-scanning pre-commit hook in every repository, or REPO [CHECK=1 only reports]
	"$(SCRIPTS)/lsn-hooks.sh" $(if $(CHECK),--check) $(REPO)

scan: ## Scan the staged changes of REPO (default: this repository) for secrets, like the pre-commit hook
	cd "$(if $(REPO),$(ROOT)/../lsn-$(patsubst lsn-%,%,$(REPO)),$(ROOT))" && "$(SCRIPTS)/hooks/pre-commit-secrets.sh"

review: ## lsn-security-review: mechanical checks of a security review of REPO [RANGE=a..b] [BASE=a..b] [TESTS=1] [MUTATIONS=file] [NO_FETCH=1]
	$(call require,REPO,REPO=operator)
	"$(SCRIPTS)/lsn-security-review.sh" $(fetch_flag) $(if $(BASE),--base "$(BASE)") $(if $(TESTS),--tests) $(if $(MUTATIONS),--mutations "$(MUTATIONS)") "$(REPO)" $(RANGE)

preflight: ## Pre-flight before a push or a lab session: signing key, push dry-run of devel, oc whoami (WITH_AWS=1 / WITH_QUAY=1: the person only)
	"$(SCRIPTS)/lsn-preflight.sh" $(if $(REPO),--repo "$(REPO)") $(if $(WITH_AWS),--with-aws) $(if $(WITH_QUAY),--with-quay)

guards-test: ## Test the push guard, lsn-preflight.sh, the hooks, the pre-push guard of the protected refs, the list of upstream organisations, the release branches and the early-exit pipes on throwaway repositories
	"$(SCRIPTS)/lsn-guards-test.sh"
	"$(SCRIPTS)/lsn-preflight-test.sh"
	"$(SCRIPTS)/lsn-hooks-test.sh"
	"$(SCRIPTS)/lsn-upstream-orgs-test.sh"
	"$(SCRIPTS)/lsn-release-branch-test.sh"
	"$(SCRIPTS)/lsn-prepush-scripts-test.sh"
	"$(SCRIPTS)/lsn-prepush-guard-test.sh"
	"$(SCRIPTS)/lsn-progress-test.sh"
	"$(ROOT)/environments/openshift/s3/lab-env-test.sh"

prepush-selfcheck: ## Prove that the harness of the pre-push guard tells a guard from no guard (three stub hooks; about 8 minutes)
	"$(SCRIPTS)/lsn-prepush-guard-test.sh" --self-check

check: ## Syntax-check every script (and shellcheck them when it is installed)
	@for f in "$(SCRIPTS)"/*.sh "$(SCRIPTS)"/hooks/*.sh; do bash -n "$$f" || exit 1; done
	@echo "bash -n: ok"
	@if command -v shellcheck >/dev/null; then shellcheck -x -S warning "$(SCRIPTS)"/*.sh "$(SCRIPTS)"/hooks/*.sh && echo "shellcheck: ok"; \
	  else echo "shellcheck: not installed, skipped"; fi
