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

## Operator design (recorded in lsn-operator)

The operator structure was designed on 2026-12-07, based on the
[OpenShift readiness analysis](../analysis/openshift-readiness/README.md) and on
ADR-0009 to ADR-0015 of this repository. lsn-operator also uses a `devel` integration
branch, promoted to `main` (`1523130`, 2026-12-07). Its decisions:

| lsn-operator ADR | Decision |
|---|---|
| [ADR-0003](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0003-scaffolding-and-repository-layout.md) | Operator SDK go/v4, API group `lasuite.startx.fr/v1alpha1`, CEL validation, no webhooks in v1alpha1, UBI 9 micro images |
| [ADR-0004](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0004-api-platform-suite-and-app-resources.md) | Cluster-scoped `SuitePlatform` per environment, namespaced `Suite` per tenant, one child resource per app (Docs, Drive, Messages, FileScanner) |
| [ADR-0005](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0005-infrastructure-components.md) | Managed or external components, detected at reconcile time. One CNPG cluster per tenant, OpenSearch shared per platform |
| [ADR-0006](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0006-charts-suite-releases-render-and-apply.md) | Suite releases as versioned OCI artifacts; charts rendered in-process, server-side apply, ordered upgrades |
| [ADR-0007](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0007-identity-keycloak-admin-api.md) | Realm, clients, mappers and ProConnect broker reconciled through the Keycloak Admin API |
| [ADR-0014](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0014-keycloak-database-modes-and-external-levels.md) | Managed Keycloak database: CNPG cluster made by the operator, existing CNPG cluster (any namespace, own role and `Database` only), or external PostgreSQL. External Keycloak: Admin API, or connection only (decided 2026-12-08, API in `v0.3`) |
| [ADR-0008](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0008-platforms-and-exposure.md) | OpenShift and Kubernetes (kind e2e); explicit `openshift` value passed to the charts |
| [ADR-0009](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0009-olm-distribution-and-capability-roadmap.md) | `registry+v1` bundle, AllNamespaces, no OLM dependencies, community publication at level II after W1 |
| [ADR-0010](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0010-environments-and-workload-placement.md) | Several environments on one cluster; placement inherited from platform to component |
| [ADR-0011](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0011-api-versioning-and-conversion.md) | API versioning: `v1alpha1` to `v1beta1` with the same schema and no conversion webhook |
| [ADR-0012](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0012-lighter-placement-below-suite.md) | Lighter placement below the `Suite` level, to keep the CRDs small |
| [ADR-0013](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0013-chart-engine-implementation.md) | Chart engine implementation for `v0.3`: OCI suite releases, Helm render, phased server-side apply, inventory and prune |
| [ADR-0015](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0015-infrastructure-implementation-v0-4.md) | Infrastructure components for `v0.4`: Valkey 8.1 and PostgreSQL 16 pinned, one CNPG cluster per `Suite`, external S3 only (OBC postponed), backups from `v0.8` (decided 2026-12-09) |

Registry for every STARTX artifact: [ADR-0015](ADR-0015-startx-artifact-registry.md).

