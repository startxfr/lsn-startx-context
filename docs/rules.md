# STARTX contribution rules for La Suite numérique

These rules apply to every repository of the upstream organisations and to every
STARTX fork of them. They are the reference; [`CLAUDE.md`](../CLAUDE.md), the
skills and the guard hook implement them. Changing a rule requires an ADR in
[`docs/adr/`](adr/).

**Upstream** means any repository owned by an organisation listed in
`LSN_UPSTREAM_ORGS` ([`scripts/lib.sh`](../scripts/lib.sh)): today
[`suitenumerique`](https://github.com/suitenumerique),
[`suiteterritoriale`](https://github.com/suiteterritoriale)
([ADR-0002](adr/ADR-0002-upstream-scope-and-fork-model.md)) and
[`gristlabs`](https://github.com/gristlabs), the owner of Grist, which is not an
organisation of La Suite but whose app we run
([ADR-0028](adr/ADR-0028-grist-third-party-upstream-and-the-lsn-grist-fork.md), accepted on 2026-12-19).

## R1. Never write to upstream directly

No commit, push, branch, tag or release on an upstream repository. No pull
request, issue or comment on upstream is created by automation (scripts, CI,
Claude). Any interaction with upstream on GitHub is done by a person.

## R2. Change upstream code only in a `lsn-` fork

To change the code of an upstream repository, fork it into the
[`startxfr`](https://github.com/startxfr) GitHub account as `lsn-<upstream name>`
(`docs` → `startxfr/lsn-docs`, `grist-core` → `startxfr/lsn-grist-core`). Every fork is listed in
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

Nobody commits on `main`. `devel` is the single working branch, checked out in every
clone, and changes are committed directly on it
([ADR-0019](adr/ADR-0019-devel-single-working-branch.md)). Both are only pushed by the
`lsn-*` scripts. Every new fork gets a `devel` branch (`lsn-fork`), and `main` stays the
GitHub default branch of every repository.

The STARTX repositories without upstream listed in [`repos.tsv`](../repos.tsv)
(`lsn-startx-context`, `lsn-operator`, `lsn-socle`) follow the same model without the upstream
steps ([ADR-0016](adr/ADR-0016-devel-branch-in-startx-repositories.md)):

- `main` only moves through `lsn-promote`, and stays their GitHub default branch.
- Changes are committed directly on `devel`, as in the forks, and `lsn-push` pushes it.
- A `release/<X>.<Y>` branch exists only for the patches of a minor that `main` can no longer carry
  (lsn-operator ADR-0032). It holds reviewed commits of `devel` and its own release-prep commit, and it is never merged,
  rebased or forced. **`release/*` of a STARTX repository is pushed only by `lsn-main`, through
  `scripts/lsn-push.sh <repo> --approved <sha>`, with the user's go. No session pushes `release/*` by hand.**

## R4. Work on devel

Changes are committed directly on `devel` with the `lsn-push` skill: `--local` commits
without pushing, and a plain `lsn-push` pushes `devel` (never forced) once the change is
reviewed. Several sessions may share a checkout: stage only your own files (`git add
<paths>`, not `-a`). Commit messages follow R9.

A feature branch `<type>/<slug>` is optional, for an experiment that may be dropped. It
stays local, starts from a synced `devel` (`lsn-branch`), and is merged and deleted by
`lsn-merge`. `main` and `devel` are never rebased.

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
- In STARTX repositories (`lsn-startx-context`, `lsn-operator`, `lsn-socle`):
  [Conventional Commits](https://www.conventionalcommits.org/)
  (`feat(scope): ...`, `docs: ...`), signed with `-S`, without sign-off.

## R10. Keep the guardrails on

- Every fork's `upstream` remote has its push URL disabled.
- The Claude Code guard hook ([`scripts/hooks/guard-upstream.sh`](../scripts/hooks/guard-upstream.sh))
  blocks pushes to upstream, manual pushes of `main` or `devel` and commits on `main` of a
  fork or of a repository listed in `repos.tsv` (commits on `devel` are the norm, ADR-0019), `gh pr create`, and GitHub write actions on upstream organisations.
- Every workspace repository has a secret-scanning git pre-commit hook (gitleaks,
  [ADR-0018](adr/ADR-0018-secret-scanning-pre-commit-hook.md)), installed by `scripts/lsn-hooks.sh`.
  The guard hook refuses `git commit --no-verify`, `core.hooksPath` changes and hand edits of
  that hook. Never commit credentials; a finding is fixed, not skipped.

Do not bypass them (`--no-verify`, editing remotes, disabling hooks). If a rule
blocks legitimate work, change the rule through an ADR.

## R11. Security review before the push

Every code change (forks, `lsn-operator`, `lsn-socle`, scripts, CI workflows, charts, Dockerfiles) and every security-related document (credentials, secrets, releases, threat models) is committed locally with `lsn-push --local`, and its hash is sent to lsn-security and to lsn-main. Documentation with no security content keeps the usual flow. The push (`lsn-push`, `lsn-merge`, `lsn-promote`) waits for lsn-main's review and for lsn-security's OK. lsn-security is the team's session for the security of architecture, code and CI/CD: it takes part in feature decisions and reviews code.

## Objectives

1. Deploy a local kind test environment:
   [WP-0001](wp/WP-0001-local-kind-environment.md).
2. Build `lsn-operator`, a Kubernetes operator written in Go that deploys the suite:
   [ADR-0007](adr/ADR-0007-lsn-operator.md), [WP-0002](wp/WP-0002-lsn-operator-bootstrap.md).
