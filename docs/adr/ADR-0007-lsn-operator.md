# ADR-0007: `lsn-operator`, a Go Kubernetes operator for the suite

- Status: accepted
- Date: 2026-12-07
- Deciders: STARTX La Suite numérique team
- Related: [WP-0002](../wp/WP-0002-lsn-operator-bootstrap.md),
  [lsn-operator ADRs](https://github.com/startxfr/lsn-operator/tree/main/docs/adr)
  ([ADR-0001](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0001-record-architecture-decisions.md),
  [ADR-0002](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0002-kubernetes-operator-in-go.md))

## Context and problem

Installing the suite means installing about ten charts by hand, in a set order,
wired to shared PostgreSQL, Redis, S3 and OIDC (see the
[repository map](../analysis/la-suite-numerique-map.md#installing-the-suite-on-kubernetes)).
Upstream has no project that deploys the whole suite.

## Decision

STARTX creates [`startxfr/lsn-operator`](https://github.com/startxfr/lsn-operator):
a Kubernetes operator, written in Go from the start, that deploys La Suite
numérique and its components.

- It is a STARTX project with no upstream equivalent, so its ADRs and WPs live
  in its own repository ([rule R7](../rules.md#r7-adrs-and-work-packages-live-here-by-default)).
  This ADR only records that the project exists and where its decisions are.
- License: MIT, aligned with the upstream products.
- Commit convention: Conventional Commits; language: English.
- Its internal structure (framework, CRDs, reuse of upstream charts) is designed
  in the operator repository, starting with its WP-0001.

## Consequences

- Good: the operator team decides freely in its own repository.
- Follow-up: [WP-0002](../wp/WP-0002-lsn-operator-bootstrap.md) tracks the
  bootstrap from this side; the kind environment
  ([ADR-0006](ADR-0006-local-kind-test-environment.md)) is its first test target.
