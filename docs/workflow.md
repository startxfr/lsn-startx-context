# Fork workflow

How STARTX works on La Suite numérique repositories, step by step. The rules
behind it are in [rules.md](rules.md).

## Remotes and branches

```mermaid
flowchart LR
  U["upstream<br/>suitenumerique/docs"] -- "lsn-sync<br/>(fast-forward or merge)" --> M["main<br/>startxfr/lsn-docs"]
  M -- "lsn-sync<br/>(merge main)" --> D["devel"]
  D -- "lsn-branch" --> FB["feature branch<br/>feat/my-change"]
  FB -- "lsn-merge<br/>(--no-ff)" --> D
  D -- "lsn-promote<br/>(fast-forward)" --> M
  M -. "PR opened by hand,<br/>after a team decision" .-> U
```

- `origin` = `https://github.com/startxfr/lsn-<name>.git` (read and write).
- `upstream` = the upstream repository, **push URL disabled**
  (`git remote get-url --push upstream` shows `DISABLED-no-push-to-upstream`).
- `main` = upstream plus the work we promoted; the source of pull requests to
  upstream. Moved only by `lsn-sync` and `lsn-promote`.
- `devel` = integration branch of our features. Moved only by `lsn-sync` and
  `lsn-merge`.
- `<type>/<slug>` = one change, started from `devel`, committed with `lsn-push`
  (`--local` keeps it off the fork), merged back into `devel` by `lsn-merge`, which
  deletes it. Only `main` and `devel` must be on the fork.

Decision and trade-offs: [ADR-0008](adr/ADR-0008-devel-integration-branch.md).

## STARTX repositories (`lsn-startx-context`, `lsn-operator`)

These repositories have no upstream. They use the same branches and scripts
without the upstream steps
([ADR-0016](adr/ADR-0016-devel-branch-in-startx-repositories.md)). The list and
their options are in [`repos.tsv`](../repos.tsv).

```mermaid
flowchart LR
  FB["feature branch<br/>docs/my-change"] -- "lsn-merge<br/>(--no-ff, signed)" --> D["devel"]
  D -- "lsn-branch" --> FB
  D -- "lsn-promote<br/>(fast-forward)" --> M["main<br/>(GitHub default)"]
```

| I want to… | Command |
|---|---|
| Start a change | `scripts/lsn-branch.sh startx-context docs/my-change` |
| Commit and push it | `scripts/lsn-push.sh startx-context -a -m "docs(adr): add ADR-0017"` |
| Merge it into devel | `scripts/lsn-merge.sh startx-context docs/my-change` |
| Small fix straight on devel (lsn-startx-context only) | `git switch devel`, then `scripts/lsn-push.sh startx-context -a -m "docs: fix typo"` |
| Publish reviewed work on main | `scripts/lsn-promote.sh startx-context` |

Commits use Conventional Commits, signed with `-S`, without sign-off. Use `operator`
instead of `startx-context` for `lsn-operator`, where direct commits on `devel` are not
allowed.

## First setup of a workstation

```bash
mkdir -p ~/ClaudeCode/LaSuiteNumerique && cd ~/ClaudeCode/LaSuiteNumerique
git clone https://github.com/startxfr/lsn-startx-context.git
lsn-startx-context/scripts/lsn-setup-workspace.sh --clone
```

The setup script clones every fork of [`forks.tsv`](../forks.tsv), configures the
remotes and writes, in the workspace folder (not in any repository):

- `CLAUDE.md`, which imports `lsn-startx-context/CLAUDE.md`;
- `.claude/settings.json`, which installs the guard hook;
- `.claude/skills/lsn-*`, links to the skills of this repository.

