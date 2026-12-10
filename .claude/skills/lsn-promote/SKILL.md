---
name: lsn-promote
description: Promote the devel branch to main (fast-forward only) in a STARTX lsn-* fork, or in lsn-startx-context / lsn-operator / lsn-socle, and push main to startxfr. For a fork, also give the user the compare URL to open the pull request towards upstream by hand. Use when merged work in devel must be published on main or proposed upstream.
---

# lsn-promote

ADR-0008: `main` receives `devel` by fast-forward only, and pull requests towards
upstream start from the fork's `main`. They are opened by a person (rule R5),
after a team decision recorded in a WP or ADR (rule R6).

## Run

```bash
lsn-startx-context/scripts/lsn-promote.sh docs
lsn-startx-context/scripts/lsn-promote.sh --no-push docs    # keep it local
```

The script:

1. Runs `lsn-sync.sh --no-push <fork>` (skip with `--no-sync`).
2. Refuses unless `devel` contains `main` and the latest `upstream/main`.
3. Fast-forwards `main` to `devel` and pushes it to the fork.
4. Prints how many commits `main` has beyond upstream and the compare URL
   `https://github.com/<upstream>/compare/main...startxfr:lsn-<name>:main`.

## Before promoting

- Check that a WP or ADR records the decision to contribute (R6), and show the
  user what `main` would carry: `git log --oneline --no-merges upstream/main..devel`.
  Everything promoted ends up in the next upstream pull request.
- Check the upstream `CONTRIBUTING.md` requirements (gitmoji commits, signoff,
  signatures, changelog, tests).

## After

Give the user the compare URL; never create the pull request. Record the PR link
in the Work Package once it is opened.

## STARTX repositories (`lsn-startx-context`, `lsn-operator`, `lsn-socle`)

The same script works on the repositories listed in `lsn-startx-context/repos.tsv`. They have no
upstream, so the upstream steps are skipped (ADR-0016):

- `main` only moves through `lsn-promote`, and stays their GitHub default branch.
- Commits use Conventional Commits (`docs(adr): ...`), signed with `-S`, without sign-off.
- Like the forks, both commit directly on `devel` (ADR-0019); `lsn-push.sh <repo> --local`
  commits, `lsn-push.sh <repo>` pushes `devel`. Feature branches are optional.

Name them `startx-context`, `operator` and `socle` (or `lsn-startx-context`, `lsn-operator`, `lsn-socle`).
