# Architecture decision records

Decisions about how STARTX works on La Suite numérique, in
[MADR](https://adr.github.io/madr/) format (light). Copy [template.md](template.md),
use the next free number, file name `ADR-NNNN-kebab-title.md`, and add a line below.

Decisions about the internals of a STARTX project that has its own repository
(e.g. `lsn-operator`) are recorded **there**; this index only keeps a lightweight
ADR pointing to them ([rule R7](../rules.md#r7-adrs-and-work-packages-live-here-by-default)).

| ADR | Title | Status | Date |
|---|---|---|---|
| [ADR-0001](ADR-0001-record-architecture-decisions.md) | Record decisions as ADRs and work as WPs | accepted | 2026-12-07 |
| [ADR-0002](ADR-0002-upstream-scope-and-fork-model.md) | Upstream scope and `lsn-` fork model | accepted | 2026-12-07 |
| [ADR-0003](ADR-0003-fork-branching-and-upstream-sync.md) | Fork branching and upstream sync | superseded by ADR-0008 | 2026-12-07 |
| [ADR-0004](ADR-0004-guardrails-and-manual-pull-requests.md) | Guardrails against upstream writes, manual pull requests | accepted | 2026-12-07 |
| [ADR-0005](ADR-0005-language-and-commit-conventions.md) | English everywhere, per-repository commit conventions | accepted | 2026-12-07 |
| [ADR-0006](ADR-0006-local-kind-test-environment.md) | Local kind test environment | accepted | 2026-12-07 |
| [ADR-0007](ADR-0007-lsn-operator.md) | `lsn-operator`: a Go Kubernetes operator for the suite | accepted | 2026-12-07 |
| [ADR-0008](ADR-0008-devel-integration-branch.md) | `devel` integration branch in every fork | accepted, amended by ADR-0019 | 2026-12-07 |
| [ADR-0009](ADR-0009-openshift-target-platforms.md) | OpenShift target platforms (OCP/OKD 4.22, SNO, compact, prod) | accepted | 2026-12-07 |
| [ADR-0010](ADR-0010-infrastructure-providers.md) | Infrastructure providers on OpenShift | accepted | 2026-12-07 |
| [ADR-0011](ADR-0011-identity-federation-keycloak-broker.md) | Identity federation: Keycloak always, ProConnect brokered | accepted | 2026-12-07 |
| [ADR-0012](ADR-0012-openshift-support-in-upstream-charts.md) | OpenShift support in the upstream charts, through the forks | accepted | 2026-12-07 |
| [ADR-0013](ADR-0013-media-auth-proxy.md) | In-chart media auth proxy instead of ingress-nginx annotations | accepted | 2026-12-07 |
| [ADR-0014](ADR-0014-deployment-waves-and-mvp.md) | Deployment waves and MVP scope | accepted | 2026-12-07 |
| [ADR-0015](ADR-0015-startx-artifact-registry.md) | STARTX artifacts published on `quay.io/startx_lsn` | accepted | 2026-12-07 |
| [ADR-0016](ADR-0016-devel-branch-in-startx-repositories.md) | `devel` integration branch in the STARTX repositories | accepted, amended by ADR-0019 | 2026-12-07 |
| [ADR-0017](ADR-0017-release-cadence-and-versioning.md) | Release cadence, versioning and test gates | accepted; cadence and gates superseded by ADR-0023 | 2026-12-07 |
| [ADR-0018](ADR-0018-secret-scanning-pre-commit-hook.md) | Secret scanning before every commit | accepted | 2026-12-07 |
| [ADR-0019](ADR-0019-devel-single-working-branch.md) | `devel` is the single working branch, `main` stays the GitHub default | accepted | 2026-12-07 |
| [ADR-0020](ADR-0020-opensearch-dedicated-scc.md) | OpenSearch runs on OpenShift with a dedicated SCC pinned to UID 1000 | accepted | 2026-12-08 |
| [ADR-0021](ADR-0021-dev-environment-naming.md) | Naming of the dev environments (SNO and kind) | accepted, amended by WP-0013, ADR-0022 | 2026-12-09 |
| [ADR-0022](ADR-0022-single-sign-on-and-global-logout.md) | Single sign-on and global logout across the apps of a Suite | accepted | 2026-12-09 |
| [ADR-0023](ADR-0023-release-cadence-from-v0-7.md) | Release cadence and gates from v0.7 | accepted, amended 2026-12-10 (patch gates) | 2026-12-10 |
| [ADR-0024](ADR-0024-lsn-socle.md) | `lsn-socle`: the infrastructure layer under the suite (OpenTofu, Ansible) | accepted | 2026-12-10 |
| [ADR-0025](ADR-0025-docs-keeps-a-file-on-unknown-verdict.md) | Docs keeps a file when the scan verdict is unknown | accepted | 2026-12-11 |
| [ADR-0026](ADR-0026-drive-rescans-suspicious-items.md) | Drive re-scans suspicious items after a scanner outage | accepted | 2026-12-11 |
| [ADR-0027](ADR-0027-ci-supply-chain-rules.md) | Supply-chain rules for STARTX CI workflows | proposed | 2026-12-12 |
| [ADR-0028](ADR-0028-grist-third-party-upstream-and-the-lsn-grist-fork.md) | Grist, a third-party upstream, and the fork lsn-grist-core | accepted | 2026-12-14 |
| [ADR-0029](ADR-0029-release-branches-for-patches-of-startx-repositories.md) | Release branches for the patches of STARTX repositories | proposed | 2026-12-28 |
| [ADR-0030](ADR-0030-pre-push-guard-for-protected-refs.md) | A pre-push guard for the protected refs of STARTX repositories | proposed | 2026-12-28 |