It also installs, in every cloned repository, the secret-scanning git pre-commit hook
([ADR-0018](adr/ADR-0018-secret-scanning-pre-commit-hook.md)). Install
[gitleaks](https://github.com/gitleaks/gitleaks) first for the full rule set. `make hooks`
reinstalls the hook, `make hooks CHECK=1` checks it, and `make scan [REPO=...]` scans what is
staged without committing.

Start Claude Code from the workspace folder (or any subfolder) so they load.
Re-run the script after pulling changes to this repository.

## Daily loop

Every step also has a `make` target in `lsn-startx-context`, which calls the same
script. Run `make help` for the list, for example
`make -C lsn-startx-context branch REPO=docs BRANCH=feat/my-change` or
`make -C lsn-startx-context promote REPO=startx-context`.

| Step | Command (from the workspace) | Skill |
|---|---|---|
| Where do we stand? | `lsn-startx-context/scripts/lsn-status.sh` | `lsn-status` |
| Get upstream updates | `lsn-startx-context/scripts/lsn-sync.sh` | `lsn-sync` |
| Start a change | `lsn-startx-context/scripts/lsn-branch.sh docs feat/my-change` | `lsn-branch` |
| Commit and push | `lsn-startx-context/scripts/lsn-push.sh docs -a -m "✨(scope) title"` | `lsn-push` |
| Upstream or devel moved | `lsn-startx-context/scripts/lsn-sync.sh --rebase feat/my-change docs` then `lsn-push.sh docs` | `lsn-sync`, `lsn-push` |
| Change finished | `lsn-startx-context/scripts/lsn-merge.sh docs feat/my-change` | `lsn-merge` |
| Prepare an upstream PR | `lsn-startx-context/scripts/lsn-promote.sh docs` | `lsn-promote` |
| Open the upstream PR | by hand, from the URL printed by `lsn-promote.sh` | – |
| New upstream repo | `lsn-startx-context/scripts/lsn-fork.sh suitenumerique/find` | `lsn-fork` |
| Publish devel of a fork | `lsn-startx-context/scripts/lsn-devel.sh --push --default docs` | `lsn-fork` |

## Contributing a change upstream

1. Record the decision in a Work Package here (`docs/wp/`), with the target
   upstream repository and the expected PR.
2. Read the upstream `CONTRIBUTING.md`. For the current forks: gitmoji commits,
   `git commit --signoff` and `-S` (configure `user.signingkey`), a CHANGELOG entry
   for non-trivial changes, tests and linters passing, and pinging the product
   manager before a significant feature.
3. If upstream keeps ADRs (Docs: `documentation/adr/ADR-NNNN-YYYYMMDD-slug.md`),
   add or complete one in that format inside the feature branch.
4. Merge the feature branch into `devel` (`lsn-merge`), promote `devel` to `main`
   (`lsn-promote`), and open the PR by hand from the fork's `main` with the URL
   it prints. Check that the PR only carries what the team decided to contribute.
5. Link the PR in the Work Package and track its review there.

## Current forks

| Fork | Upstream |
|---|---|
| [startxfr/lsn-docs](https://github.com/startxfr/lsn-docs) | [suitenumerique/docs](https://github.com/suitenumerique/docs) |
| [startxfr/lsn-meet](https://github.com/startxfr/lsn-meet) | [suitenumerique/meet](https://github.com/suitenumerique/meet) |
| [startxfr/lsn-drive](https://github.com/startxfr/lsn-drive) | [suitenumerique/drive](https://github.com/suitenumerique/drive) |
| [startxfr/lsn-people](https://github.com/startxfr/lsn-people) | [suitenumerique/people](https://github.com/suitenumerique/people) |
| [startxfr/lsn-conversations](https://github.com/startxfr/lsn-conversations) | [suitenumerique/conversations](https://github.com/suitenumerique/conversations) |
| [startxfr/lsn-messages](https://github.com/startxfr/lsn-messages) | [suiteterritoriale/messages](https://github.com/suiteterritoriale/messages) |

The source of truth is [`forks.tsv`](../forks.tsv); update this table when a fork is added.
