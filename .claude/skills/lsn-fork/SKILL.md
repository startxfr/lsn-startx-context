---
name: lsn-fork
description: Create a new STARTX fork (startxfr/lsn-<repo>) of a La Suite numérique upstream repository, or clone an existing registered fork, with remotes and guardrails configured and the fork registered in forks.tsv. Use when the user needs to work on an upstream repo that has no lsn- fork yet, or when a fork is missing locally.
---

# lsn-fork

Rule R2: any code change on an upstream repository happens in a fork named
`lsn-<upstream repo name>` under the `startxfr` GitHub account.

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

Then commit the registry change in `lsn-startx-context` (Conventional Commits,
e.g. `chore(forks): register lsn-find`), and add the fork to the table in
`docs/forks.md`.

## Existing fork, missing locally

```bash
lsn-startx-context/scripts/lsn-fork.sh --clone-only lsn-docs
lsn-startx-context/scripts/lsn-fork.sh --clone-only --all
```

## Do not

- Fork a repository that is not upstream (third-party projects such as LiveKit
  are out of scope; ask the user and record the decision in an ADR first).
- Rename a fork without the `lsn-` prefix.
