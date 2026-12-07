# WP-0002: Bootstrap `lsn-operator`

- Status: done
- Owner: Christophe Larue
- Created: 2026-12-07 · Updated: 2026-12-07
- Related: [ADR-0007](../adr/ADR-0007-lsn-operator.md),
  [lsn-operator WP-0001](https://github.com/startxfr/lsn-operator/blob/main/docs/wp/WP-0001-bootstrap-operator-project.md)

## Objective

`startxfr/lsn-operator` exists with its own ADR and WP records, and its structure
is designed in that repository.

## Scope

- In: creating the repository (README, MIT license, ADR-0001, ADR-0002, WP-0001).
- Out: the operator design and code: tracked in
  [lsn-operator WP-0001](https://github.com/startxfr/lsn-operator/blob/main/docs/wp/WP-0001-bootstrap-operator-project.md).

## Tasks

- [x] Create the GitHub repository `startxfr/lsn-operator` (public).
- [x] Add README, LICENSE (MIT), `docs/adr/` (ADR-0001, ADR-0002), `docs/wp/` (WP-0001).
- [x] Re-sign the first commit (`clarue@startx.fr`, SSH signature).
- [x] Design the project structure (separate agent, in lsn-operator): ADR-0003 to ADR-0010,
      WP-0002 to WP-0006 and `docs/architecture.md` there; summarised in
      [ADR-0007](../adr/ADR-0007-lsn-operator.md#operator-design-recorded-in-lsn-operator).
- [x] Push `main` (bootstrap) and `devel` (design merged) to `startxfr/lsn-operator`.
- [x] Review the design on `devel`, then promote `devel` to `main` (`1523130`).

## Done criteria

- The lsn-operator structure is designed (its ADR-0003 to ADR-0010) and referenced from
  ADR-0007. The scaffold, API types, CI and kind end-to-end test are tracked in
  [lsn-operator WP-0001](https://github.com/startxfr/lsn-operator/blob/main/docs/wp/WP-0001-bootstrap-operator-project.md).
