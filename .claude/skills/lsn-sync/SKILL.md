---
name: lsn-sync
description: Pull the latest upstream changes (suitenumerique / suiteterritoriale) into the STARTX lsn-* forks - bring upstream into main, then main into devel, push them to the startxfr fork, and optionally rebase a feature branch on devel. Use when the user wants to update a fork, get upstream updates, or rebase their work.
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
