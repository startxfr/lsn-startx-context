---
name: lsn-branch
description: Start a feature branch in a STARTX lsn-* fork, or in lsn-startx-context / lsn-operator, from a freshly synced devel, with the <type>/<slug> naming rule enforced. Use whenever code or documents are about to be changed in a fork of La Suite numérique or in a STARTX repository.
---

# lsn-branch

Rule R4: every change in a fork lives on a feature branch started from `devel`
(ADR-0008). Never commit on `main` or `devel` (the guard hook blocks it).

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

## STARTX repositories (`lsn-startx-context`, `lsn-operator`)

The same script works on the repositories listed in `lsn-startx-context/repos.tsv`. They have no
upstream, so the upstream steps are skipped (ADR-0016):

- `main` only moves through `lsn-promote`, and stays their GitHub default branch.
- Commits use Conventional Commits (`docs(adr): ...`), signed with `-S`, without sign-off.
- `lsn-startx-context` allows small commits directly on `devel`; `lsn-push.sh startx-context`
  then pushes `devel`. `lsn-operator` requires feature branches.

Name them `startx-context` and `operator` (or `lsn-startx-context`, `lsn-operator`).
