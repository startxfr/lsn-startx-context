# ADR-0008: `devel` integration branch in every fork

- Status: accepted, amended by [ADR-0019](ADR-0019-devel-single-working-branch.md) (direct commits on `devel`, `main` stays the GitHub default branch)
- Date: 2026-12-07
- Deciders: STARTX La Suite numérique team
- Related: supersedes [ADR-0003](ADR-0003-fork-branching-and-upstream-sync.md),
  [rules R3, R4, R5, R10](../rules.md), [workflow](../workflow.md),
  scripts `lsn-devel.sh`, `lsn-sync.sh`, `lsn-merge.sh`, `lsn-promote.sh`

## Context and problem

With [ADR-0003](ADR-0003-fork-branching-and-upstream-sync.md), the fork's `main`
mirrors upstream and every feature branch is reviewed and proposed on its own.
We need a branch that combines our finished features (to build and test them
together, e.g. in the kind environment), and a single, controlled place from
which changes leave for upstream.

## Considered options

1. Keep ADR-0003: mirror `main`, independent feature branches.
2. `devel` integration branch; `main` receives upstream and promoted `devel`, and
   is the source of pull requests to upstream.
3. `devel` integration branch; `main` stays a pure mirror and pull requests to
   upstream start from dedicated branches cut from upstream.

## Decision

Chosen option 2, the model requested by the team:

```
upstream/main ──sync──▶ main ──sync──▶ devel ◀──merge── <type>/<slug>
                          ▲              │
                          └───promote────┘        main ··PR by hand··▶ upstream
```

- **Feature branches** `<type>/<slug>` start from `devel` (`lsn-branch.sh`), are
  pushed to the fork (`lsn-push.sh`) and rebased on `devel` when it moves.
- **Feature → `devel`**: a signed `--no-ff` merge commit made locally by
  `lsn-merge.sh`, which then pushes `devel`. No direct commit on `devel`.
- **`devel` → `main`**: fast-forward only, by `lsn-promote.sh`, which refuses
  unless `devel` already contains `main` and the latest `upstream/main`.
- **Upstream → `main`** (`lsn-sync.sh`): fast-forward when `main` has no STARTX
  commit, otherwise a signed merge commit. Never a rebase, never a force push.
  The same script then merges `main` into `devel` (fast-forward or signed merge).
- **Pull requests to upstream** start from the fork's `main` and are opened by a
  person ([rule R5](../rules.md), [R6](../rules.md)); `lsn-promote.sh` prints the
  compare URL.
- `main` and `devel` of a fork are only pushed by the `lsn-*` scripts; the guard
  hook refuses manual pushes and commits on them.
- **New forks**: `lsn-fork.sh` creates `devel`, pushes it and makes it the
  default branch on GitHub (`lsn-devel.sh --default`). **Existing forks** got a
  local `devel` on 2026-12-07; it is published later with `lsn-devel.sh --push`
  (and `--default`).

## Consequences

- Good: one branch (`devel`) holds everything STARTX has finished, ready to build;
  `main` shows exactly what we offer upstream.
- Good: no history rewrite on shared branches (`main`, `devel`): merges only.
- Bad: `main` is no longer a mirror and cannot be reset to upstream without loss;
  `lsn-status` reports its commits ahead of upstream as promoted work.
- Bad: a pull request from `main` carries every promoted change not yet in
  upstream, including our merge commits. Promote only what the team decided to
  contribute (R6), one topic at a time; upstream maintainers usually squash or
  rebase. If this becomes a problem, option 3 is the fallback (new ADR).
- Bad: a feature merged into `devel` cannot be dropped from `main` once promoted;
  it has to be reverted.
- Follow-up: publish `devel` on the existing forks and set it as their default
  branch when the team is ready.
