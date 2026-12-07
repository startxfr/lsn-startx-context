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

## R3. The fork's `main` belongs to upstream exchanges, `devel` to our work

Every fork has two long-lived branches
([ADR-0008](adr/ADR-0008-devel-integration-branch.md)):

- `main` (the upstream default branch) only receives upstream, through the
  `lsn-sync` skill (fast-forward, or a merge commit once it carries promoted
  work), and `devel`, through the `lsn-promote` skill (fast-forward only). It is
  the source of pull requests towards upstream.
- `devel` is the integration branch: it receives feature branches through the
  `lsn-merge` skill and `main` through `lsn-sync`.

Nobody commits directly on `main` or `devel`, and they are only pushed by the
`lsn-*` scripts. Every new fork gets a `devel` branch (`lsn-fork`).

The STARTX repositories without upstream listed in [`repos.tsv`](../repos.tsv)
(`lsn-startx-context`, `lsn-operator`) follow the same model without the upstream
steps ([ADR-0016](adr/ADR-0016-devel-branch-in-startx-repositories.md)):

- `main` only moves through `lsn-promote`, and stays their GitHub default branch.
- Small changes may be committed directly on `devel` where `repos.tsv` allows it.
  Today that is only `lsn-startx-context`, and `lsn-push` pushes that `devel`.

## R4. Work on feature branches

Every change lives on a branch named `<type>/<slug>` (types: `feat`, `fix`,
`docs`, `chore`, `refactor`, `test`, `ci`, `perf`, `build`; kebab-case slug),
started from a freshly synced `devel` with the `lsn-branch` skill, committed with
the `lsn-push` skill, and merged into `devel` with the `lsn-merge` skill, which then
deletes it locally and on the fork. A feature branch may stay local (`lsn-push --local`):
only `main` and `devel` must be on the fork. Push it only to share or back it up. Feature branches are rebased on `devel` when it moves; `main` and `devel`
are never rebased. The same applies to the STARTX repositories of `repos.tsv`, with
one exception: small changes committed directly on `devel` where `repos.tsv` allows it
(R3).

## R5. Pull requests are opened by hand

Pull requests towards upstream start from the fork's `main`, after `devel` has
been promoted to it; `lsn-promote` prints the compare URL. They are always
created by a person, never by automation; so are review pull requests inside the
fork (`lsn-push` prints their URL).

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
  (`feat(scope): ...`, `docs: ...`), signed with `-S`, without sign-off.

## R10. Keep the guardrails on

- Every fork's `upstream` remote has its push URL disabled.
- The Claude Code guard hook ([`scripts/hooks/guard-upstream.sh`](../scripts/hooks/guard-upstream.sh))
  blocks pushes to upstream, manual pushes of and commits on the `main` or `devel` of a
  fork or of a repository listed in `repos.tsv` (except direct commits on `devel` where
  `repos.tsv` allows them), `gh pr create`, and GitHub write actions on upstream organisations.
- Every workspace repository has a secret-scanning git pre-commit hook (gitleaks,
  [ADR-0018](adr/ADR-0018-secret-scanning-pre-commit-hook.md)), installed by `scripts/lsn-hooks.sh`.
  The guard hook refuses `git commit --no-verify`, `core.hooksPath` changes and hand edits of
  that hook. Never commit credentials; a finding is fixed, not skipped.

Do not bypass them (`--no-verify`, editing remotes, disabling hooks). If a rule
blocks legitimate work, change the rule through an ADR.

## Objectives

1. Deploy a local kind test environment:
   [WP-0001](wp/WP-0001-local-kind-environment.md).
2. Build `lsn-operator`, a Kubernetes operator written in Go that deploys the suite:
   [ADR-0007](adr/ADR-0007-lsn-operator.md), [WP-0002](wp/WP-0002-lsn-operator-bootstrap.md).
