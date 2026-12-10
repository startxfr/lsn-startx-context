---
name: lsn-merge
description: Merge a finished feature branch of a STARTX lsn-* fork, or of lsn-startx-context / lsn-operator / lsn-socle, into its devel integration branch (signed --no-ff merge commit) and push devel to startxfr. Use when a change on a feature branch is done and must join devel.
---

# lsn-merge

Rule R4 and ADR-0019: changes normally go directly on `devel`. An optional local
feature branch `<type>/<slug>` is integrated into `devel` by a local merge commit.

## Run

```bash
lsn-startx-context/scripts/lsn-merge.sh docs feat/helm-extra-env-vars
lsn-startx-context/scripts/lsn-merge.sh --no-push docs feat/helm-extra-env-vars   # keep it local
lsn-startx-context/scripts/lsn-merge.sh --no-sync docs feat/helm-extra-env-vars   # skip lsn-sync
lsn-startx-context/scripts/lsn-merge.sh --keep docs feat/helm-extra-env-vars      # keep the branch
```

The script:

1. Refuses `main`/`devel` and a dirty working tree. The feature branch may be
   local only (rule R4); if it is also on the fork, the fork copy must not hold
   commits missing locally.
2. Runs `lsn-sync.sh --no-push <fork>` so `devel` holds the latest upstream.
3. Merges the branch into `devel` with `--no-ff --signoff` (and `-S` when a key
   is configured), default merge message.
4. Pushes `main` and `devel` if `devel` exists on the fork; otherwise keeps it
   local and says how to publish it.
5. Switches back to the branch that was checked out (to `devel` if it was the feature).
6. Deletes the merged feature branch locally, and on the fork once `devel` is pushed
   (`--keep` keeps it).

## Before merging

- Confirm with the user that the change is finished (tests and linters of the
  upstream project pass). Merging is easy to do and harder to undo: once
  promoted to `main`, a merged feature can only be reverted.
- If the feature branch is far behind `devel`, consider
  `lsn-sync.sh --rebase <branch> <fork>` and `lsn-push.sh <fork>` first.

## When it stops

Merge conflicts: the repository is left on `devel` with the merge in progress.
Help the user resolve them, then `git merge --continue`, and push with
`lsn-sync.sh <fork>`. Never `git merge --abort` without asking.

## After

The merged feature branch is already deleted. When the team wants to publish or
contribute the change upstream, offer the **lsn-promote** skill.

## STARTX repositories (`lsn-startx-context`, `lsn-operator`, `lsn-socle`)

The same script works on the repositories listed in `lsn-startx-context/repos.tsv`. They have no
upstream, so the upstream steps are skipped (ADR-0016):

- `main` only moves through `lsn-promote`, and stays their GitHub default branch.
- Commits use Conventional Commits (`docs(adr): ...`), signed with `-S`, without sign-off.
- Like the forks, both commit directly on `devel` (ADR-0019); `lsn-push.sh <repo> --local`
  commits, `lsn-push.sh <repo>` pushes `devel`. Feature branches are optional.

Name them `startx-context`, `operator` and `socle` (or `lsn-startx-context`, `lsn-operator`, `lsn-socle`).
