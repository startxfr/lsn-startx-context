# WP-0008: MVP integration on OpenShift (Docs, Drive, Messages)

- Status: draft
- Owner: Christophe Larue
- Created: 2026-12-07 · Updated: 2026-12-11
- Target: `v0.12` (2027-03-05), see [WP-0010](WP-0010-release-roadmap.md)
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
- [ ] Run an end-to-end scenario on SNO, then on the compact cluster: the scenario of the Done criteria below (single login, Drive attachment in Messages, EICAR rejected). (moved from lsn-operator WP-0005, 2026-12-11, merged with this task)
- [ ] Record the resource footprint: CPU and RAM per component, PVC sizes.
- [ ] Hand over the findings as input for the `lsn-operator` design: the CRD shape and the managed and external components.
- [ ] Exposure: Routes on OpenShift (verify `spec.tls.externalCertificate` on 4.22), Ingress on kind. (moved from lsn-operator WP-0005, 2026-12-11)
- [ ] Run two `Suite`s (dev and prod) on tainted node pools of one cluster. (moved from lsn-operator WP-0005, 2026-12-11)
- [ ] Wire `identity_sync` in the Messages overlay: the operator writes the Secret `<suite>-messages-identity-sync` (`url`, `realm`, `clientId`, `clientSecret`), and the overlay does not enable it yet. Untested: a `KEYCLOAK_GROUP_PATH_PREFIX` other than `/`, and the TOTP role. (moved from WP-0006, 2026-12-11)

## Done criteria

The scenario passes on both topologies:

1. Log in once and use Docs, Drive and Messages.
2. Attach a Drive file in Messages.
3. Upload an infected test file (EICAR); file-scanner rejects it.

The scenario also passes when driven only by `SuitePlatform` and `Suite` resources, and the dev and prod `Suite`s run on their own nodes, each with its own Keycloak and OpenSearch (both moved from lsn-operator WP-0005, 2026-12-11).

## Open points

- **The file-scanner webhook of Drive is not released.** The route that receives the scanner's verdict (`lasuite.malware_detection.urls`) is the upstream commit `d2e18579`
  "add file-scanner malware webhook endpoint", only on the branch `feat/filescanner-webhook` (image tag `feat-filescanner-webhook`); Drive `devel` (= `main`, `v1.2.0`) does not have it.
  The scan of Drive uploads (done criterion 3) and the Drive part of the file-scanner overlay wait for its release. Wiring and assessment: [WP-0005](WP-0005-drive-chart-openshift.md#malware-scanning-through-file-scanner-assessment-2026-12-09).
- **The scanner calls the applications back** (webhook), and downloads the file from the storage: the same server-to-server question as finding D10 of [WP-0004](WP-0004-docs-chart-openshift.md).
  `webhook_base_url` must not be the public host (the lab's router certificate is self-signed) nor the bare backend Service (`301` to HTTPS, `400` for the Host): it needs the **internal door**
  pattern of the Docs chart (`mediaProxy.internal`: `X-Forwarded-Proto: https` and the public Host) on the Drive chart, or an equivalent, and egress from the scanner to the object storage.

## Upstream contribution

None directly; see WP-0004, WP-0005 and WP-0006.
