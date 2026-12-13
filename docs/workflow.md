# Fork workflow

How STARTX works on La Suite numérique repositories, step by step. The rules
behind it are in [rules.md](rules.md).

## Remotes and branches

```mermaid
flowchart LR
  U["upstream<br/>suitenumerique/docs"] -- "lsn-sync<br/>(fast-forward or merge)" --> M["main<br/>startxfr/lsn-docs"]
  M -- "lsn-sync<br/>(merge main)" --> D["devel"]
  D -- "lsn-push<br/>(commit on devel)" --> D
  D -- "lsn-promote<br/>(fast-forward)" --> M
  M -. "PR opened by hand,<br/>after a team decision" .-> U
```

- `origin` = `https://github.com/startxfr/lsn-<name>.git` (read and write).
- `upstream` = the upstream repository, **push URL disabled**
  (`git remote get-url --push upstream` shows `DISABLED-no-push-to-upstream`).
- `main` = upstream plus the work we promoted; the source of pull requests to
  upstream. Moved only by `lsn-sync` and `lsn-promote`.
- `devel` = the single working branch, checked out in every clone. Changes are
  committed on it with `lsn-push --local` and pushed with `lsn-push` (never forced).
- `main` stays the GitHub default branch of every fork.
- `<type>/<slug>` = optional local feature branch for an experiment (`lsn-branch`),
  merged and deleted by `lsn-merge`.

Decision and trade-offs: [ADR-0008](adr/ADR-0008-devel-integration-branch.md),
[ADR-0019](adr/ADR-0019-devel-single-working-branch.md).

## STARTX repositories (`lsn-startx-context`, `lsn-operator`, `lsn-socle`)

These repositories have no upstream. They use the same branches and scripts
without the upstream steps
([ADR-0016](adr/ADR-0016-devel-branch-in-startx-repositories.md)). The list and
their options are in [`repos.tsv`](../repos.tsv).

```mermaid
flowchart LR
  D["devel"] -- "lsn-push<br/>(commit on devel)" --> D
  D -- "lsn-promote<br/>(fast-forward)" --> M["main<br/>(GitHub default)"]
```

| I want to… | Command |
|---|---|
| Commit a change on devel | `scripts/lsn-push.sh startx-context --local -m "docs(adr): add ADR-0020" -- docs/adr/ADR-0020-x.md docs/adr/README.md` (only these paths; a shared checkout may hold what other sessions staged) |
| Push devel once reviewed | `scripts/lsn-push.sh startx-context` |
| Check the way before a push or a lab session | `scripts/lsn-preflight.sh` (signing key, `git push --dry-run` of devel, `oc whoami` on the SNO; `--with-aws --with-quay` is for you to run, an agent never calls AWS) |
| Publish reviewed work on main | `scripts/lsn-promote.sh startx-context` |

`lsn-push` fetches `origin` and scans what it commits (the staged diff) and what it pushes (every commit that no remote has yet, not
their net diff, with the commit messages, the annotated tag messages and the file names) for a public IPv4 address or an AWS access key id (`scripts/lsn-scan-diff.sh`): a finding stops it and names
`file:line`, never the value. Private, loopback, link-local, documentation and masked addresses, and version strings, are not findings.
A justified address takes `lsn-allow-ip: <reason>` on its line (a bare marker does not count; the reason is in the diff for the
reviewer, and lsn-security still reviews every address). A key id has no bypass. Documented platform addresses, such as the cloud
metadata ones in lsn-operator, take `lsn-allow-ip: <what it is>` when their line is next edited.

Commits use Conventional Commits, signed with `-S`, without sign-off. Use `operator`
instead of `startx-context` for `lsn-operator`, which also commits directly on `devel`
(ADR-0019).

