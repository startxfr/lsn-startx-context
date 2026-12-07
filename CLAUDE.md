# lsn-startx-context

Coordination repository for STARTX contributions to La Suite numérique
(upstream: GitHub organisations `suitenumerique` and `suiteterritoriale`).
The full rules are in [docs/rules.md](docs/rules.md); this file is the summary
Claude must follow in every session of the workspace.

## Workspace layout

The workspace is the folder that contains this repository. Next to it:

- `lsn-<name>/`: clones of the STARTX forks listed in `forks.tsv`
  (`origin` = `startxfr/lsn-<name>`, `upstream` = upstream repo, push disabled).
- `lsn-operator/`: STARTX Kubernetes operator (Go), its own ADRs and WPs.

## Rules (summary)

1. Never write to upstream: no commit, push, branch, PR, issue or comment on
   `suitenumerique/*` or `suiteterritoriale/*` from automation.
2. Upstream code changes happen only in a `startxfr/lsn-<name>` fork. Create it
   with the `lsn-fork` skill.
3. A fork's `main` mirrors upstream: never commit on it; update it only with the
   `lsn-sync` skill (fast-forward).
4. Work on `<type>/<slug>` feature branches (`lsn-branch` skill), push them to the
   fork with the `lsn-push` skill.
5. Pull requests are opened by hand. Never run `gh pr create`; give the user the
   compare URL printed by `lsn-push`.
6. A PR towards upstream needs a team decision recorded in a WP or ADR here, and
   follows the upstream `CONTRIBUTING.md` (gitmoji commits, `--signoff`, `-S`,
   changelog, tests).
7. ADRs and WPs go in `docs/adr/` and `docs/wp/` here, except for STARTX projects
   without upstream equivalent (`lsn-operator`), which keep their own and are only
   referenced by a lightweight ADR here.
8. Write everything in English.
9. Commits: upstream convention in forks; Conventional Commits in
   `lsn-startx-context` and `lsn-operator`.
10. Never bypass the guardrails (disabled upstream push URL, guard hook,
    `--no-verify`). If a rule is in the way, propose an ADR.

## Skills

| Skill | Use it to |
|---|---|
| `lsn-status` | see the state of all forks versus upstream |
| `lsn-sync` | fast-forward forks to upstream, rebase a feature branch |
| `lsn-fork` | create and register a new fork, or clone a missing one |
| `lsn-branch` | start a feature branch from a synced main |
| `lsn-push` | commit with the upstream convention and push to the fork |

Scripts behind them: `scripts/lsn-*.sh` (usable without Claude, `--help` on each).

## Writing ADRs and WPs

- ADR: copy [docs/adr/template.md](docs/adr/template.md) (MADR), file name
  `ADR-NNNN-kebab-title.md`, next free number, add it to the index in
  [docs/adr/README.md](docs/adr/README.md).
- WP: copy [docs/wp/template.md](docs/wp/template.md), file name
  `WP-NNNN-kebab-title.md`, add it to [docs/wp/README.md](docs/wp/README.md).
- Keep ADRs short; decisions about `lsn-operator` internals belong in that repository.

## Reference

- Map of the upstream repositories, their dependencies and the Kubernetes guides:
  [docs/analysis/la-suite-numerique-map.md](docs/analysis/la-suite-numerique-map.md)
- Day-to-day workflow: [docs/workflow.md](docs/workflow.md)
