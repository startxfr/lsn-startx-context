# Fork workflow

How STARTX works on La Suite numérique repositories, step by step. The rules
behind it are in [rules.md](rules.md).

## Remotes and branches

```mermaid
flowchart LR
  U["upstream<br/>suitenumerique/docs"] -- "lsn-sync<br/>(fetch + fast-forward)" --> M["fork main<br/>startxfr/lsn-docs"]
  M -- "lsn-branch" --> FB["feature branch<br/>feat/my-change"]
  FB -- "lsn-push" --> O["origin<br/>startxfr/lsn-docs"]
  O -. "PR opened by hand,<br/>after a team decision" .-> U
```

- `origin` = `https://github.com/startxfr/lsn-<name>.git` (read and write).
- `upstream` = the upstream repository, **push URL disabled**
  (`git remote get-url --push upstream` shows `DISABLED-no-push-to-upstream`).
- `main` = mirror of `upstream/main`, never a STARTX commit.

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

Start Claude Code from the workspace folder (or any subfolder) so they load.
Re-run the script after pulling changes to this repository.

## Daily loop

| Step | Command (from the workspace) | Skill |
|---|---|---|
| Where do we stand? | `lsn-startx-context/scripts/lsn-status.sh` | `lsn-status` |
| Get upstream updates | `lsn-startx-context/scripts/lsn-sync.sh` | `lsn-sync` |
| Start a change | `lsn-startx-context/scripts/lsn-branch.sh docs feat/my-change` | `lsn-branch` |
| Commit and push | `lsn-startx-context/scripts/lsn-push.sh docs -a -m "✨(scope) title"` | `lsn-push` |
| Upstream moved | `lsn-startx-context/scripts/lsn-sync.sh --rebase feat/my-change docs` then `lsn-push.sh docs` | `lsn-sync`, `lsn-push` |
| New upstream repo | `lsn-startx-context/scripts/lsn-fork.sh suitenumerique/find` | `lsn-fork` |
| Open the PR | by hand, from the URL printed by `lsn-push.sh` | – |

## Contributing a change upstream

1. Record the decision in a Work Package here (`docs/wp/`), with the target
   upstream repository and the expected PR.
2. Read the upstream `CONTRIBUTING.md`. For the current forks: gitmoji commits,
   `git commit --signoff` and `-S` (configure `user.signingkey`), a CHANGELOG entry
   for non-trivial changes, tests and linters passing, and pinging the product
   manager before a significant feature.
3. If upstream keeps ADRs (Docs: `documentation/adr/ADR-NNNN-YYYYMMDD-slug.md`),
   add or complete one in that format inside the feature branch.
4. Sync and rebase the branch, push it, open the PR by hand from the fork branch.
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
