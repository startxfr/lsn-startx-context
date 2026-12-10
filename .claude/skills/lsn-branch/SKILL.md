---
name: lsn-branch
description: Start an optional local feature branch in a STARTX lsn-* fork, or in lsn-startx-context / lsn-operator / lsn-socle, from a freshly synced devel, with the <type>/<slug> naming rule enforced. Changes normally go directly on devel (ADR-0019); use this only for an experiment that may be dropped, or when the user asks for a branch.
---

# lsn-branch

Rule R4 and ADR-0019: changes are committed directly on `devel`. A feature branch is
optional, for an experiment; it stays local and `lsn-merge` deletes it once merged.
Never commit on `main` (the guard hook blocks it).

## Run

```bash
lsn-startx-context/scripts/lsn-branch.sh docs feat/helm-extra-env-vars
lsn-startx-context/scripts/lsn-branch.sh --no-sync docs fix/typo-in-readme
```

- Name: `<type>/<slug>`, type in `feat fix docs chore refactor test ci perf build`,
  slug in lowercase kebab-case. Propose a name to the user from the task.
- By default it first runs `lsn-sync.sh <fork>`, so `main` and `devel` hold the
  latest upstream, then branches from `devel`.
- The working tree must be clean, and the fork must have a `devel` branch
  (otherwise: `lsn-startx-context/scripts/lsn-devel.sh <fork>`).

## Before writing code

1. Read the fork's `CONTRIBUTING.md` and `CLAUDE.md`/`AGENTS.md` if present: the
   upstream rules (tests, linters, changelog, ADR folder) apply to our branch.
2. If the change is significant, check that a Work Package exists in
   `lsn-startx-context/docs/wp/` (or in the upstream ADR/WP folder if the
   contribution targets upstream) and link it in the commit body.

Then commit and push with the **lsn-push** skill, and merge into `devel` with the
**lsn-merge** skill.

## STARTX repositories (`lsn-startx-context`, `lsn-operator`, `lsn-socle`)

The same script works on the repositories listed in `lsn-startx-context/repos.tsv`. They have no
upstream, so the upstream steps are skipped (ADR-0016):

- `main` only moves through `lsn-promote`, and stays their GitHub default branch.
- Commits use Conventional Commits (`docs(adr): ...`), signed with `-S`, without sign-off.
- Like the forks, both commit directly on `devel` (ADR-0019); `lsn-push.sh <repo> --local`
  commits, `lsn-push.sh <repo>` pushes `devel`. Feature branches are optional.

Name them `startx-context`, `operator` and `socle` (or `lsn-startx-context`, `lsn-operator`, `lsn-socle`).