Never amend, rebase or force-push a commit that `origin/devel` already has. Before
any `--amend`, run `git log --oneline origin/devel..devel`: only the commits it lists
are unpushed and may be rewritten. For anything else, add a commit on top. On
2026-12-11 commits of ADR-0025 were amended after lsn-main had pushed them; `devel`
diverged and the coordinating session had to reset it.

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
| ADR and WP progress, changes since the last report | `lsn-startx-context/scripts/lsn-progress.sh` (`--html` writes the report, `--save` records the baseline), or `make progress` | `lsn-progress` |
| Get upstream updates | `lsn-startx-context/scripts/lsn-sync.sh` | `lsn-sync` |
| Commit on devel | `lsn-startx-context/scripts/lsn-push.sh docs --local -m "✨(scope) title" -- <paths>` (commits only these paths) | `lsn-push` |
| Push devel | `lsn-startx-context/scripts/lsn-push.sh docs` | `lsn-push` |
| Push a code or security-related change (R11) | commit with `--local` first, send the hash to lsn-security and lsn-main, push only after both OKs | `lsn-push` |
| Mechanical part of a security review (R11) | `lsn-startx-context/scripts/lsn-security-review.sh <repo> [range] [--base old-range] [--tests] [--mutations file]`, or `make review REPO=...`: signatures, gitleaks (configuration of origin/main, nothing in the range can silence it), sensitive values in every added line of every commit (plus the local `~/.config/lsn/review-patterns`, mode 600), verbatim patch-id match after a rebase, tests and security mutations (each against a passing baseline) in a throwaway worktree with a clean environment. Exit 0 ok, 1 fail, 3 to judge. The reading of the code stays the reviewer's | - |
| Optional experiment branch | `lsn-branch.sh docs feat/my-try`, later `lsn-merge.sh docs feat/my-try` | `lsn-branch`, `lsn-merge` |
| Prepare an upstream PR | `lsn-startx-context/scripts/lsn-promote.sh docs` | `lsn-promote` |
| Open the upstream PR | by hand, from the URL printed by `lsn-promote.sh` | – |
| New upstream repo | `lsn-startx-context/scripts/lsn-fork.sh suitenumerique/find` | `lsn-fork` |
| Publish devel of a fork | `lsn-startx-context/scripts/lsn-devel.sh --push docs` | `lsn-fork` |

## Contributing a change upstream

1. Record the decision in a Work Package here (`docs/wp/`), with the target
   upstream repository and the expected PR.
2. Read the upstream `CONTRIBUTING.md`. For the current forks: gitmoji commits,
   `git commit --signoff` and `-S` (configure `user.signingkey`), a CHANGELOG entry
   for non-trivial changes, tests and linters passing, and pinging the product
   manager before a significant feature.
3. If upstream keeps ADRs (Docs: `documentation/adr/ADR-NNNN-YYYYMMDD-slug.md`),
   add or complete one in that format on `devel`.
4. Push `devel` once reviewed, promote it to `main` (`lsn-promote`; merge an optional
   experiment branch first with `lsn-merge`), and open the PR by hand from the fork's `main` with the URL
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
| [startxfr/lsn-django-lasuite](https://github.com/startxfr/lsn-django-lasuite) | [suitenumerique/django-lasuite](https://github.com/suitenumerique/django-lasuite) |
| [startxfr/lsn-file-scanner](https://github.com/startxfr/lsn-file-scanner) | [suitenumerique/file-scanner](https://github.com/suitenumerique/file-scanner) |

The source of truth is [`forks.tsv`](../forks.tsv); update this table when a fork is added.

Before relying on an image or a chart built from a fork, check
[build-map-images-and-charts](analysis/build-map-images-and-charts.md): which workflow builds which image or chart, and from which ref (a tag plus patches, or `devel`).

## Upstream workflows disabled on the forks

Upstream workflows that publish to upstream registries or services fail on a fork, which has none of
their secrets. They are disabled with `gh workflow disable` (user decision of 2026-12-09). It is a
GitHub setting, so the workflow files stay identical to upstream and syncs never conflict.
`lsn-fork.sh` disables them on every new fork, and again when it is run on an existing one.

| Fork | Disabled workflows |
|---|---|
| lsn-docs | `release-helm-chart.yaml` (Release Chart), `docker-hub.yml` (Docker Hub Workflow), `crowdin_upload.yml` (Update crowdin sources) |
| lsn-drive | `release-helm-chart.yaml` (Release Chart) |
| lsn-meet | `docker-hub.yml` (Docker images) |

The STARTX workflow `startx-chart-oci.yml` and the upstream CI (tests, lint) stay active. If a new upstream
workflow starts failing after a sync, disable it the same way and add it here and to the pattern in
`lsn-fork.sh`.
