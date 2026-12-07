---
name: lsn-push
description: Commit (upstream gitmoji convention, signed-off) and push the current feature branch of a STARTX lsn-* fork to startxfr, then hand the user the compare URL against devel. Use when work on a fork feature branch is ready to be saved or shared.
---

# lsn-push

Pushes go to the `startxfr` fork only (rule R1), and only for feature branches:
the script refuses `main` and `devel` (ADR-0008). Pull requests are opened by a
person, never by Claude (rule R5): the guard hook blocks `gh pr create`.

## Run

```bash
# commit staged changes, then push
lsn-startx-context/scripts/lsn-push.sh docs -m "✨(helm) allow extra env vars on yhub"
# stage everything, commit with a body, push
lsn-startx-context/scripts/lsn-push.sh docs -a -m "🐛(backend) fix share link expiry" -b "Explain why..."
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
