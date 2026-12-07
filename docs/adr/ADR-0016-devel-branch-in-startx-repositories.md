# ADR-0016: `devel` integration branch in the STARTX repositories

- Status: accepted, amended by [ADR-0019](ADR-0019-devel-single-working-branch.md) (direct commits on `devel`, `main` stays the GitHub default branch)
- Date: 2026-12-07
- Deciders: STARTX La Suite numérique team
- Related: extends [ADR-0008](ADR-0008-devel-integration-branch.md),
  [rules R3, R4, R9, R10](../rules.md), [workflow](../workflow.md), [`repos.tsv`](../../repos.tsv)

## Context and problem

The forks use `main` + `devel` + feature branches, driven by the `lsn-*` scripts
([ADR-0008](ADR-0008-devel-integration-branch.md)). `lsn-operator` adopted the same
model by hand on 2026-12-07. `lsn-startx-context` still committed and pushed directly on
`main`. The team wants one workflow for every repository of the workspace.

The scripts only knew the forks: they rely on `forks.tsv` and on an `upstream` remote,
which the STARTX repositories do not have.

## Considered options

1. Extend the `lsn-*` scripts and the guard hook to the STARTX repositories.
2. Document plain git commands for them.
3. Create `devel` by hand now, and extend the scripts later.

## Decision

Chosen option 1.

**Registry.** [`repos.tsv`](../../repos.tsv) lists the STARTX repositories without
upstream: `lsn-startx-context` and `lsn-operator`. For each one it records the main
branch and whether direct commits on `devel` are allowed.

**Branches.** These repositories use the fork model, without the upstream steps:

| Script | Behaviour on a STARTX repository |
|---|---|
| `lsn-sync` | Fast-forwards `main` and `devel` from origin, merges `main` into `devel`, pushes `devel` only |
| `lsn-branch` | Starts a feature branch from `devel` |
| `lsn-merge` | Merges into `devel` with a signed `--no-ff` merge, then pushes `devel` |
| `lsn-promote` | Fast-forwards `main` to `devel` and pushes `main`. It refuses if `devel` has unpublished commits. No pull request URL |
| `lsn-push` | Pushes feature branches. Also commits on `devel` and pushes it (never forced) where direct commits are allowed |
| `lsn-devel` | Creates and publishes `devel`. `--default` is ignored |
| `lsn-status` | Shows `main` against origin instead of against upstream |

**Defaults per repository:**

| Repository | Direct commits on `devel` | GitHub default branch |
|---|---|---|
| `lsn-startx-context` | **allowed**, for small documentation changes. Feature branches remain the norm for new ADRs, WPs, analyses and scripts | `main` |
| `lsn-operator` | not allowed: feature branches only | `main` |

On both repositories, `main` shows the reviewed, promoted version, and `devel` holds the
work in progress.

**Commit conventions** (rule R9): Conventional Commits, no sign-off, signed with `-S`.
The scripts check the title and sign the commit.

**Guard hook.** It now also covers the repositories in `repos.tsv`:

- it refuses manual pushes of their `main` and `devel`;
- it refuses commits on `main`;
- it refuses commits on `devel`, unless direct commits are allowed there.

## Consequences

- Good: the same commands, branch model and guardrails across all eight repositories
  of the workspace.
- Good: the ADRs and analyses read on `main` have been reviewed.
- Bad: one more step (promotion) before a document reaches `main`. The direct-commit
  exception on `devel` keeps small documentation fixes cheap.
- Bad: the `lsn-operator` session must use the scripts from now on, since manual pushes
  of its `main` and `devel` are blocked.
- Follow-up: `lsn-startx-context` gets its `devel` on 2026-12-07, created from `main` (`5d65844`).
