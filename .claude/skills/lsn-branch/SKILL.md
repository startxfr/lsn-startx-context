---
name: lsn-branch
description: Start a feature branch in a STARTX lsn-* fork from a main freshly synced with upstream, with the <type>/<slug> naming rule enforced. Use whenever code is about to be changed in a fork of La Suite numérique.
---

# lsn-branch

Rule R4: every change in a fork lives on a feature branch. Never commit on `main`
(the guard hook blocks it).

## Run

```bash
lsn-startx-context/scripts/lsn-branch.sh docs feat/helm-extra-env-vars
lsn-startx-context/scripts/lsn-branch.sh --no-sync docs fix/typo-in-readme
```

- Name: `<type>/<slug>`, type in `feat fix docs chore refactor test ci perf build`,
  slug in lowercase kebab-case. Propose a name to the user from the task.
- By default it first runs `lsn-sync.sh <fork>` so the branch starts from the
  latest upstream.
- The working tree must be clean.

## Before writing code

1. Read the fork's `CONTRIBUTING.md` and `CLAUDE.md`/`AGENTS.md` if present: the
   upstream rules (tests, linters, changelog, ADR folder) apply to our branch.
2. If the change is significant, check that a Work Package exists in
   `lsn-startx-context/docs/wp/` (or in the upstream ADR/WP folder if the
   contribution targets upstream) and link it in the commit body.

Then commit with the **lsn-push** skill.
