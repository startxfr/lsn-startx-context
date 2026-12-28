# ADR-0029: Release branches for the patches of STARTX repositories

- Status: proposed
- Date: 2026-12-28
- Deciders: the user (2026-12-26: `v0.11.4` as a patch from a release branch), lsn-main, lsn-security (review)
- Related: [ADR-0008](ADR-0008-devel-integration-branch.md), [ADR-0016](ADR-0016-devel-branch-in-startx-repositories.md),
  [ADR-0019](ADR-0019-devel-single-working-branch.md), [ADR-0023](ADR-0023-release-cadence-from-v0-7.md),
  [ADR-0027](ADR-0027-ci-supply-chain-rules.md) (rule 5), [ADR-0030](ADR-0030-pre-push-guard-for-protected-refs.md) (the follow-up on the
  guard), lsn-operator
  [ADR-0032](https://github.com/startxfr/lsn-operator/blob/v0.11.4/docs/adr/ADR-0032-patch-releases-from-a-release-branch.md) (the design,
  published with the `release/0.11` branch and the tag `v0.11.4`)

## Context and problem

Rule 3 of the workspace names two long-lived branches in a STARTX repository without upstream: `main` and `devel`. `main` only moves by
`lsn-promote`, a fast-forward of `devel`, and the release workflow refuses a tag whose commit is not an ancestor of `main` (ADR-0027, rule 5).
When `devel` holds an unreleased minor, a fix for the last released minor cannot reach `main` without that minor, and a commit on `main`
makes the next promotion impossible as a fast-forward. The user decided on 2026-12-26 that `v0.11.4` is a patch that carries one fix, so the
patch has to leave from somewhere else. The design is in lsn-operator ADR-0032; this ADR records the effect on the rules of the workspace,
for every STARTX repository that tags releases (today only `lsn-operator`).

## Considered options

1. Keep two branches and promote `devel` to patch. A patch would carry the whole unreleased minor.
2. Allow commits on `main`. This breaks the fast-forward promotion of rule 3.
3. A third kind of branch, `release/X.Y`, one per minor, with narrow rules.

## Decision

Chosen option: `release/X.Y` (3), because it keeps `main` and `devel` as they are.

- A STARTX repository **may** have `release/X.Y` branches in addition to `main` and `devel`. They exist only for the patches `vX.Y.Z` (`Z` at
  least 1) of a minor that `main` can no longer carry. Forks of upstream repositories do not use them.
- A release branch is cut from a commit of `main` that holds `vX.Y.0` and every patch tag of the line, and no tag of a later line. It takes
  **only commits already reviewed on `devel`**, as signed cherry-picks (`-x`) or as one squash whose patch equals theirs (the interdiff is
  part of the review), plus its release-prep commit. It is **never merged** into `devel` or `main`, and nobody works on it as a working
  branch (ADR-0019 is unchanged for `devel`).
- Rule 5 of ADR-0027 reads: a release workflow checks that the tagged commit is an ancestor of `main`, **or**, for a plain patch `vX.Y.Z`
  with `Z` at least 1, that it passes the checks of the release branch (lsn-operator ADR-0032). The exact checks live in the repository
  and are reviewed by lsn-security. The gates of a patch (ADR-0023) do not change.
- **The rule: `release/*` of a STARTX repository is pushed only by `lsn-main`, through `scripts/lsn-push.sh <repo> --approved <sha>`, with the
  user's go. No session pushes `release/*` by hand.** It is written in rule R3 of `docs/rules.md`. `lsn-push.sh` pushes one approved hash (40
  hex digits), as a fast-forward, never forced. It creates the branch only at a commit of `origin/main` that holds the last tag of the line,
  reading the branch and the tags from origin. `lsn-merge.sh` and `lsn-sync.sh --rebase` refuse a branch under `release/`, and `lsn-status.sh`
  lists it apart.

### What the server enforces (set by the user on 2026-12-28 on startxfr/lsn-operator)

These are rules of a GitHub repository, not of the workspace, and they are set on `startxfr/lsn-operator` only. They are the boundary; the rule
above is the control of the sessions.

**Condition:** a release branch in another STARTX repository (`lsn-socle`, `lsn-startx-context`) needs the same rules on that repository first.
Until they are there, no release branch is pushed to it.

- `release/*` is covered by the ruleset `protect-main-devel`: no deletion, no force push, signed commits.
- The creation of a release branch is restricted by the ruleset `release-branches-create`, with a bypass for an administrator only.
- The creation of every tag is restricted, and the ruleset `release-tags-immutable` blocks the update and the deletion of a published tag.
- Immutable releases are on: the assets of a published GitHub Release cannot be replaced.

lsn-main checks these settings with the read-only API before the first push of a release branch, and the user changes them: a ruleset is
the user's own click, not a session's. This page records no identifier of a ruleset or of an account. Not verified by this ADR: the settings
themselves, which lsn-main stated on 2026-12-28 and which live on the server.

## Residual, in plain words

The workspace does not stop a session from pushing a release branch by hand. Nothing is added to the live hook, so:

- **the live text hook of the workspace (`scripts/hooks/guard-upstream.sh`) does not know `release/*`**: it is a list of patterns on the text
  of a command, and a text guard of a push was bypassed again and again in review, so none was written for `release/*`;
- a mistake of a session can **fast-forward `release/X.Y` with signed commits that nobody reviewed**;
- the ruleset on `release/*` prevents a force push, a deletion and an unsigned commit, **not** that fast-forward;
- the summary of the job `guard` of the release workflow shows the commits of the patch to the user before they approve the environment, so
  an unreviewed commit is seen before a release, not before it is pushed to the branch;
- `lsn-push.sh` pushes only an approved hash, and rule R3 is the control until the follow-up lands.

The follow-up is [ADR-0030](ADR-0030-pre-push-guard-for-protected-refs.md): a pre-push guard that reads the refs of the push, not the text of
the command. It is a mistake catcher, not a boundary: the boundary stays the server rules above and the user's approval of the release
environment.

## Consequences

- Good: a patch ships alone; `main` and `devel` keep the model of ADR-0008 and ADR-0019.
- Bad: one more kind of ref to explain, and a patch tag that is not an ancestor of `main`: "latest" is never read from `main`.
- Bad: the repository must protect `release/*` (rules that the user sets) and carry the patch back to `devel` by a pin commit (lsn-operator
  ADR-0032).
- Bad: the residual above stays until ADR-0030 lands.
- Follow-up: one sentence on `release/X.Y` in rule 3 of `lsn-startx-context/CLAUDE.md` once this ADR is accepted (the workspace file is
  generated, so lsn-main changes it); `docs/workflow.md`; ADR-0030.
