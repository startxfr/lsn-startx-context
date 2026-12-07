---
name: lsn-fork
description: Create a new STARTX fork (startxfr/lsn-<repo>) of a La Suite numérique upstream repository with its devel branch, or clone an existing registered fork, with remotes and guardrails configured and the fork registered in forks.tsv. Also publishes the devel branch of existing forks. Use when the user needs to work on an upstream repo that has no lsn- fork yet, when a fork is missing locally, or when devel must be created or published.
---

# lsn-fork

Rule R2: any code change on an upstream repository happens in a fork named
`lsn-<upstream repo name>` under the `startxfr` GitHub account. Rule R3: every
fork has a `devel` integration branch next to `main` (ADR-0008).

## New fork

Creating a fork writes to GitHub (`startxfr` account). Confirm the exact
upstream repository with the user before running it.

```bash
lsn-startx-context/scripts/lsn-fork.sh suitenumerique/find
```

The script:

1. Checks the owner is an upstream organisation (`suitenumerique`, `suiteterritoriale`)
   and follows GitHub transfers (e.g. `suitenumerique/messages` → `suiteterritoriale/messages`).
2. Creates `startxfr/lsn-<repo>` with `gh repo fork` if it does not exist, or
   checks that the existing one really is a fork of that upstream.
3. Appends the fork to `lsn-startx-context/forks.tsv`.
4. Clones it (full history) next to `lsn-startx-context`, sets `origin` and
   `upstream`, and disables pushes to `upstream`.
5. Creates `devel` from `main`, pushes it and makes it the default branch of the
   fork on GitHub (`lsn-devel.sh --default`).

Then commit the registry change in `lsn-startx-context` (Conventional Commits,
e.g. `chore(forks): register lsn-find`), and add the fork to the table in
`docs/workflow.md`.

## Existing fork, missing locally

```bash
lsn-startx-context/scripts/lsn-fork.sh --clone-only lsn-docs
lsn-startx-context/scripts/lsn-fork.sh --clone-only --all
```

The clone also gets a local `devel` (tracking `origin/devel` when the fork has one).

## devel of existing forks

```bash
lsn-startx-context/scripts/lsn-devel.sh                       # local devel on every cloned fork
lsn-startx-context/scripts/lsn-devel.sh --push docs           # publish it to startxfr
lsn-startx-context/scripts/lsn-devel.sh --default docs        # publish and make it the default branch
```

An existing local `devel` is never changed. Publishing writes to GitHub: only on
the user's request.

## Do not

- Fork a repository that is not upstream (third-party projects such as LiveKit
  are out of scope; ask the user and record the decision in an ADR first).
- Rename a fork without the `lsn-` prefix.
