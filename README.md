# lsn-startx-context

Working context of [STARTX](https://github.com/startxfr) for its contributions to
[La Suite numérique](https://lasuite.numerique.gouv.fr), the open source
collaborative workspace of the French State
([github.com/suitenumerique](https://github.com/suitenumerique)).

This repository coordinates how STARTX works with the upstream projects: the
rules, the architecture decisions (ADR), the work packages (WP), the registry of
STARTX forks and the tools that keep those forks in sync with upstream.

## Contents

| Path | What |
|---|---|
| [docs/rules.md](docs/rules.md) | Contribution rules (R1–R10) |
| [docs/workflow.md](docs/workflow.md) | Fork workflow, workstation setup, daily commands |
| [docs/analysis/la-suite-numerique-map.md](docs/analysis/la-suite-numerique-map.md) | Map of the 46 upstream repositories, dependencies, Kubernetes guides |
| [docs/adr/](docs/adr/) | Architecture decision records (MADR) |
| [docs/wp/](docs/wp/) | Work packages |
| [docs/guides/](docs/guides/) | Operator guides (install and run the STARTX charts) |
| [forks.tsv](forks.tsv) | Registry of `startxfr/lsn-*` forks and their upstream |
| [scripts/](scripts/) | `lsn-status`, `lsn-sync`, `lsn-fork`, `lsn-devel`, `lsn-branch`, `lsn-push`, `lsn-merge`, `lsn-promote`, workspace setup, guard hook |
| [.claude/skills/](.claude/skills/) | Claude Code skills wrapping the scripts |
| [environments/kind/](environments/kind/) | Local kind test environment ([WP-0001](docs/wp/WP-0001-local-kind-environment.md)) |
| [CLAUDE.md](CLAUDE.md) | Instructions for Claude Code sessions |

## Quick start

```bash
mkdir -p ~/ClaudeCode/LaSuiteNumerique && cd ~/ClaudeCode/LaSuiteNumerique
git clone https://github.com/startxfr/lsn-startx-context.git
lsn-startx-context/scripts/lsn-setup-workspace.sh --clone
lsn-startx-context/scripts/lsn-status.sh
```

Requirements: `git`, `gh` (authenticated, with rights on `startxfr`), `jq`.

## Objectives

1. Local kind test environment with the shared infrastructure and Docs:
   [WP-0001](docs/wp/WP-0001-local-kind-environment.md).
2. [`lsn-operator`](https://github.com/startxfr/lsn-operator), a Kubernetes
   operator written in Go that deploys the suite:
   [ADR-0007](docs/adr/ADR-0007-lsn-operator.md).

## License

GPL-3.0, see [LICENSE](LICENSE).
