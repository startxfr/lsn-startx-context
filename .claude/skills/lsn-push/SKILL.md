---
name: lsn-push
description: Commit on devel (the single working branch, ADR-0019) and push it to startxfr, or commit only with --local. In a STARTX lsn-* fork, the commit follows the upstream gitmoji convention and is signed off; in lsn-startx-context / lsn-operator / lsn-socle it uses Conventional Commits. Also works on an optional local feature branch. Use whenever a change in a fork or STARTX repository is ready to be committed, and again to push devel once reviewed.
---

# lsn-push

Rule R4 and ADR-0019: changes are committed directly on `devel`, the single working
branch. Pushes go to the `startxfr` fork only (rule R1); `devel` is never force-pushed,
and the script refuses `main`. Commit only your own files: several sessions may share a
checkout, and another session's staged changes sit in the same index. Name your paths after
`--`: the script stages and commits only them, and leaves the rest of the index untouched.

```bash
lsn-startx-context/scripts/lsn-push.sh docs --local -m "✨(helm) allow extra env vars on yhub" -- helm/docs  # commit on devel
lsn-startx-context/scripts/lsn-push.sh docs                                                    # push devel once reviewed
```

On an optional feature branch the same commands apply. Pull requests are opened by a
person, never by Claude (rule R5): the guard hook blocks `gh pr create`.

## Run

```bash
# commit staged changes, then push
lsn-startx-context/scripts/lsn-push.sh docs -m "✨(helm) allow extra env vars on yhub"
# stage everything, commit with a body, push
lsn-startx-context/scripts/lsn-push.sh docs -a -m "🐛(backend) fix share link expiry" -b "Explain why..."
# commit only (on devel, or on a local feature branch until lsn-merge), only the named paths
lsn-startx-context/scripts/lsn-push.sh docs --local -m "✨(helm) allow extra env vars on yhub" -- helm/docs/values.yaml
# only push (e.g. after a rebase by lsn-sync)
lsn-startx-context/scripts/lsn-push.sh docs
```

## Commit message

Follow the upstream convention of the fork (read its `CONTRIBUTING.md`). For the
current forks it is gitlint-checked:

```
<gitmoji>(<scope>) <lowercase title, 80 characters max>

<body: what changed and why>
```

- Copy the gitmoji from https://gitmoji.dev (some end in an invisible character).
- Scope examples: `backend`, `frontend`, `helm`, `ci`, `docs`.
- The script commits with `--signoff` (DCO, required upstream) and adds `-S`
  when `user.signingkey` is configured; otherwise it warns, because upstream
  asks for signed commits. Tell the user if the warning appears.
- Add a CHANGELOG entry when upstream asks for one (not for small changes).

Show the proposed message to the user before committing when the change is not
trivial.

## After the push

The script prints the compare URL `devel...<branch>` inside the fork, for an
optional review pull request opened by hand. When the change is finished, merge
it into `devel` with the **lsn-merge** skill. Pull requests towards upstream
start from `main`, see the **lsn-promote** skill.

## STARTX repositories (`lsn-startx-context`, `lsn-operator`, `lsn-socle`)

The same script works on the repositories listed in `lsn-startx-context/repos.tsv`. They have no
upstream, so the upstream steps are skipped (ADR-0016):

- `main` only moves through `lsn-promote`, and stays their GitHub default branch.
- Commits use Conventional Commits (`docs(adr): ...`), signed with `-S`, without sign-off.
- Like the forks, both commit directly on `devel` (ADR-0019); `lsn-push.sh <repo> --local`
  commits, `lsn-push.sh <repo>` pushes `devel`. Feature branches are optional.

Name them `startx-context`, `operator` and `socle` (or `lsn-startx-context`, `lsn-operator`, `lsn-socle`).
