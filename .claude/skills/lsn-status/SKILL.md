---
name: lsn-status
description: Show the state of the STARTX lsn-* forks of La Suite numérique (clone present, branch, uncommitted files, main behind/diverged from upstream, feature branches and push state). Use when the user asks where the forks stand, what needs syncing, or before starting work on a fork.
---

# lsn-status

Reports, for every fork registered in `lsn-startx-context/forks.tsv` (or only the
ones named), how it compares with its upstream repository.

## Run

From the workspace root (the folder that contains `lsn-startx-context` and the
`lsn-*` clones):

```bash
lsn-startx-context/scripts/lsn-status.sh              # all forks, fetches first
lsn-startx-context/scripts/lsn-status.sh docs meet    # some forks ("docs" = "lsn-docs")
lsn-startx-context/scripts/lsn-status.sh --no-fetch   # offline, last fetched refs
```

The script also (re)configures the remotes: `origin` = `startxfr/lsn-<name>`,
`upstream` = the upstream repository with its push URL disabled.

## Reading the output

- `local main: behind upstream by N`: run the **lsn-sync** skill.
- `DIVERGED`: the fork's main holds commits that upstream does not have. This
  breaks rule R3 (main mirrors upstream). Do not fix it automatically: show the
  commits (`git log upstream/main..main`) and ask the user how to move them to a
  feature branch.
- `not cloned`: offer `lsn-startx-context/scripts/lsn-fork.sh --clone-only <name>`.
- A feature branch flagged `name does not follow <type>/<slug>`: mention it, do
  not rename it without asking.

Summarise the result for the user as a short table (fork, main state, feature
branches needing attention) rather than pasting the raw output.
