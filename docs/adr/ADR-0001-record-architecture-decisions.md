# ADR-0001: Record decisions as ADRs and work as WPs

- Status: accepted
- Date: 2026-12-07
- Deciders: STARTX La Suite numérique team
- Related: [rules R6, R7](../rules.md)

## Context and problem

STARTX will work on several upstream repositories and on its own projects. We
need one place where decisions and planned work are written down, so that people
and Claude sessions share the same context.

## Considered options

1. ADRs and WPs spread in each fork.
2. Everything centralised in `lsn-startx-context`.
3. Centralised by default, with STARTX-owned projects keeping their own records.

## Decision

Chosen option 3.

- **ADR** (Architecture Decision Record): light [MADR](https://adr.github.io/madr/)
  format, [template](template.md), files `docs/adr/ADR-NNNN-kebab-title.md`,
  statuses `proposed`, `accepted`, `rejected`, `deprecated`, `superseded`.
- **WP** (Work Package): a unit of planned work with objective, scope, tasks,
  done criteria and status, [template](../wp/template.md), files
  `docs/wp/WP-NNNN-kebab-title.md`.
- Default location: this repository.
- A STARTX project with its own repository and no upstream equivalent (first case:
  `lsn-operator`) keeps its ADRs and WPs in its repository. This repository then
  holds one lightweight ADR or WP that links to them.
- When a contribution targets an upstream project that keeps its own ADRs (Docs:
  `documentation/adr/`), the upstream record is written in the upstream format,
  inside the contribution branch, and linked from our WP.

## Consequences

- Good: one entry point for the team and for Claude (`CLAUDE.md` points here).
- Good: `lsn-operator` can evolve its design without cluttering this repository.
- Bad: two indexes to keep in mind for operator topics; mitigated by the
  referencing ADR ([ADR-0007](ADR-0007-lsn-operator.md)).
