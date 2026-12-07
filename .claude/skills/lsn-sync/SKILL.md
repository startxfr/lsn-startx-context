---
name: lsn-sync
description: Pull the latest upstream changes (suitenumerique / suiteterritoriale) into the STARTX lsn-* forks - fast-forward main to upstream, push it to the startxfr fork, and optionally rebase a feature branch on it. Use when the user wants to update a fork, get upstream updates, or rebase their work.
---

# lsn-sync

The `main` branch of every fork is a mirror of upstream (rule R3). Syncing is a
fast-forward only: it never merges, never creates a commit on main.

## Run

From the workspace root:

```bash
lsn-startx-context/scripts/lsn-sync.sh                         # every registered fork
lsn-startx-context/scripts/lsn-sync.sh docs drive              # some forks
lsn-startx-context/scripts/lsn-sync.sh --no-push docs          # update the local main only
lsn-startx-context/scripts/lsn-sync.sh --rebase feat/my-change docs   # then rebase that branch
```

What it does for each fork:

1. `git fetch upstream` and `git fetch origin`.
2. Stops if `origin/main` contains commits not in `upstream/main` (fork no longer a mirror).
3. Fast-forwards the local `main` to `upstream/main`, without checking it out when
   another branch is active.
4. Pushes `main` to the fork (`origin`). This is the only allowed push of `main`;
   the guard hook lets it through because it runs inside `lsn-sync.sh`.
5. With `--rebase <branch>`: switches to the branch and rebases it onto the new
   main. The working tree must be clean.

## After a rebase

The branch history changed, so it must be pushed with `--force-with-lease`. Use
the **lsn-push** skill (`lsn-push.sh <fork>`), which does it.

## When it stops

- Rebase conflicts: tell the user which files conflict, help resolve them, then
  `git rebase --continue`. Never use `--skip` or `--abort` without asking.
- Diverged main or a non fast-forward: explain the situation and the commits
  involved, and ask before any `reset`. Never force-push `main`.
