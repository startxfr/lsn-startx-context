# WP-0008: MVP integration on OpenShift (Docs, Drive, Messages)

- Status: in progress (2 of 9 tasks ticked with evidence on 2026-12-12; the others have owners and missing pieces, see the check below)
- Owner: Christophe Larue
- Created: 2026-12-07 · Updated: 2026-12-12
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
- [x] Write the installation sequence and the per-tenant values: domain, buckets, databases, Keycloak clients, Secrets.
- [ ] Check the waffle menu: hide it, or point it at the hosted one.
- [ ] Run an end-to-end scenario on SNO, then on the compact cluster: the scenario of the Done criteria below (single login, Drive attachment in Messages, EICAR rejected). (moved from lsn-operator WP-0005, 2026-12-11, merged with this task)
- [ ] Record the resource footprint: CPU and RAM per component, PVC sizes.
- [x] Hand over the findings as input for the `lsn-operator` design: the CRD shape and the managed and external components.
- [ ] Exposure: Routes on OpenShift (verify `spec.tls.externalCertificate` on 4.22), Ingress on kind. (moved from lsn-operator WP-0005, 2026-12-11)
- [ ] Run two `Suite`s (dev and prod) on tainted node pools of one cluster. (moved from lsn-operator WP-0005, 2026-12-11)
- [ ] Wire `identity_sync` in the Messages overlay: the operator writes the Secret `<suite>-messages-identity-sync` (`url`, `realm`, `clientId`, `clientSecret`), and the overlay does not enable it yet. Untested: a `KEYCLOAK_GROUP_PATH_PREFIX` other than `/`, and the TOTP role. (moved from WP-0006, 2026-12-11)

## Check of the tasks, 2026-12-12

Each task was checked against the SNO and lsn-operator as they are now. Ticked only with evidence: 2 of 9.

| Task | State | Evidence | Missing |
|---|---|---|---|
| File-scanner values overlay: UIDs null, ClamAV signatures mirrored, JWT keys for Docs and Drive | Not ticked (partly) | UIDs: the operator runs the scanner with a random UID under `restricted-v2` (v0.8 gate, step 4.1). Keys: the operator creates `<suite>-filescanner-keys` (v0.8 gate, F10). Mirror: the chart has a mirror option (`lsn-file-scanner` `values.yaml`), and the lab does not set it (no mirror in `environments/`). | The mirror of the ClamAV signatures, set on the lab or refused by a recorded decision. |
| Installation sequence and per-tenant values: domain, buckets, databases, Keycloak clients, Secrets | **Ticked** | `environments/openshift/lasuite-dev/allinone/00-suite.yaml` (platform, domain, identity realm, the three buckets under `objectStorage`, app values) and `environments/openshift/demo/manifests/20-suite.yaml`; the sequence is in the lab READMEs (`make demo-deploy`). The operator creates the databases, the Keycloak clients and the Secrets (v0.5 and v0.7 gates). | None for the lab. |
| Waffle menu: hidden, or pointed at the hosted one | Not ticked | No setting in the lab values or in lsn-operator; the name appears only in analysis pages. | A decision (hide or point), then the setting in the Suite values. |
| End-to-end scenario on SNO, then on the compact cluster (merged with the same operator task) | Not ticked (SNO part done) | On the SNO: one login across the apps ([WP-0013](WP-0013-single-sign-on-and-global-logout.md), `v0.6` gate); a Drive file attached in Messages, passed in a browser on the demo for `v0.8.1` (`v0.8` gate, 3.4); an EICAR file reported suspicious on the demo (`v0.8` gate, step 6). The compact cluster is not installed ([WP-0012](WP-0012-openshift-baseline-compact-okd.md), draft). | The run on the compact cluster, with the three done criteria on it. |
| Resource footprint: CPU and RAM per component, PVC sizes | Not ticked | Per-scanner figures only, in the v0.8 study (app 256 MiB, worker 512 MiB, ClamAV 2 GiB requested). Nothing per component for Docs, Drive, Messages, Keycloak or PostgreSQL. | A read-only record on the SNO (`oc get` on the requests and the PVCs), by lsn-assist. |
| Hand over the findings to the lsn-operator design: CRD shape, managed and external components | **Ticked** | lsn-operator [ADR-0014](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0014-keycloak-database-modes-and-external-levels.md) is amended with the lab findings of 2026-12-09; ADR-0018 and ADR-0020 are written from the lab (the SNO and its measurements); the `SuitePlatform` and `Suite` resources run the lab with managed Keycloak and external S3 components. | None. |
| Exposure: Routes on OpenShift (verify `spec.tls.externalCertificate` on 4.22), Ingress on kind (moved from lsn-operator WP-0005) | Not ticked (Routes done) | Routes are live on the SNO: the `v0.8` gate, N7, answers `200` through the router for each app. | The check of `spec.tls.externalCertificate` on 4.22 (named in lsn-operator [ADR-0008](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0008-platforms-and-exposure.md), not run here), and the Ingress on kind. |
| Two Suites (dev and prod) on tainted node pools of one cluster (moved from lsn-operator WP-0005) | Not ticked | The SNO has one node. The lab runs two Suites (`allinone` and `demo`) on it, with no taint. Placement by taints is lsn-operator's design ([ADR-0010](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0010-environments-and-workload-placement.md)), not run. | A multi-node cluster with tainted pools (the compact cluster, WP-0012). |
| `identity_sync` wiring in the Messages overlay (moved from WP-0006) | Not ticked | The overlay (`allinone/00-suite.yaml`) does not enable `identity_sync`. The operator writes the Secret `<suite>-messages-identity-sync` and renders no chart value for it (`internal/identity/clients.go`). | The enable in the overlay or the operator's values, then the sync test of [WP-0006](WP-0006-messages-helm-chart.md). |

Status of this WP: **draft**, with two tasks ticked. Whether it becomes *in progress* is lsn-main's decision; the status is not changed here.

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
