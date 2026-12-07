# STARTX contribution rules for La Suite numérique

These rules apply to every repository of the upstream organisations and to every
STARTX fork of them. They are the reference; [`CLAUDE.md`](../CLAUDE.md), the
skills and the guard hook implement them. Changing a rule requires an ADR in
[`docs/adr/`](adr/).

**Upstream** means any repository owned by an organisation listed in
`LSN_UPSTREAM_ORGS` ([`scripts/lib.sh`](../scripts/lib.sh)): today
[`suitenumerique`](https://github.com/suitenumerique) and
[`suiteterritoriale`](https://github.com/suiteterritoriale)
([ADR-0002](adr/ADR-0002-upstream-scope-and-fork-model.md)).

## R1. Never write to upstream directly

No commit, push, branch, tag or release on an upstream repository. No pull
request, issue or comment on upstream is created by automation (scripts, CI,
Claude). Any interaction with upstream on GitHub is done by a person.

## R2. Change upstream code only in a `lsn-` fork

To change the code of an upstream repository, fork it into the
[`startxfr`](https://github.com/startxfr) GitHub account as `lsn-<upstream name>`
(`docs` → `startxfr/lsn-docs`). Every fork is listed in
[`forks.tsv`](../forks.tsv) and cloned next to `lsn-startx-context` in the
workspace. Create forks with the `lsn-fork` skill
([`scripts/lsn-fork.sh`](../scripts/lsn-fork.sh)).

## R3. The fork's `main` mirrors upstream

The default branch of a fork only ever contains upstream commits. It is updated by
fast-forward with the `lsn-sync` skill and never receives a STARTX commit
([ADR-0003](adr/ADR-0003-fork-branching-and-upstream-sync.md)).

## R4. Work on feature branches

Every change lives on a branch named `<type>/<slug>` (types: `feat`, `fix`,
`docs`, `chore`, `refactor`, `test`, `ci`, `perf`, `build`; kebab-case slug),
started from a freshly synced `main` with the `lsn-branch` skill, and pushed to
the fork with the `lsn-push` skill. Feature branches are rebased on `main` when
upstream moves.

## R5. Pull requests are opened by hand

Contributions go through a pull request from a feature branch of the fork. For
now, pull requests (inside the fork or towards upstream) are created manually;
`lsn-push` prints the compare URLs.

## R6. Contributing upstream is a decision

A pull request towards upstream is only opened once the team has decided to
contribute that change, recorded in a Work Package (or ADR) of this repository.
The contribution then follows the upstream project's own rules: its
`CONTRIBUTING.md`, commit convention, `--signoff` (DCO) and signed commits (`-S`),
changelog entry, tests and linters. When upstream keeps ADRs or similar records
(e.g. `docs/documentation/adr/` in Docs), the contribution may add or complete
them in the upstream format.

## R7. ADRs and Work Packages live here by default

STARTX ADRs and Work Packages about La Suite numérique are written in
[`docs/adr/`](adr/) and [`docs/wp/`](wp/) of this repository, which coordinates how
STARTX contributes. Exception: a STARTX project that has no upstream equivalent
(such as [`lsn-operator`](https://github.com/startxfr/lsn-operator)) keeps its own
ADRs and WPs in its repository; this repository then holds a lightweight ADR
that references them ([ADR-0001](adr/ADR-0001-record-architecture-decisions.md)).

## R8. English everywhere

Documents, code, comments, commit messages, ADRs and WPs are written in English
([ADR-0005](adr/ADR-0005-language-and-commit-conventions.md)).

## R9. Commit conventions

- In `lsn-*` forks: the upstream convention, today
  `<gitmoji>(<scope>) <lowercase title>` (gitlint-checked, 80 characters max),
  with `--signoff`, signed when a key is configured.
- In STARTX repositories (`lsn-startx-context`, `lsn-operator`):
  [Conventional Commits](https://www.conventionalcommits.org/)
  (`feat(scope): ...`, `docs: ...`).

## R10. Keep the guardrails on

- Every fork's `upstream` remote has its push URL disabled.
- The Claude Code guard hook ([`scripts/hooks/guard-upstream.sh`](../scripts/hooks/guard-upstream.sh))
  blocks pushes to upstream, manual pushes of a fork's `main`, commits on a fork's `main`,
  `gh pr create`, and GitHub write actions on upstream organisations.

Do not bypass them (`--no-verify`, editing remotes, disabling hooks). If a rule
blocks legitimate work, change the rule through an ADR.

## Objectives

1. Deploy a local kind test environment:
   [WP-0001](wp/WP-0001-local-kind-environment.md).
2. Build `lsn-operator`, a Kubernetes operator written in Go that deploys the suite:
   [ADR-0007](adr/ADR-0007-lsn-operator.md), [WP-0002](wp/WP-0002-lsn-operator-bootstrap.md).
