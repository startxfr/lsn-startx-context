# ADR-0015: STARTX artifacts are published on `quay.io/startx_lsn`

- Status: accepted
- Date: 2026-12-07
- Deciders: STARTX La Suite numérique team
- Related: [ADR-0007](ADR-0007-lsn-operator.md), [ADR-0012](ADR-0012-openshift-support-in-upstream-charts.md),
  lsn-operator ADR-0003, ADR-0006 and ADR-0009

## Context and problem

STARTX will publish several kinds of artifacts:

- the operator image, its OLM bundle and its catalog;
- the suite release artifacts;
- the Helm charts built from the `lsn-*` forks while upstream has not merged them.

lsn-operator first proposed `quay.io/lasuite`. That name is close to `lasuite`, the
upstream Docker Hub organisation that hosts the official images, and users could take
our artifacts for official ones.

## Considered options

1. A dedicated Quay organisation `quay.io/startx_lsn`.
2. A generic STARTX organisation, `quay.io/startxfr`, with `lsn-*` repositories.
3. `quay.io/lasuite`, with descriptions stating that it is a STARTX project.

For the charts, we also considered OCI on `ghcr.io/startxfr` and GitHub Pages
repositories on each fork.

## Decision

Chosen option 1: every STARTX artifact goes to **one Quay organisation, `quay.io/startx_lsn`**.

| Artifact | Reference |
|---|---|
| Operator image | `quay.io/startx_lsn/lsn-operator` |
| OLM bundle | `quay.io/startx_lsn/lsn-operator-bundle` |
| OLM catalog | `quay.io/startx_lsn/lsn-operator-catalog` |
| Suite releases | `oci://quay.io/startx_lsn/releases/suite:<calver>` |
| Fork charts | `oci://quay.io/startx_lsn/charts/<name>` |

- **Description.** Every repository description states that this is a STARTX project
  built on La Suite numérique, and links to the upstream project.
- **References.** Artifacts are referenced by digest in the suite releases.
- **Upstream images.** They keep coming from their upstream registries, mirrored by
  customers when needed. We republish an app image only when we have to rebuild it.
- **Organisation name.** The Quay organisation is `startx_lsn` (created on 2026-12-07);
  "startx-lsn" is only its display name. Paths always use `quay.io/startx_lsn`.
- **CI credentials.** The robot account `startx_lsn+github` is used by GitHub Actions. `startxfr`
  is a GitHub user account, which has no organisation secrets, so each repository that
  publishes stores the variables `QUAY_USERNAME` and `QUAY_NAMESPACE` (`startx_lsn`) and the
  secret `QUAY_PASSWORD`. Other robot accounts are personal (workstations) and never used in
  CI. Tokens are never committed.

## Consequences

- Good: the name `lsn-` matches the forks and repositories, so nobody confuses our
  artifacts with the official ones.
- Good: a single registry and a single set of credentials for CI and for disconnected mirrors.
- Bad: the credentials are stored once per repository, and must be added to each new fork
  that publishes charts.
- Follow-up: lsn-operator updates its ADR-0003, ADR-0006 and ADR-0009 to use
  `quay.io/startx_lsn`.
