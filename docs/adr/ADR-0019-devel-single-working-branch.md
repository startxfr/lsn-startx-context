# ADR-0019: `devel` is the single working branch, `main` stays the GitHub default

- Status: accepted
- Date: 2026-12-07
- Deciders: STARTX La Suite numérique team
- Related: amends [ADR-0008](ADR-0008-devel-integration-branch.md) and
  [ADR-0016](ADR-0016-devel-branch-in-startx-repositories.md); rules
  [R3](../rules.md#r3-the-forks-main-belongs-to-upstream-exchanges-devel-to-our-work) and
  [R4](../rules.md#r4-work-on-devel)

## Context and problem

ADR-0008 planned to make `devel` the GitHub default branch of every fork and to integrate every
change through a feature branch. In practice the team works alone on each repository, feature
branches added a branch, a merge and a cleanup to every small change, and clones were left on
`main`, where nobody should work. The team wants one working branch per repository.

## Considered options

1. Keep feature branches, with `devel` only as their base (ADR-0008 as amended on 2026-12-07).
2. Commit directly on `devel` in every repository; keep `main` as the GitHub default branch.
3. Commit directly on `devel` and make `devel` the GitHub default branch.

## Decision

Chosen option 2.

- **Locally, `devel` is the single working branch** of every fork and STARTX repository: clones
  stay checked out on `devel`, and changes are committed on it (`lsn-push <repo> --local -m ...`
  to commit, `lsn-push <repo>` to push it, never forced).
- **`main` only receives** `devel` (`lsn-promote`, fast-forward) and upstream (`lsn-sync`). Nobody
  commits on it; the guard hook refuses it.
- **`main` stays the GitHub default branch** of every repository, forks included. `lsn-fork` no
  longer changes it, and `lsn-devel --default` is withdrawn.
- **Feature branches are optional**, for an experiment that may be dropped. They stay local
  (`lsn-branch`, then `lsn-merge`, which deletes them).
- **Shared checkouts:** several Claude sessions can work in the same clone. Each one stages only
  its own files (`git add <paths>`, not `-a`) and tells lsn-main what it committed.
- `repos.tsv` keeps its "direct commits on devel" column, now `yes` for every repository.

## Consequences

- Good: one branch to work on, no merge or cleanup per change, and `main` stays what GitHub shows.
- Good: `lsn-status` flags any clone that is not on `devel`.
- Bad: topics are no longer isolated. An unwanted change on `devel` must be reverted, and a pull
  request from `main` carries every promoted commit; contributions upstream will need a clean
  branch built from `main` at that time (rule R6).
- Bad: sessions sharing a checkout can step on each other's uncommitted files.
- Follow-up: none; scripts, guard, rules and skills are updated with this ADR.
