---
name: lsn-sync
description: Update the STARTX lsn-* forks and the STARTX repositories (lsn-startx-context, lsn-operator, lsn-socle). In a fork, bring upstream (suitenumerique / suiteterritoriale / gristlabs) into main, then main into devel; in a STARTX repository, fast-forward from origin and merge main into devel. Push the result to startxfr, and optionally rebase a feature branch on devel. Use when the user wants to update a fork or repository, get upstream updates, or rebase their work.
---

# lsn-sync

Each fork has `main` (exchanges with upstream) and `devel` (integration of our
work), see rule R3 and ADR-0008. Syncing never rebases or force-pushes them.

## Run

From the workspace root:

```bash
lsn-startx-context/scripts/lsn-sync.sh                         # every registered fork
lsn-startx-context/scripts/lsn-sync.sh docs drive              # some forks
lsn-startx-context/scripts/lsn-sync.sh --no-push docs          # update the local branches only
lsn-startx-context/scripts/lsn-sync.sh --rebase feat/my-change docs   # then rebase that branch on devel
```

What it does for each fork:

1. `git fetch upstream` and `git fetch origin`.
2. `main` ← `origin/main` (fast-forward only; stops if they diverged).
3. `main` ← `upstream/main`: fast-forward, or a signed merge commit when `main`
   carries promoted STARTX work.
4. `devel` ← `origin/devel` (fast-forward only), then `devel` ← `main`
   (fast-forward or signed merge commit). Warns if the fork has no `devel`.
5. Pushes `main`, and `devel` if it already exists on the fork (a local-only
   `devel` is published with `lsn-devel.sh --push <fork>`, on the user's request).
   The guard hook lets these pushes through because they run inside the script.
6. With `--rebase <branch>`: switches to the feature branch and rebases it onto
   the new `devel`. The working tree must be clean.

## After a rebase

The branch history changed, so it must be pushed with `--force-with-lease`. Use
the **lsn-push** skill (`lsn-push.sh <fork>`), which does it.

## When it stops

- Merge conflicts on `main` or `devel`: the repository is left on that branch with
  the merge in progress. Tell the user which files conflict, help resolve them,
  then `git merge --continue` and run the sync again. Never `--abort` without asking.
- Rebase conflicts: same, with `git rebase --continue`. Never `--skip` or `--abort`
  without asking.
- Local and fork branches diverged: explain the commits involved
  (`git log --oneline --left-right main...origin/main`) and ask before any
  `reset`. Never force-push `main` or `devel`.

## STARTX repositories (`lsn-startx-context`, `lsn-operator`, `lsn-socle`)

The same script works on the repositories listed in `lsn-startx-context/repos.tsv`. They have no
upstream, so the upstream steps are skipped (ADR-0016):

- `main` only moves through `lsn-promote`, and stays their GitHub default branch.
- Commits use Conventional Commits (`docs(adr): ...`), signed with `-S`, without sign-off.
- Like the forks, both commit directly on `devel` (ADR-0019); `lsn-push.sh <repo> --local`
  commits, `lsn-push.sh <repo>` pushes `devel`. Feature branches are optional.

Name them `startx-context`, `operator` and `socle` (or `lsn-startx-context`, `lsn-operator`, `lsn-socle`).
