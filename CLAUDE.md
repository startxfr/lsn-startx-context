# lsn-startx-context

Coordination repository for STARTX contributions to La Suite numérique
(upstream: GitHub organisations `suitenumerique` and `suiteterritoriale`, and `gristlabs`
for the Grist fork, ADR-0028).
The full rules are in [docs/rules.md](docs/rules.md); this file is the summary
Claude must follow in every session of the workspace.

## Workspace layout

The workspace is the folder that contains this repository. Next to it:

- `lsn-<name>/`: clones of the STARTX forks listed in `forks.tsv`
  (`origin` = `startxfr/lsn-<name>`, `upstream` = upstream repo, push disabled).
- `lsn-django-lasuite/`: fork of `suitenumerique/django-lasuite`, the shared library of every app backend
  (OIDC login and logout, resource server, malware detection). Read it to understand how the apps behave.
  Change it only for a security flaw or a fix we cannot avoid: any change means rebuilding the images
  of every app that uses it (user decision of 2026-12-09, ADR-0022).
- `lsn-operator/`: STARTX Kubernetes operator (Go), its own ADRs and WPs.
- `lsn-socle/`: STARTX infrastructure layer (OpenTofu and Ansible, MIT): provisions an OpenShift or
  managed Kubernetes cluster with the suite prerequisites, on cloud managed services, cloud bare
  metal, or on premises with the OpenShift installers (ADR-0024); its own ADRs and WPs.

## Rules (summary)

1. Never write to upstream: no commit, push, branch, PR, issue or comment on
   `suitenumerique/*`, `suiteterritoriale/*` or `gristlabs/*` from automation.
2. Upstream code changes happen only in a `startxfr/lsn-<name>` fork. Create it
   with the `lsn-fork` skill.
3. A fork has two long-lived branches (ADR-0008): `main` exchanges with upstream
   (updated by `lsn-sync`, receives `devel` by `lsn-promote`, source of PRs to
   upstream) and `devel` is the single working branch, checked out in every clone
   (ADR-0019). Never commit on `main`; never push `main` or `devel` by hand.
   Every new fork gets a `devel` branch; `main` stays the GitHub default branch. `lsn-startx-context`, `lsn-operator` and
   `lsn-socle` (listed in `repos.tsv`) follow the same model without upstream (ADR-0016):
   `main` only moves by `lsn-promote` and stays the GitHub default branch.
4. Work directly on `devel` (ADR-0019): commit with `lsn-push <repo> --local -m ...`,
   push `devel` with `lsn-push <repo>` once reviewed. Stage only your own files
   (several sessions may share a checkout). A local feature branch (`lsn-branch`,
   merged and deleted by `lsn-merge`) is optional, for an experiment.
   Before saying a commit is pushed or unpushed, or before any push, run `git fetch`
   and compare with `origin/devel`; never report push state from memory.
   `push devel` means the `devel` branch of the current repo only: never other repos
   or unrelated commits unless named. If a repo is frozen, commit locally only and ask
   `lsn-main` before pushing or adding files.
5. Pull requests are opened by hand, from the fork's `main` towards upstream.
   Never create them from automation; give the user the compare URL printed by
   `lsn-promote`.
6. A PR towards upstream needs a team decision recorded in a WP or ADR here, and
   follows the upstream `CONTRIBUTING.md` (gitmoji commits, `--signoff`, `-S`,
   changelog, tests).
7. ADRs and WPs go in `docs/adr/` and `docs/wp/` here, except for STARTX projects
   without upstream equivalent (`lsn-operator`, `lsn-socle`), which keep their own and are only
   referenced by a lightweight ADR here.
8. Write everything in English.
9. Commits: upstream convention in forks; Conventional Commits in
   `lsn-startx-context`, `lsn-operator` and `lsn-socle`.
10. Never bypass the guardrails (disabled upstream push URL, guard hook, the
    secret-scanning pre-commit hook of ADR-0018, `--no-verify`). Never commit
    credentials. If a rule is in the way, propose an ADR.

## Skills

| Skill | Use it to |
|---|---|
| `lsn-status` | see the state of all forks versus upstream, and of the STARTX repositories |
| `lsn-sync` | bring upstream (or origin) into `main` then `devel`, rebase a feature branch |
| `lsn-fork` | create and register a new fork (with `devel`), or clone a missing one |
| `lsn-branch` | start an optional local feature branch from a synced `devel` |
| `lsn-push` | commit (upstream convention in forks, Conventional Commits here), and push a feature branch (`--local`: commit only), or `devel` of `lsn-startx-context` |
| `lsn-merge` | merge a feature branch (local or pushed) into `devel`, then delete it |
| `lsn-promote` | promote `devel` to `main` (and, for a fork, print the upstream PR URL) |
| `lsn-progress` | progress report on the ADRs and WPs: changes since the last report, actions by priority with time estimates |

Scripts behind them: `scripts/lsn-*.sh` (usable without Claude, `--help` on each),
also available as `make` targets in this repository (`make help`).

## Writing ADRs and WPs

- ADR: copy [docs/adr/template.md](docs/adr/template.md) (MADR), file name
  `ADR-NNNN-kebab-title.md`, next free number, add it to the index in
  [docs/adr/README.md](docs/adr/README.md).
- WP: copy [docs/wp/template.md](docs/wp/template.md), file name
  `WP-NNNN-kebab-title.md`, add it to [docs/wp/README.md](docs/wp/README.md).
- Keep ADRs short; decisions about `lsn-operator` or `lsn-socle` internals belong in that repository.

## Reference

- Map of the upstream repositories, their dependencies and the Kubernetes guides:
  [docs/analysis/la-suite-numerique-map.md](docs/analysis/la-suite-numerique-map.md)
- Day-to-day workflow: [docs/workflow.md](docs/workflow.md)
