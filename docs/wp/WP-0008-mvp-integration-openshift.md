# WP-0008: MVP integration on OpenShift (Docs, Drive, Messages)

- Status: draft
- Owner: Christophe Larue
- Created: 2026-12-07 · Updated: 2026-12-07
- Related: [ADR-0014](../adr/ADR-0014-deployment-waves-and-mvp.md), [WP-0003](WP-0003-openshift-platform-baseline.md) to
  [WP-0007](WP-0007-identity-keycloak-realm.md)

## Objective

One tenant runs Docs, Drive, Messages and file-scanner on an OCP 4.22 SNO cluster and on a compact cluster.
It uses shared infrastructure, a single Keycloak realm, and charts from the forks' `devel` branches. This
is the reference that `lsn-operator` automates.

## Scope

- **In:** everything below, installed on the wave 0 baseline with the charts from WP-0004, WP-0005 and
  WP-0006 and the realm from WP-0007.
  - Shared PostgreSQL databases: docs, yhub, drive, messages, keycloak.
  - Valkey instances: a durable one for yhub, a shared one for the rest.
  - S3 buckets.
  - OpenSearch for Messages.
  - file-scanner: OCI chart, UIDs nulled.
  - Cross-app links: Messages → Drive (`DRIVE_BASE_URL`).
- **Out:** the operator itself, waves 2 and later.

## Tasks

- [ ] Write a values overlay for file-scanner: set the UIDs to `null`, mirror the ClamAV signatures, and set the JWT keys for Docs and Drive.
- [ ] Write the installation sequence and the per-tenant values: domain, buckets, databases, Keycloak clients, Secrets.
- [ ] Check the waffle menu: hide it, or point it at the hosted one.
- [ ] Run an end-to-end scenario on SNO, then on the compact cluster.
- [ ] Record the resource footprint: CPU and RAM per component, PVC sizes.
- [ ] Hand over the findings as input for the `lsn-operator` design: the CRD shape and the managed and external components.

## Done criteria

The scenario passes on both topologies:

1. Log in once and use Docs, Drive and Messages.
2. Attach a Drive file in Messages.
3. Upload an infected test file (EICAR); file-scanner rejects it.

## Upstream contribution

None directly; see WP-0004, WP-0005 and WP-0006.
