---
name: lsn-status
description: Show the state of the STARTX lsn-* forks of La Suite numérique and of the STARTX repositories (lsn-startx-context, lsn-operator, lsn-socle): clone present, branch, uncommitted files, main versus upstream (or origin), devel versus main and the fork, feature branches and push state. Use when the user asks where the repositories stand, what needs syncing, or before starting work.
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
- `local main: N commit(s) not in upstream (promoted work)`: normal once `devel`
  was promoted (ADR-0008); it is what a pull request to upstream would carry.
- `fork main/devel: N commit(s) to push`: run **lsn-sync** (it pushes them).
- `N commit(s) on the fork not in local ...`: someone else pushed; **lsn-sync**
  fast-forwards. If it reports a divergence, show the commits and ask the user.
- `local devel: missing`: offer `lsn-startx-context/scripts/lsn-devel.sh <name>`.
  `local only`: `devel` is not published yet; publish only on the user's request
  (`lsn-devel.sh --push <name>`).
- `local devel: +N commit(s) to promote`: merged work not yet in `main`
  (**lsn-promote** when the team wants to propose it upstream).
- Feature branch `(merged into devel)`: can be deleted, ask the user first.
- `not cloned`: offer `lsn-startx-context/scripts/lsn-fork.sh --clone-only <name>`.
- A feature branch flagged `name does not follow <type>/<slug>`: mention it, do
  not rename it without asking.

Summarise the result for the user as a short table (fork, main, devel, feature
branches needing attention) rather than pasting the raw output.

## STARTX repositories (`lsn-startx-context`, `lsn-operator`, `lsn-socle`)

The same script works on the repositories listed in `lsn-startx-context/repos.tsv`. They have no
upstream, so the upstream steps are skipped (ADR-0016):

- `main` only moves through `lsn-promote`, and stays their GitHub default branch.
- Commits use Conventional Commits (`docs(adr): ...`), signed with `-S`, without sign-off.
- Like the forks, both commit directly on `devel` (ADR-0019); `lsn-push.sh <repo> --local`
  commits, `lsn-push.sh <repo>` pushes `devel`. Feature branches are optional.

Name them `startx-context`, `operator` and `socle` (or `lsn-startx-context`, `lsn-operator`, `lsn-socle`).
