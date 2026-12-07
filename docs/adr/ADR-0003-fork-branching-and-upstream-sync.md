# ADR-0003: Fork branching and upstream sync

- Status: superseded by [ADR-0008](ADR-0008-devel-integration-branch.md)
- Date: 2026-12-07
- Deciders: STARTX La Suite numérique team
- Related: [rules R3, R4](../rules.md), [workflow](../workflow.md), skills `lsn-sync`, `lsn-branch`, `lsn-push`

## Context and problem

Forks must receive upstream updates regularly, and our changes must be easy to
turn into clean pull requests towards upstream.

## Considered options

1. Fork `main` = exact mirror of upstream; all STARTX work on feature branches.
2. Mirror `main` plus a `startx/main` integration branch that accumulates our features.
3. Fork `main` carries our changes, upstream merged into it.
4. Sync with GitHub's server-side "sync fork" (`gh repo sync`) instead of local git.

## Decision

Chosen option 1, synced with local git:

- `main` (the upstream default branch) only moves by fast-forward to
  `upstream/main` (`lsn-sync.sh`: `git fetch upstream`, `--ff-only`, push to `origin`).
  If the fork's `main` ever contains a commit unknown to upstream, the sync stops
  and a person decides.
- Work happens on `<type>/<slug>` branches created from a synced `main`
  (`lsn-branch.sh`). When upstream moves, branches are **rebased** on `main` and
  pushed with `--force-with-lease` (`lsn-push.sh`).
- `gh repo sync` is not used: local git is transparent, works the same for every
  organisation, and fails loudly on divergence.

Option 2 stays possible later if we need to deploy a build that combines several
unmerged features; it would require a new ADR.

## Consequences

- Good: every feature branch is a ready-to-review diff against upstream.
- Good: `main` of any fork can be reset to upstream at any time without loss.
- Bad: rebases rewrite history; branches shared by several people must be
  coordinated before a rebase.
