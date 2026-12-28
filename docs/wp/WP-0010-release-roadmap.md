# WP-0010: Release roadmap, December 2026 to December 2027

- Status: ready
- Owner: lsn-main (Claude session, coordination)
- Created: 2026-12-07 · Updated: 2026-12-27
- Related: [ADR-0023](../adr/ADR-0023-release-cadence-from-v0-7.md), [ADR-0017](../adr/ADR-0017-release-cadence-and-versioning.md), [ADR-0014](../adr/ADR-0014-deployment-waves-and-mvp.md),
  [WP-0001](WP-0001-local-kind-environment.md), [WP-0003](WP-0003-openshift-platform-baseline.md),
  [WP-0004](WP-0004-docs-chart-openshift.md) to [WP-0009](WP-0009-messages-configurable-search-index.md),
  lsn-operator [WP-0001 to WP-0006](https://github.com/startxfr/lsn-operator/tree/main/docs/wp)

## Objective

One calendar ties the chart work in the forks, the operator, the CI/CD and publication chain
and the test benches (kind, OCP SNO, OCP compact, OKD). It gives the date, the content and the
gates of every release up to `v1.3` (and `v2.0.0`, only if an incompatible API change is needed), and places waves W0 to W3 in it.

## Scope

- In: the release calendar, the content of each minor mapped on existing WPs, the dated
  prerequisites, the risks, and the workstream drivers.
- Out: the content of the WPs themselves, owners (they stay with each WP), and any upstream
  pull request (rule R6).

## Calendar

Operator releases, 2026–2027. Cadence and gates: [ADR-0023](../adr/ADR-0023-release-cadence-from-v0-7.md); versioning schemes: [ADR-0017](../adr/ADR-0017-release-cadence-and-versioning.md). Replanned on 2026-12-10, see the notes.

| Phase | Period | Rhythm |
|---|---|---|
| A. Operator MVP | 2026-12-07 to 2026-12-18 | minors as fast as the gates pass |
| B. Platform to v1.0 | 2026-12-21 to 2027-03-26 | 1 minor every 2 weeks, patches on demand |
| C. v1 quarterly | 2027-03-29 to 2027-12-31 | 1 minor every 3 months, patches on demand |

In the columns **Operator** and **Charts and platform**, `lsn-progress` reads the WPs a release cites: `operator WP-NNNN` is a lsn-operator WP, `socle WP-NNNN` a lsn-socle WP, a bare `WP-NNNN` a WP of this repository, and `hand-over WP-NNNN` is a pointer to a WP that was taken over (shown, not counted).

| Release | Date | Milestone | Operator | Charts and platform | Bench gate |
|---|---|---|---|---|---|
| `v0.1` | 2026-12-08 | Released 2026-12-08 (planned Fri 2026-12-11, 3 days early) | Scaffold and API types, no reconciliation: `operator-sdk init`; the six `v1alpha1` kinds (`SuitePlatform`, `Suite`, `Docs`, `Drive`, `Messages`, `FileScanner`) and their shared structs, with CEL validation; empty `SuitePlatform` and `Suite` controllers; Makefile, CI, kind e2e (operator WP-0001). Git tag only, no image published | WP-0001 (kind) starts; WP-0003 starts, SNO lab ordered | CI, kind |
| `v0.2` | 2026-12-08 | Released 2026-12-08 (planned Fri 2026-12-18, 10 days early) | Controllers and conditions, e2e on kind; automated release (tag, build, changelog) of the linux/amd64 image (other architectures on demand), the OLM bundle and the FBC catalog image (channel `candidate-v0`) on `quay.io/startx_lsn`; operator WP-0001 done | | CI, kind |
| `v0.3` | 2026-12-08 | Released 2026-12-08 (planned Wed 2026-12-23, 15 days early) | Chart engine (operator WP-0002): suite release (OCI, calendar version), render, server-side apply, inventory and prune, `pre`/main/`post` Job phases, drift correction; Docs on kind with hand-written Secrets, chart pulled by digest from `quay.io/startx_lsn/charts/docs` (delivered 2026-12-08); identity API: Keycloak database modes and external Keycloak levels, identity user guide (operator ADR-0014, added 2026-12-08; controller in `v0.5`) | Docs chart from `lsn-docs` `devel` on kind (WP-0004) | CI, kind |
| `v0.4` | 2026-12-09 | **Released 2026-12-09** (planned Wed 2026-12-30, 21 days early) | Infrastructure components: CNPG, Valkey, external S3 (ObjectBucketClaim postponed, user decision of 2026-12-09, operator ADR-0015) (operator WP-0003). Done, see the notes. | SNO lab up, baseline on SNO (WP-0003); dev environment of [ADR-0021](../adr/ADR-0021-dev-environment-naming.md) | CI, kind, **SNO** (from the STARTX catalog, upgrade from the previous minor) |
| `v0.5` | 2026-12-09 | **Released 2026-12-09** (planned Fri 2027-01-08, 30 days early) | Identity: Keycloak, realms, clients (operator WP-0004). Done, see the notes. ProConnect moved to `v0.6`, then to `v0.8` (user decisions, 2026-12-09): `v0.5` ships in private mode (local accounts). The hand-made realms of `lasuite-dev` are recreated by the operator at the `v0.5` gate. The S3 backup of the Keycloak database moved to `v0.8` (user decision, 2026-12-09), with the other CloudNativePG backups; it needs the Barman Cloud plugin as a cluster prerequisite. Target was as early as possible, 2027-01-08 was the ceiling | Realm template (WP-0007); Docs on SNO | CI, kind, SNO |
| `v0.6` | 2026-12-10 | **Released 2026-12-10** (planned Fri 2027-01-15, five weeks early), W0 done, operator MVP | Single sign-on and global logout across the apps of a `Suite` ([WP-0013](WP-0013-single-sign-on-and-global-logout.md), [ADR-0022](../adr/ADR-0022-single-sign-on-and-global-logout.md)); OpenSearch shared per platform (operator WP-0003 done); prerequisite checks as `SuitePlatform` conditions (cert-manager, and the issuer for the TLS of the Keycloak Ingress, done in lsn-operator `eb8e273`; the LoadBalancer check moved to `v0.8`). Done, see the notes. Known limitation: one sign-out ends **all** the sessions of the user in an app, not only the one that signed out (C5, the `sid` of django-lasuite; the fix is in a fork and in no image, ADR-0022). Drive and Messages are still rendered by hand from their charts until `v0.7` | W0 platform complete on SNO: AWS NLB for inbound TCP (MetalLB L2 cannot work on AWS, it is tested on the compact cluster, from `v0.12`), user workload monitoring (WP-0003); Drive chart (WP-0005) | CI, kind, SNO |
| `v0.7` | 2026-12-10 | **Released 2026-12-10** (planned Fri 2026-12-18, 8 days early; operator WP-0005 S0–S7, [operator ADR-0017](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0017-suite-composition.md)) | Suite composition, Drive and Messages managed by the `Suite`, cross-app wiring (operator WP-0005 S0–S7) | Messages chart and search index (WP-0006, WP-0009) | CI, kind, SNO |
| `v0.8` | 2026-12-10 | **Released 2026-12-10** (planned Fri 2027-01-08, 29 days early; operator WP-0005 S0–S6) | FileScanner; NetworkPolicies for the `Suite` namespaces; wave 1 apps complete (operator WP-0005) | | CI, kind, SNO |
| `v0.10` | Fri 2027-02-05 | **Released 2026-12-12** (planned Fri 2027-02-05, 55 days early; operator `v0.10.0`, see the gate page) | Folded in from `v0.9` (user decision of 2026-12-12: no `v0.9.0` final; `v0.9.0-rc.1` stays the only `v0.9` tag). From `v0.9`: `Messages` inbound through the platform LoadBalancer, with the check on the Messages resource that its inbound `Service` gets an address (moved from `v0.6`; no API says that a cluster has a LoadBalancer implementation, so the signal is that address), the `pymta` TLS restart, relay and `technicalDomain` (operator WP-0011). From `v0.10`: safe upgrades: `upgradeFrom` and `minOperatorVersion` enforced, downgrade refused; CloudNativePG backups with the Barman Cloud plugin, which is a cluster prerequisite (the Keycloak database included, moved from `v0.5`); backup before an upgrade; ordered app upgrades, and the Keycloak database backup (operator WP-0007). Security, already in `devel` (operator WP-0012, fixed in `v0.10`): C1b (service account token Secrets), C3 (the Suite owns the release source of its apps), C4 (the backup gate decided from `status.upgrade`), C7 (the LoadBalancer policy of the inbound SMTP Service only). Security, before the final `v0.10.0` (operator WP-0013): B1-min (the check after rendering, for pods and volumes), B1-psa (Pod Security labels on every `Suite` namespace), E1 (production logger), E2 (read-only root filesystem). One row, because the `v0.10` code was done before the `v0.9` gate and the model has only `main` and `devel`; the gate page of this row is `v0.10-gate.md`. | Messages chart, inbound part (moved to operator WP-0011) | CI, kind, SNO |
| `v0.11` | Fri 2027-02-19 | Released 2026-12-21 (planned Fri 2027-02-19, 60 days early). `v0.11.0` is on `e93db67f`, with suite release `2027.1.0-alpha.15`, after `v0.11.0-rc.1` and `v0.11.0-rc.2`. Patches, all on 2026-12-22: `v0.11.1` (`35d2b233`), `v0.11.2` (`816141b2`) and `v0.11.3` (`dd1fb9d8`). `v0.11.4` was released on 2026-12-27, see the notes of 2026-12-26 and 2026-12-27/28 | Shipped in `v0.11.0`. Security, decided by the user on 2026-12-13, in this order: C5 (operator WP-0012: release by digest, steps 1 and 2) and F1 (signature check); the access model, A1 to A4 and B6 (operator [ADR-0028](https://github.com/startxfr/lsn-operator/blob/devel/docs/adr/ADR-0028-access-model-rbac-enrolment-and-delegation.md), accepted by the user on 2026-12-13; operator WP-0013, and operator WP-0012 W1 for B6: operator RBAC, delegation roles, Secrets cache, `SuitePlatform` guardrails, release repositories of standalone apps); B1 (value allowlist, operator WP-0013); N1 (NetworkPolicy peers, operator WP-0013); D1-os (Keycloak over HTTPS through the service-serving certificate, operator WP-0013); D3 (initial master admin lifecycle, operator WP-0013); D5 (isolation per `Suite` of external data, operator WP-0013; its first slice came on lsn-operator `devel` at `473db86`: a new database backs up to a bucket of its own with no path, the key must open it, a database that backs up under a prefix keeps running with the condition `BackupBucketShared`; see [Backups of the databases](https://github.com/startxfr/lsn-operator/blob/devel/docs/user-guide/upgrading.md#backups-of-the-databases); the operator never moves a database that runs, the manual migration is in the guide); the small items of operator WP-0012; N2-min, the egress policy that blocks the cloud metadata address (operator WP-0013). Not shipped, still open: ProConnect (operator WP-0008, moved from `v0.5` to `v0.6`, `v0.8` and `v0.11`). `v0.11` does not configure it: a `Suite` in public-sector mode runs as a private realm and shows the warning `ProConnectNotConfigured`. The brokering against a fake identity provider and the real ProConnect account test wait for DataPass, which the user starts later (rule: no real ProConnect account while Keycloak is HTTP). Grist (lsn-operator ADR-0031 and operator WP-0014): `v0.11.0` carries the API only, the kind `Grist` and `Suite.spec.apps.grist`, and `v0.11.1` adds the warning condition `GristNotAvailable` (reason `FeatureDisabled`) on a `Suite` that enables it. The controller and the flag `--enable-grist`, off by default, are on `devel` since 2026-12-22 and in no tag, so no `v0.11.x` runs Grist; `v0.11.4` carries one fix and not Grist. The one-off exception to [ADR-0023](../adr/ADR-0023-release-cadence-from-v0-7.md) of 2026-12-20 (Grist in a `0.11.x` patch) is not used yet. | ProConnect integration (operator WP-0008), open. Grist: the chart and the community image in the fork `startxfr/lsn-grist-core` (lsn-startx-context WP-0014, draft) are not done: the fork side is open | CI, kind, SNO |
| `v0.12` | Fri 2027-03-05 | | The chart-engine follow-ups (`spec.chart` overrides, HTTP chart repositories, watches on Routes and monitors); the "before `v1.0`" hardening: Keycloak resources, admin console, CA rotations (operator WP-0010 for the hardening, operator WP-0002 for the chart engine, operator WP-0005 for the HTTP chart repositories). The initial admin lifecycle (operator WP-0013 D3) and the Keycloak TLS on OpenShift (operator WP-0013 D1-os) moved to `v0.11`. Security (operator WP-0013, audit of 2026-12-12), moved to `v0.12`: B2 (exposure), B3 (admission policies), B1-psa-2 (Pod Security restricted, with the charts), D1-k8s (Keycloak over HTTPS with the platform issuer), N2 (the full egress design); and B4, B5, N3 to N5, D2, D4, D6 to D8, E3 to E7, F2, F3, and the SecNumCloud and ANSSI file (G) | The OpenShift baseline on OKD 4.22 as a single node on AWS and on a compact 3-node OpenShift cluster (set up in January 2027, user decision of 2026-12-09), tracked in socle [WP-0002](https://github.com/startxfr/lsn-socle/blob/main/docs/wp/WP-0002-okd-sno-and-compact-cluster.md) (hand-over [WP-0012](WP-0012-openshift-baseline-compact-okd.md)); MVP integration ([WP-0008](WP-0008-mvp-integration-openshift.md)) | CI, kind, SNO, compact, OKD |
| `v1.0.0-rc.1` | Fri 2027-03-19 | | API `v1beta1` (same schema as `v1alpha1`, no webhook), channel `stable`, bundle validation and scorecard in CI, community pull request content ready (operator WP-0006) | Baseline on the compact cluster and OKD, socle [WP-0002](https://github.com/startxfr/lsn-socle/blob/main/docs/wp/WP-0002-okd-sno-and-compact-cluster.md) (hand-over [WP-0012](WP-0012-openshift-baseline-compact-okd.md)), from `v0.12` | CI, kind, SNO, compact, OKD |
| `v1.0.0` | Fri 2027-03-26 | **W1 done** | Published in the STARTX catalog (`quay.io/startx_lsn/lsn-operator-catalog`, channel `stable-v1`), capability level II | | all |
| `v1.1` | Fri 2027-06-25 | W2 starts | People and Keycloak claims; menshen and find on OpenShift; scheduled CloudNativePG backups and restore into a new `Suite`; Keycloak day-2 changes and scaling (level III); managed object storage through `ObjectBucketClaim` (ODF, operator WP-0009), postponed from `v0.4` (operator ADR-0015) and from `v0.12` by the user's decision of 2026-12-13 | | all |
| `v1.2` | Fri 2027-09-24 | **W2 done** | Meet and LiveKit (the exposure ADR comes first); operator metrics, `ServiceMonitor`, alerts and dashboards (level IV) | | all |
| `v1.3` | Fri 2027-12-17 | W3 | Conversations, Dictaphone, Collabora (dedicated SCC), ClamAV for Messages | | all |
| `v2.0.0` | no date | Only if needed | API `v1`, only for an incompatible API change; an ADR decides it ([ADR-0023](../adr/ADR-0023-release-cadence-from-v0-7.md), lsn-operator ADR-0011) | | all |

Patches (`0.y.x`, `1.y.z`) carry fixes, a new suite release, chart and image bumps and evolutions of existing apps, with no API change and no user action ([ADR-0023](../adr/ADR-0023-release-cadence-from-v0-7.md)). They are cut on demand, have no release candidate and are not in this table. Their gate is a green CI on the tagged commit, with no SNO gate (amendment of 2026-12-10 of ADR-0023; the re-tag of the tested images and a nightly run on `devel` are planned). From `v0.11.4`, the patch of a released minor can be cut from a branch `release/X.Y` made from `main` (lsn-operator ADR-0032, published with the `release/0.11` branch). Only `lsn-main` pushes that branch, through `lsn-push --approved` (rule R3, [docs/rules.md](../rules.md)), and a guard job checks the branch and the catalog before the release approval. Channels are `candidate-v0` up to `v0.x`, then `stable-v1` (opm semver template, lsn-operator ADR-0009).

## Before moving the SNO to `v0.11` (draft)

**Done.** B9, the final part of the gate (the user's go of 2026-12-21), ran on 2026-12-22 and stopped that morning ([gate page](../../environments/openshift/lasuite-dev/v0.11-gate.md)): a local e2e run deleted the platforms and `Suite`s of the lab. The lab was rebuilt from `v0.11.2` ([record](../../environments/openshift/lasuite-dev/v0.11.2-rebuild.md), commit `42705d5`), then upgraded by OLM to `v0.11.3` on 2026-12-23 ([record](../../environments/openshift/lasuite-dev/2026-12-23-operator-v0.11.3.md), commit `fa3a585`). The draft below is kept as history.

**Draft of 2026-12-18**, written by lsn-assist from the lsn-operator user guide at `473db86` (`docs/user-guide/upgrading.md`, `onboarding.md`), before `v0.11` is released and before D1 lands. It is a list to check, not a procedure that was run: nothing here was tried on the lab. Every cluster step is a user or lsn-main action, read first, announced to lsn-main (lab change discipline). Line numbers are those of `upgrading.md` at `473db86`, so each statement can be checked against its source.

Lab namespaces, as they already appear in this repository: `lasuite-dev` (the platform `dev`), `lasuite-dev-allinone` (the `allinone` `Suite`), `lasuite-dev-docs`, `lasuite-dev-drive` and `lasuite-dev-messages` (the dev `Suite`s), and the namespaces of the `demo` platform and `Suite` (placeholders in `environments/openshift/demo/manifests`). `lasuite-dev-upgrade` was deleted on 2026-12-13.

1. **Enrol every namespace before the operator moves** ([Before `v0.11`: enrol the namespaces](https://github.com/startxfr/lsn-operator/blob/devel/docs/user-guide/upgrading.md#before-v011-enrol-the-namespaces), lines 11 to 28; [Onboard a team](https://github.com/startxfr/lsn-operator/blob/devel/docs/user-guide/onboarding.md)). Enrol each namespace that holds a `Suite`, a platform, an app without a `Suite`, or a CloudNativePG cluster that a platform references, with `hack/onboard-namespace.sh --operator-namespace <operator-namespace> --all` (review the pairs it prints), then `--all --apply`. Without it every `Suite` reports `NamespaceNotEnrolled` or `NamespaceNotManaged` and nothing is applied; what runs keeps running (line 23).
2. **Every `Suite` on a release signed from `main`** ([The signature of the releases](https://github.com/startxfr/lsn-operator/blob/devel/docs/user-guide/upgrading.md#the-signature-of-the-releases), line 100): from `v0.11` the operator verifies the signature of every suite release it reads. `allinone` is on `2027.1.0-alpha.12`, which its manifest says was republished from `main` and signed on 2026-12-13; the release of each dev `Suite` and of the `demo` `Suite` was not read for this draft.
3. **On the `SuitePlatform`** ([Upgrading the operator to v0.11: NetworkPolicies](https://github.com/startxfr/lsn-operator/blob/devel/docs/user-guide/upgrading.md#upgrading-the-operator-to-v011-networkpolicies), lines 420 to 444): name the namespace of CloudNativePG in `cloudNativePGNamespace` and the one of the OpenSearch operator in `openSearchOperatorNamespace`, read from an object that only the cluster admin or OLM writes (the guide shows how, lines 424 to 435); a wrong name cuts the operator off from the PostgreSQL pods without a visible error on the apps. Until they are set the peer stays open and the platform shows `CloudNativePGNamespaceNotSet`.
4. **The egress policy** (same section, lines 436 to 444): every `Suite` namespace gets `<suite>-egress-no-metadata` and the platform namespace `<platform>-platform-egress-no-metadata`, which allow everything except the cloud metadata addresses. A namespace that already has an egress policy keeps it and shows `EgressPolicyByAdmin`. Check the CNI of the target cluster against the paragraph on Cilium before the upgrade (the guide documents it and does not test it).
5. **The S3 services**: if the platform sets `spec.allowedS3Endpoints`, it must name AWS S3 too; unset, only AWS is allowed for the backups (lines 257 to 264). The lab buckets must exist before the `Suite` that uses them (line 311). See [../../environments/openshift/s3/README.md](../../environments/openshift/s3/README.md).
6. **A database backup, if one is wanted on the lab**: a new database names a bucket of its own and no path ([../../environments/openshift/s3/backup-bucket.md](../../environments/openshift/s3/backup-bucket.md), section "From `v0.11`"). The upgrade-test `Suite` was a `v0.10` record and is not to be applied as it stands.
7. **The values of the lab `Suite`s** against the allowed keys of the suite release (`ValueNotAllowed`, [ADR-0029](https://github.com/startxfr/lsn-operator/blob/devel/docs/adr/ADR-0029-allowlist-of-user-values-in-the-suite-release.md)): a value that is not allowed is ignored and the app keeps running, per the troubleshooting page. Not compared yet.
8. **New buckets, retire the old shared one** (decision of the user, 2026-12-18): the lab moves to a bucket per database anyway, so the new buckets get names that appear in no repository (the real names stay in the user's local file `~/.config/lsn/s3-lab.env`, read by the lab S3 scripts, see [../../environments/openshift/s3/README.md](../../environments/openshift/s3/README.md)), and the old shared backup bucket is retired. This cluster and AWS step belongs to the user and lsn-main; the guide says how an old prefix is moved (`upgrading.md` lines 383 to 404).
9. **D1** (Keycloak over HTTPS and its ADR): to add here when D1 lands in lsn-operator `devel`.

## Tasks

Prerequisites for the user:

- [x] By 2026-12-10 (before `v0.1`): give the go-ahead to start the operator scaffold
      (given 2026-12-07; lsn-operator `v0.1.0` tagged 2026-12-08, CI and kind e2e green).
- [x] Create the Quay organisation `startx_lsn` and the CI robot account `startx_lsn+github`
      (done 2026-12-07).
- [x] By 2026-12-16 (before `v0.2`, the first release that publishes images): store the robot
      credentials on `startxfr/lsn-operator` and on each fork, as described in
      [ADR-0015](../adr/ADR-0015-startx-artifact-registry.md) (done 2026-12-07 on lsn-operator and the six forks).
- [x] First half of December: provision the AWS account and the SNO lab
      ([WP-0003](WP-0003-openshift-platform-baseline.md)), so that `v0.4` can pass its SNO gate
      (SNO 4.22.24 up and the baseline installed on 2026-12-08).
- [x] By 2026-12-16: assign the "charts and identity" workstream (WP-0004 to WP-0009), since
      `v0.3` (2026-12-23) already needs the Docs chart from `lsn-docs` `devel` (WP-0004).

Roadmap tasks:

- [x] Create the GitHub release milestones and attach the WPs (done 2026-12-08 on `startxfr/lsn-operator`:
      `v0.3` to `v0.8`, `v1.0.0-rc.1`, `v1.0.0`, due dates from the table above, descriptions linking
      this WP). No milestones for the waves `W0` to `W3` (user decision): a wave ends with a release
      milestone (`v0.6`, `v1.0.0`, then `v1.3` and `v2.0.0`, created when they come closer).
- [ ] Publish the compatibility matrix (operator minor, suite release, chart versions) with each minor.
      It lives in lsn-operator
      [docs/compatibility.md](https://github.com/startxfr/lsn-operator/blob/devel/docs/compatibility.md)
      (user decision of 2026-12-08), updated in the release-prep commit of each release; rows for
      `v0.1.0` and `v0.2.0` added on 2026-12-08. Stays open as a recurring task.
- [ ] Compact cluster and OKD 4.22 ready for `v0.12` (2027-03-05; `v1.0.0-rc.1` keeps them in its bench gate). User decision of 2026-12-09: OKD is a single node on AWS, the compact 3-node cluster is set up in January 2027, no urgency.
- [x] Decide the `v1alpha1` to `v1beta1` conversion in lsn-operator ADR-0011, before `v1.0.0-rc.1`
      (2027-03-19). Direction: same schema, both versions served, `v1beta1` stored, conversion
      strategy `None`, storage migration at operator start-up, `v1alpha1` removed in `v1.1` or later.
- [ ] ADR on Meet/LiveKit exposure (MetalLB vs `hostnetwork-v2`), accepted before the Meet and LiveKit
      work of `v1.2` starts (after `v1.1`, 2027-06-25).
- [x] GitHub milestones: create `v0.9` to `v0.12` and `v1.1` to `v1.3`, and move the due dates of the
      existing `v0.7`, `v0.8`, `v1.0.0-rc.1` and `v1.0.0` to this calendar (lsn-main, with the user's OK).
      Done 2026-12-10 on `startxfr/lsn-operator`; the milestones of the released `v0.4` to `v0.6` are closed.
- [ ] After `v1.0.0` (2027-03-26): decide, topic by topic, which chart changes go upstream (rule R6).
- [ ] After `v1.0.0`: the user opens the `community-operators-prod` pull request by hand.
- [ ] Review the calendar at each minor ([ADR-0023](../adr/ADR-0023-release-cadence-from-v0-7.md)); record changes in this WP.
      Review of 2026-12-12: `v0.9` folded into `v0.10` (user decision; see Notes). The `v0.10` date stays on 2027-02-05. No other date changed.
      Review of 2026-12-27 (`v0.11` minor, released 60 days early): no date changed; `v0.12` stays Fri 2027-03-05.

## Check of the open tasks, 2026-12-12

Each open task of the list above was checked against the repositories. One is proposed for a tick; the others stay open, with the reason.

| Task | Proposal | Evidence |
|---|---|---|
| Decide the `v1alpha1` to `v1beta1` conversion (lsn-operator ADR-0011) | **Ticked** | ADR-0011 is accepted (2026-12-07); its decision is option 1 (same schema, conversion `None`, the operator migrates), the direction of this task. |
| Publish the compatibility matrix with each minor | Open (recurring) | The matrix lists `v0.8.0`, `v0.8.1` and `v0.9.0-rc.1` (on `2027.1.0-alpha.11`), updated by the release-prep commit `e0a4f52`. The `v0.9` row is final only with its tag. |
| Compact cluster and OKD 4.22 ready for `v0.12` | Open | [WP-0012](WP-0012-openshift-baseline-compact-okd.md) is a draft. lsn-socle's OKD and compact code is done offline (its report `1e4511d`); nothing is installed on a compact cluster. The user decided that the 3-node cluster is set up in January 2027. |
| ADR on Meet and LiveKit exposure (MetalLB or `hostnetwork-v2`) | Open | No such ADR exists in `docs/adr/` of either repository. |
| After `v1.0.0`: decide topic by topic which chart changes go upstream (R6) | Open (after `v1.0.0`) | The candidates are recorded in [WP-0011](WP-0011-upstream-contributions.md) since 2026-12-12; the decisions come after `v1.0.0`. |
| After `v1.0.0`: the user opens the `community-operators-prod` pull request | Open (after `v1.0.0`) | Named in lsn-operator [WP-0006](https://github.com/startxfr/lsn-operator/blob/main/docs/wp/WP-0006-olm-packaging-and-publication.md). |
| Review the calendar at each minor | Open (recurring) | The `v0.9` review is recorded in the Notes of 2026-12-12. The next review is at the `v0.10` minor. |

## Workstreams

Who drives each one. Owners of the WPs are set in the WPs, not here.

| Workstream | WPs | Driven by |
|---|---|---|
| Coordination, final say | all | lsn-main |
| Kind bench, OpenShift baseline | WP-0001, WP-0003, WP-0012 | lsn-assist |
| Operator, CI/CD, publication | operator WP-0001 to WP-0006 | lsn-operator |
| Charts and identity in the forks | WP-0004 to WP-0009 | Christophe Larue (assigned 2026-12-07) |

## Done criteria

- `v1.0.0` is released on 2027-03-26, within a week, with all its gates passed.
- Every release in the table has its date, its gates and its milestone recorded in GitHub.
- The calendar in this WP matches the releases actually cut.

## Upstream contribution

None in this WP. Chart changes go upstream only after `v1.0.0`, by team decision (rule R6),
and the pull requests are opened by hand (rule R5).

## Risks

- The operator MVP has about five weeks, two of them holidays. `v0.3` and `v0.4` can slip by
  a week around Christmas and New Year. This is accepted.
- The SNO lab is needed from `v0.4`. If it is late, minors from `v0.4` wait for their gate.
  (The lab was up in time: the `v0.4.0` gate passed on 2026-12-09.)
- The compact cluster and OKD are needed by `v0.12` (2027-03-05) and stay in the bench gate of `v1.0.0-rc.1`. If they are late, `v1.0.0` moves. The location of the compact cluster is still open ([WP-0012](WP-0012-openshift-baseline-compact-okd.md)); MetalLB L2 needs it off AWS.
- The ADR on LiveKit exposure must be accepted before the work of `v1.2` starts, or Meet and LiveKit start late.
- ProConnect (`v0.11`) depends on the DataPass procedure, whose delay is not under our control; it is started early so that the review does not hold `v0.11`.
- No conversion webhook is needed as long as `v1beta1` keeps the `v1alpha1` schema. Breaking
  field changes must therefore land during `0.x`; a webhook is only considered for API `v1`.
- The `community-operators-prod` review is external and its delay is not under our control.

## Notes

- 2026-12-12: v0.9 folded into v0.10 (user decision). There will be no `v0.9.0` final; `v0.9.0-rc.1` stays the only `v0.9` tag, and it runs on the SNO since 2026-12-12 ([record](../../environments/openshift/lasuite-dev/2026-12-12-operator-v0.9.0-rc.1.md)). `v0.10.0-rc.1` comes from the current `main`; then one lab gate covers the `v0.9` and `v0.10` items (the gate page is `v0.10-gate.md`, untracked until its run); then `v0.10.0`. The release table has one `v0.10` row, with the date kept on 2027-02-05 (to change only on lsn-main's word). It carries the `v0.9` content, because the `v0.10` code was done before the `v0.9` gate and the model has only `main` and `devel`. The `v0.9` row is removed.
- Progress and calendar review, 2026-12-12 (state of 2026-12-11 and 12, UTC; recorded for lsn-main):
  - `v0.8.1` is released (2026-12-10); its note is in the release list above. On 2026-12-11 both lab `Suite`s moved to suite release `2027.1.0-alpha.9` on operator `v0.8.1`.
  - Suite releases of `v0.9`: the user decided on 2026-12-11 on two releases, `2027.1.0-alpha.10` (Docs re-scan capability) then `2027.1.0-alpha.11` (Drive re-scan capability, `drive-backend` `1.2.0-startx.4`). lsn-operator defines both in its release files (`d444d06`, `9525cc5`). Correction of the same day: lsn-operator's release-prep commit `e0a4f52` (`chore(release): prepare v0.9.0-rc.1`) lists `v0.9.0-rc.1` on suite release `2027.1.0-alpha.11` in its compatibility matrix; there is no tag yet. Whether the rc is tagged and the suite releases are published is to confirm with lsn-operator. lsn-main's `68fbc83` records the move of both lab `Suite`s to `2027.1.0-alpha.11`.
  - `v0.9` work in devel (lsn-operator): the kind end-to-end test of the Messages mail (`579e04b`), the spam filter run as a non-root user on Kubernetes (`6b0d2c2`), the Drive re-scan every 20 minutes (`1e688c5`), the Docs and Drive re-scan CronJobs (`993109a`, `01f05cd`), the user guide for a scanner outage (`9ed6053`), the relay that checks its TLS certificate by default (`6a98f3a`) and its user guide (`71ba408`). In lsn-startx-context: the `v0.9` gate draft (untracked until the run), [ADR-0026](../adr/ADR-0026-drive-rescans-suspicious-items.md) for the Drive re-scan, and the upstream candidates of [WP-0011](WP-0011-upstream-contributions.md).
  - First lsn-socle run on AWS (2026-12-11, 01:17 UTC): an OpenShift 4.22 single node in `eu-north-1`, installed by the collection in 40 minutes (lsn-socle report `1e4511d`). Findings: the GitOps chart test, run on the published chart as the role installs it, found three faults before the first apply; an offline test found an OKD checksum expression that never matched; an install guard refused a second concurrent start; teardown is now checked by tag. These feed lsn-socle [WP-0001](https://github.com/startxfr/lsn-socle/blob/main/docs/wp/WP-0001-aws-ipi-sno-and-prerequisites.md) and the compact-cluster work of [WP-0012](WP-0012-openshift-baseline-compact-okd.md).
  - Calendar review at `v0.9` (the review task above, [ADR-0023](../adr/ADR-0023-release-cadence-from-v0-7.md)): the code of the `v0.9` items is in devel, as listed above. lsn-operator confirms code-complete in its WP-0011, whose boxes stay open until the gate. The gate (`v0.9-gate.md`, untracked) waits for the user's prerequisites: the SES identity with Easy DKIM in `eu-north-1`, the MX record and its address, and the user's SNO login for the gate steps. **No date change is proposed**: `v0.9` stays on Fri 2027-01-22.
- Releases done:
  - `v0.1.0`: tagged 2026-12-08, 3 days ahead of plan. CI and kind e2e green.
  - `v0.2.0`: released 2026-12-08, 10 days ahead of plan. Signed tag; images, bundle and catalog on
    `quay.io/startx_lsn`, with cosign signatures and SPDX attestations checked by the release run.
    Installed through OLM from the STARTX catalog (channel `candidate-v0`) on the SNO lab (OpenShift
    4.22.24, [WP-0003](WP-0003-openshift-platform-baseline.md)): CSV Succeeded, `SuitePlatform` `prod`
    Available, and `lasuite-prod` adopted with a label only, the RHBK objects untouched. The operator
    stays installed for the `v0.3` OLM upgrade test.
  - `v0.3.0-rc.1`: tagged 2026-12-08 (pre-release). OLM upgrade gate on the SNO lab from `v0.2.0`
    (InstallPlan `install-xpsxc`, automatic approval kept by the user): CSV Succeeded, `SuitePlatform`
    `prod` Available. The first CI e2e run found that the `ubi-micro` image had no CA bundle (first
    HTTPS call of the operator, to fetch the suite release); fixed before the tag.
  - `v0.3.0`: released 2026-12-08 (signed tag 23:30Z, GitHub release 23:34Z), 15 days ahead of plan.
    Chart engine, suite release `2027.1.0-alpha.2` (`charts/docs` `6.1.1-startx.5`), Docs deployed by
    the operator and checked end to end in the kind CI e2e (sign-in, media through the proxy, WebSocket
    through the internal door); identity API of lsn-operator ADR-0014 (breaking: `identity.clients`).
    Digests: `lsn-operator@sha256:61f426ac…`, `lsn-operator-bundle@sha256:f2ad8c90…`,
    `lsn-operator-catalog@sha256:d464fa34…`. SNO lab upgraded `v0.3.0-rc.1` → `v0.3.0` (InstallPlan
    `install-jgk9k`): CSV Succeeded, `SuitePlatform` `prod` Available. The operator does not deploy Docs
    on the lab yet; the Docs chart itself runs there (WP-0004).
  - `v0.4.0-rc.1`: tagged 2026-12-09 (pre-release). SNO lab upgraded `v0.3.0` → `v0.4.0-rc.1` through OLM
    (InstallPlan `install-fcnpk`).
  - `v0.4.0`: released 2026-12-09, 21 days ahead of plan (due 2026-12-30). Signed tag `v0.4.0` on
    lsn-operator `266e3ad`; release run 48259570129, attempt 2 (attempt 1 failed on a GitHub API 502).
    [GitHub release](https://github.com/startxfr/lsn-operator/releases/tag/v0.4.0) with `install.yaml`,
    `catalog.yaml` and three SBOMs. Images on `quay.io/startx_lsn`, signed with cosign (keyless):
    `lsn-operator@sha256:525c33af…`, `lsn-operator-bundle@sha256:236adbd2…`,
    `lsn-operator-catalog@sha256:dd8d43d7…`.
    - Content (lsn-operator ADR-0015): a `Suite` provides PostgreSQL (CloudNativePG, `verify-full`),
      Valkey (cache and durable) and external S3 (`HeadBucket`, `ListBucket` and `GetBucketCORS` checks),
      and writes the connection Secrets `<suite>-<app>-<connection>`. `InfrastructureReady` gates
      `Available`. OpenSearch is only reported; it comes in `v0.6`.
    - SNO gate: OLM upgrade `v0.4.0-rc.1` → `v0.4.0` (InstallPlan `install-fhvr2`, channel `candidate-v0`).
      The `lasuite-dev` environment of [ADR-0021](../adr/ADR-0021-dev-environment-naming.md) is up:
      `SuitePlatform` `dev` and the `Suite`s `docs`, `drive` and `messages`, all Available. The operator
      deploys Docs. Drive (chart `1.2.0-startx.3`) and Messages (chart `0.1.0-startx.6`) are installed by hand
      on the Secrets of their `Suite` until `v0.7`. The user signed in for real on the three apps, and
      the Messages search works.
    - kind: CI e2e green, with Docs deployed on the infrastructure of a `Suite`.
    - lsn-operator WP-0003 step 9 is ticked; that WP stays in progress for the `v0.6` part.
  - `v0.4.1`: released 2026-12-09, a patch (user decision) for the reachable vulnerability GO-2026-6974 in
    OpenTelemetry sdk `v1.45.0`, which `v0.4.0` carried. Signed tag `v0.4.1` on lsn-operator `78cdafc`;
    release run 48303422584. [GitHub release](https://github.com/startxfr/lsn-operator/releases/tag/v0.4.1)
    with `install.yaml`, `catalog.yaml` and three SBOMs. Images on `quay.io/startx_lsn`, signed with cosign
    (keyless): `lsn-operator@sha256:fb834805…`, `lsn-operator-bundle@sha256:3caf0cb0…`,
    `lsn-operator-catalog@sha256:e98d3d43…`.
    - Content: Go 1.26.12 and OpenTelemetry `v1.47.0`, with the builder image pinned by digest; a new CI
      check, `govulncheck`, which fails on reachable findings and also runs weekly; the provider check
      reports a removed or still-installing provider at once (`ProviderMissing` in about 1.4 s instead of
      about 60 s); an e2e test that uninstalls and reinstalls CloudNativePG under a `Suite`.
    - SNO: OLM upgrade `v0.4.0` → `v0.4.1` (InstallPlan `install-gbkjd`). `SuitePlatform` `dev`, the three
      `Suite`s and Docs stayed `Available`.
  - `v0.5.0-rc.1`: tagged 2026-12-09 (pre-release) on lsn-operator `f266378`, release run 48343109896.
    SNO lab upgraded `v0.4.1` → `v0.5.0-rc.1` through OLM (InstallPlan `install-7nsq5`); the gate of
    [v0.5-gate.md](../../environments/openshift/lasuite-dev/v0.5-gate.md) ran on it.
  - `v0.5.0`: released 2026-12-09, 30 days ahead of plan (due 2027-01-08). Signed tag `v0.5.0` on
    lsn-operator `543a934`; release run 48372226688.
    [GitHub release](https://github.com/startxfr/lsn-operator/releases/tag/v0.5.0) (not a pre-release) with
    `install.yaml`, `catalog.yaml` and three SBOMs. Images on `quay.io/startx_lsn`, signed with cosign
    (keyless): `lsn-operator@sha256:d6eb9a35…` (an OCI index), `lsn-operator-bundle@sha256:63e8219d…`,
    `lsn-operator-catalog@sha256:fa82a9cc…`.
    - Content (lsn-operator [WP-0004](https://github.com/startxfr/lsn-operator/blob/main/docs/wp/WP-0004-identity.md),
      ADR-0014, ADR-0016): a managed Keycloak, through RHBK or the community operator, with its database in
      three modes (managed CloudNativePG, existing CloudNativePG, external PostgreSQL with a connection test and
      truststores), or an external Keycloak (connection only, or managed realms); one realm and the OIDC clients
      per `Suite`; Docs rolls when its client Secret changes (keyed hashes).
    - Not in it: the S3 backup of the Keycloak database, which comes in `v0.8` (user decision, 2026-12-09), with the other
      CloudNativePG backups; it needs the Barman Cloud plugin as a cluster prerequisite.
    - SNO gate (steps 1 to 9 passed, then OLM upgrade `v0.5.0-rc.1` → `v0.5.0`, InstallPlan `install-gt7qd`):
      `SuitePlatform` `dev` switched to a managed RHBK 26.6.9 Keycloak on a managed CloudNativePG database
      (`verify-full`); the three `Suite`s have the realms `docs`, `drive` and `messages` with operator
      clients; a client deleted in the console came back with a new secret and Docs rolled; a setting changed by
      hand was set back; `ProviderMissing` checked without the RHBK Subscription. The user signed in as `docs1` on
      the three apps (Messages needed a lab mailbox, created by lsn-assist).
    - T11 lab proofs (after the release, on `v0.5.0`): every database mode and external level of the `v0.5`
      done criteria now has an e2e or a lab proof. All the modes passed on the SNO through the operator, see
      [keycloak-v0.5-lab-findings.md](../analysis/openshift-readiness/keycloak-v0.5-lab-findings.md#5-t11-proofs-the-database-modes-and-the-external-keycloak-through-the-operator-2026-12-09-v050).
      They led to `v0.5.1`.
  - `v0.5.1`: released 2026-12-09, a patch after the lab proofs of the T11 modes, not a pre-release. Signed
    tag `v0.5.1` on lsn-operator `a3d3d7b`; release run 48387719831.
    [GitHub release](https://github.com/startxfr/lsn-operator/releases/tag/v0.5.1) with five assets. Images on
    `quay.io/startx_lsn`, signed with cosign (keyless): `lsn-operator@sha256:042e7572…`,
    `lsn-operator-bundle@sha256:6d06523f…`, `lsn-operator-catalog@sha256:095622b0…`.
    - Content: a managed Keycloak is rechecked every three minutes, so a role removed from the customer's
      CloudNativePG cluster comes back; the `Keycloak` resource is written as `v2beta1`, which both RHBK
      26.6.9 and the community operator 26.6.4 store; `make changelog` only prepends; the docs are refreshed
      for `v0.5`; the notes correct the backup wording: the S3 backup comes in `v0.8`, with the Barman Cloud
      plugin.
    - SNO: OLM upgrade `v0.5.0` → `v0.5.1` (InstallPlan `install-8qntn`). Keycloak did not restart, and the
      `Suite`s and Docs stayed `Available`.
  - `v0.6.0`: released 2026-12-10, five weeks ahead of the plan (Fri 2027-01-15). Single sign-on and global logout across Docs, Drive
    and Messages of a `Suite` ([WP-0013](WP-0013-single-sign-on-and-global-logout.md), all tasks done), the OpenSearch shared per platform and the prerequisite checks. Two
    release candidates came first, `v0.6.0-rc.1` (tag `4d950ce`) and `v0.6.0-rc.2` (tag `c52e539`), installed and proven on the SNO.
    - Tag `v0.6.0` on lsn-operator `31facde`; release run 48525879766; images signed with cosign (keyless) and verified.
    - SNO: the `CatalogSource` pinned to `lsn-operator-catalog@sha256:1008cdaf5ac3e62165edb874e31f5833fafc48c1fd234cc23b12ac13b5ef215b`; OLM
      upgrade `v0.6.0-rc.2` → `v0.6.0` (InstallPlan `install-jpgwc`, CSV `Succeeded`). Every platform and `Suite` `Available` on suite
      release `2027.1.0-alpha.4`, no operator error, Keycloak not restarted, and the six hosts of the all-in-one Suite and the demo answer 200.
      The gate is in [v0.6-gate.md](../../environments/openshift/lasuite-dev/v0.6-gate.md); screenshots of the demo and of the console are in
      [docs/assets/v0.6/](../assets/v0.6/README.md).
    - Known limitation: C5, a sign-out ends every session of the user in the app (the `sid` is not stored). Drive and Messages are rendered by hand
      until `v0.7`. `main` of lsn-operator and of lsn-startx-context promoted.
  - `v0.7.0`: released 2026-12-10, eight days ahead of the plan (Fri 2026-12-18). The `Suite` creates and owns the `Docs`, `Drive` and `Messages` resources
    ([operator ADR-0017](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0017-suite-composition.md), operator WP-0005 S0–S7), with app values on the `Suite` and on the app, the
    Secret `<app>-values`, `AppsReady` and `status.apps`; Messages gets `DRIVE_BASE_URL`; Messages inbound mail stays off until `v0.9`; suite release `2027.1.0-alpha.5` (Docs `6.1.1-startx.12`,
    Drive `1.2.0-startx.6`, Messages `0.1.0-startx.11`, images unchanged, `minOperatorVersion` 0.7.0, not enforced before `v0.10`). Release candidate `v0.7.0-rc.1` came first (InstallPlan `install-phrfv`). Tag on lsn-operator `5512a85`.
    - Release run 48573135056; the GitHub release is not a pre-release; cosign v3 verification passed for the three images (`lsn-operator@sha256:7f4dc8d7…`, bundle `0e9d3151…`, catalog `f0e279bc…`).
    - SNO: OLM upgrade `v0.7.0-rc.1` → `v0.7.0` (InstallPlan `install-mrfrh`, CSV `Succeeded`); every `Suite` `Available` with `AppsReady`, no operator error, Keycloak not restarted, the app pods not rolled.
      The gate is in [v0.7-gate.md](../../environments/openshift/lasuite-dev/v0.7-gate.md); the demo moved in place with its data kept ([demo README](../../environments/openshift/demo/README.md#what-was-tested)).
    - After the gate, the user retired the dev test `Suite`s `docs`, `drive` and `messages`; `allinone` and the demo remain. `main` promoted in both repositories (lsn-operator `aaf9a0d`, lsn-startx-context `907d72a`).
  - `v0.8.0`: released 2026-12-10, 29 days ahead of the plan (Fri 2027-01-08). Each `Suite` scans the uploads of Docs and Drive with its own file scanner (suite release `2027.1.0-alpha.8`, `file-scanner` `0.6.0-startx.4`), and its namespace is fenced by NetworkPolicies, on by default (operator ADR-0018 and ADR-0019). Tag on lsn-operator `3ef1189`; release run `48662556362` green, cosign verified (operator `@sha256:334edd5c…`, catalog `@sha256:5ac893a0…`). `v0.8.0-rc.1` came first, on the alpha.8 batch (catalog `@sha256:39e0c742…`, InstallPlan `install-nlrjg`).
    - SNO: OLM upgrade `v0.8.0-rc.1` → `v0.8.0` (InstallPlan `install-7h42f`, created 22:38:53Z; CSV `Succeeded` at 22:39:31Z). No workload pod recreated, 0 restarts, the Keycloak UIDs unchanged, every `Suite` and platform `Available`, and the live Drive SDK envVars on `allinone` kept. The gate is in [v0.8-gate.md](../../environments/openshift/lasuite-dev/v0.8-gate.md).
    - Gaps accepted by the user for `v0.8.0`: F7 (scanner down), F10 (keys rotation) and 3.6 (policies off and on) not run; 3.4 (Messages attaches from Drive) checked on the server side only, with the live SDK workaround, and no browser run.
    - **Known item:** `govulncheck` failed on the tag run (`48662556261`) on GO-2026-7051 and GO-2026-7052 (`golang.org/x/net`, CPU exhaustion, reached through the OpenSearch ping client), both published after the branch run. The release does not depend on that check; the fix goes in `v0.8.1`.
    - **Known issue:** Messages "attach from Drive" returns `404` while Drive's SDK relay is off (`SDK_ENABLED` false). Fixed in `v0.8.1`: the operator sets `SDK_ENABLED` and `SDK_CORS_ALLOWED_ORIGINS` on Drive when the `Suite` runs both apps. Until then, the workaround is the same two keys in `spec.apps.drive.values.backend.envVars`.
    - Messages attachments are not scanned in `v0.8`: only Docs and Drive use the scanner.
  - `v0.8.1`: released 2026-12-10, a patch the same day. Tag on lsn-operator `e925b8d` (lsn-main); release run `48672037162` green, cosign verified, govulncheck green, which closes the `v0.8.0` known item. Catalog `@sha256:b7c115bb…`. The operator now sets `SDK_ENABLED` and `SDK_CORS_ALLOWED_ORIGINS` on Drive when a `Suite` runs both apps, so the Messages attach no longer returns `404`. The live workaround of `allinone` was removed at 23:46:24Z: the `Suite` no longer holds the two keys, Drive keeps the values the operator sets, and nothing rolled.
    - SNO: OLM upgrade `v0.8.0` → `v0.8.1` (catalog pinned at 23:31:40Z; InstallPlan `install-q5gvs` at 23:32:06Z; CSV `lsn-operator.v0.8.1` `Succeeded` at 23:32:43Z). The demo's Drive rolled once (23:33:07Z to 23:33:08Z); the Keycloak UIDs are unchanged and both `Suite`s are `Available`. Details in [v0.8-gate.md](../../environments/openshift/lasuite-dev/v0.8-gate.md), the v0.8.1 addendum.
    - 3.4 (Messages attaches from Drive) **passed in a browser on the demo** on `v0.8.1`. Known behaviour, documented and not patched (user decision of 2026-12-11): the Drive picker sets the link reach to PUBLIC on each picked item; the user guide says so (lsn-operator `4d84399`). Send from Messages is not tested: the outbound relay and DKIM are `v0.9`.
    - Gaps still accepted from `v0.8.0`: F7 (scanner down), F10 (keys rotation) and 3.6 (policies off and on) not run.
  - The lab names of the `v0.2` and `v0.3` entries (`SuitePlatform` `prod`, `lasuite-prod`) are those of the
    time. [ADR-0021](../adr/ADR-0021-dev-environment-naming.md) replaces them with `lasuite-dev`.
- `v0.7` decisions (user decisions of 2026-12-10, relayed by lsn-main; text from lsn-operator): the plan of lsn-operator
  [WP-0005](https://github.com/startxfr/lsn-operator/blob/main/docs/wp/WP-0005-wave-1-apps.md) (steps S0 to S7) is approved, with
  [lsn-operator ADR-0017](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0017-suite-composition.md) for the `Suite` composition (not the ADR-0017 of this repository, on the release cadence). ADR-0017 of lsn-operator is accepted.
  - App values are given on both levels, `Suite.spec.apps.<app>.values` and the app resource's own `spec.values`. The `Suite` never writes the
    user's field (server-side apply, field manager `suite`). Precedence, lowest first: chart defaults, operator defaults, suite release values,
    `Suite` values, app values, then the values the operator owns (connections, hosts, platform), which always win. The effective values are
    written in the Secret `<app>-values`.
  - The chart-engine follow-ups of lsn-operator WP-0005 (`spec.chart` overrides, HTTP chart repositories, watches on Routes and monitors) move to
    `v0.9` (then to `v0.12` by the replan of 2026-12-10). The merge of user `extraVolumes` stays in `v0.7` only if Drive or Messages need it.
  - On the SNO lab, the `lasuite-dev` `Suite`s `docs`, `drive` and `messages` are recreated under the operator at the `v0.7` gate, not migrated.
    The hand-installed Drive and Messages go away, and the loss of lab data is accepted. A namespace deletion or `helm uninstall` refused by the
    guardrails goes through the user. Then `allinone` and `demo` also move under operator management.
  - The E2E CI is split into one job per `Ordered` container, with the images pulled first, before the new specs of `v0.7`.
- `v0.12` depends on lsn-socle [WP-0002](https://github.com/startxfr/lsn-socle/blob/main/docs/wp/WP-0002-okd-sno-and-compact-cluster.md) (OKD single node on AWS and the compact cluster, target 2027-02-19); lsn-socle [WP-0001](https://github.com/startxfr/lsn-socle/blob/main/docs/wp/WP-0001-aws-ipi-sno-and-prerequisites.md) rebuilds the lab SNO from code, target 2027-01-15 ([ADR-0024](../adr/ADR-0024-lsn-socle.md), 2026-12-10).
- Replanned 2026-12-10 (user decisions, [ADR-0023](../adr/ADR-0023-release-cadence-from-v0-7.md)). Reasons: `v0.6.0` came five weeks early,
  so the calendar of ADR-0017 was obsolete; `v0.8` and `v0.9` held too many topics; the team wants more `0.y` minors, patches for the
  evolutions of existing apps, and `v1.0` in March 2027.
  - Rhythm: one `0.y` minor every 2 weeks on Friday from `v0.7`, then one `v1.y` every 3 months; patches on demand; no date for a major.
  - The old `v0.8` content is split: FileScanner and the NetworkPolicies stay in `v0.8`; the inbound LoadBalancer moves to `v0.9`; the release
    upgrade gate and the CloudNativePG backups to `v0.10`; ProConnect to `v0.11`.
  - Managed object storage, the compact cluster and OKD, the chart-engine follow-ups and the MVP integration (WP-0008) move to `v0.12`, with the
    "before `v1.0`" hardening. `v1.0.0-rc.1` is 2027-03-19 and `v1.0.0` 2027-03-26, three weeks later than the plan of ADR-0017 (2027-03-05).
  - After `v1.0.0` the old `v1.1` to `v1.5` and `v2.0.0` rows are folded into `v1.1` to `v1.3`: Keycloak day-2 changes join `v1.1`, the dashboards join
    `v1.2`, Conversations, Dictaphone, Collabora and ClamAV for Messages form `v1.3`. `v2.0.0` has no date.
  - lsn-operator closed its WP-0003 and WP-0004 (done in `v0.6.0` and `v0.7.0`) and moved their open tasks to its WP-0005 and WP-0007 and to three new WPs: WP-0008 (ProConnect, `v0.11`), WP-0009 (managed object storage, `v0.12`) and WP-0010 (hardening before `v1.0`, `v0.12`). Column 4 of the table cites them as "operator WP-NNNN"; **operator WP-0010 is not this WP-0010**.
  - The phases A to C of the first table were rewritten to this calendar; `scripts/lsn-progress-html.py` reads them and reads no row without a date.
- The v0.8 plan rests on the [study of 2026-12-10](../analysis/v0.8-filescanner-and-networkpolicies.md) (FileScanner wiring, flows of the NetworkPolicies); the gate page is
  `environments/openshift/lasuite-dev/v0.8-gate.md`.
- Waves are milestones, not OLM channels (see [ADR-0017](../adr/ADR-0017-release-cadence-and-versioning.md)).
- The content of the minors is a plan. Adjust it in this WP as the work shows what fits.
- 2026-12-12: `v0.10.0` released (operator tag on `87766e4`). The SNO runs `v0.10.0-rc.3`; the final is not installed there yet. `v0.10.0-rc.1` was published but never installed. The gate page `environments/openshift/lasuite-dev/v0.10-gate.md` says what ran (the OLM path to rc.3, G1 and G7, the upgrade test up to its step 2d (namespace and Secrets)) and what did not (V3 to V5 with the backup, G5 through SES, inbound mail); its results come later, each dated.
- 2026-12-13: the user decided the scope of `v0.11` (2027-02-19; rc around 2027-02-05). It keeps C5 (done in devel, steps 1 and 2, e2e green on `0eddd10`; operator WP-0012 ticks its box) and F1 (done in devel), the access model (operator ADR-0028, to be written: A1 to A4 and B6 with W1), B1, N1, D3, D5, the small items of operator WP-0012, D1-os, N2-min (the egress policy that blocks the cloud metadata address), and the ProConnect operator side against a fake identity provider. Moved to `v0.12`: B2, B3, B1-psa-2, D1-k8s, and the full egress design (N2). The real ProConnect account test waits for DataPass, which the user starts later: it likely slips after `v0.11`, by the rule that no real ProConnect account is used while Keycloak is HTTP. F1 (release chain: the digest pin, then the signature check, after O6) is done in devel with C5, as operator WP-0013 and WP-0012 record it.
- 2026-12-13: user decisions. OBC/ODF managed object storage moves after `v1.0`, to `v1.1` (operator WP-0009); the `v0.12` compact lab has no ODF, as decided on 2026-12-10, so the open point of WP-0012 on the ODF scope is settled. The compact run is planned this week, prepared by lsn-socle; OKD (install, listing, the day-2 trial by hand) is done.
- 2026-12-14: Grist is complete in `v0.11` (user decision, as relayed by lsn-main on 2026-12-15): the whole Grist work package targets `v0.11`, not a subset. The `v0.11` row carries it in two cells: the Grist app of the Suite (lsn-operator ADR-0031 and operator WP-0014) and the chart and community image in the fork `lsn-grist-core` (ADR-0028 of this repository and WP-0014 of this repository, for the third-party upstream and the fork). These are on local branches, not yet on main, so they are named, not linked. The Grist operator code starts after D5 and D1 land, so `v0.11` is a target with that dependency, not a guarantee.
- 2026-12-19: scope of `v0.11` after the reviews of the day (user decisions, asked directly by lsn-main). D5 and D1 are pushed (operator `origin/devel`, CI green on D1). Grist stays complete in `v0.11`, with lsn-main asking again at the SNO gate of D1 if T4 to T6 are not done; ADR-0028 and ADR-0031 are accepted, the first administrator is a field `adminEmail` on the Suite, the residual of the database settings of Grist is documented and not closed, and the full edition is refused by the controller until the user tells lsn-main that the licence is confirmed with Grist Labs (the user has not ruled on the licence). A review of the Grist code found a YAML injection through unquoted scalars of the charts of Docs, Drive, Messages and the scanner (the published releases `alpha.1` to `alpha.12` carry no `allowedValues`): the user decided to fix the charts of the forks now. That adds to `v0.11` the patch of the four charts, the publication of four charts (a push of `devel` in each fork publishes it, so the user's go comes first), a suite release for operator `0.11` with `allowedValues` for Docs, Drive and the scanner published before the operator tag, and the SNO gate. Messages cannot carry `allowedValues` yet: its pass-throughs stay a documented residual until `v0.12`.
- 2026-12-20: user decisions, relayed by lsn-main. `v0.11` does not wait for Grist: the final tag goes first, after `v0.11.0-rc.1` (tagged, running its gate on the SNO) and a `v0.11.0-rc.2`, which carries gate fixes and the Valkey 8.1.13 security bump (user decision). Grist (the operator code, the docs and the fork chart) ships in a **`0.11.x` patch after `v0.11.0` final**, not in `v0.12`. This is a **one-off exception to [ADR-0023](../adr/ADR-0023-release-cadence-from-v0-7.md)**, which gives patches fixes and chart or image bumps and no API change; ADR-0023 is **not amended**, the exception is recorded here only. Until the final tag everything on Grist stays on hold and nothing is pushed; then the branches are rebased on `devel`, reviewed again by the patch-id comparison, and merged with the user's go. Unchanged: switching Grist on stays behind the fork patch T9 and the lab gate T12 (the code ships behind `--enable-grist`, off), and the fork commits are pushed only after the user disables the Actions of `lsn-grist-core`, then a separate go.
- 2026-12-21/22: `v0.11.0` released (operator tag on `e93db67`, suite release `2027.1.0-alpha.15`); the final part of its SNO gate (B9) ran on 2026-12-21: the lab runs `v0.11.0` and `alpha.15`, B4, E3, E3b, E8a and E9 follow on the S3 gate set. User decision of 2026-12-22 on `v0.11.1` (asked directly by lsn-main): it stays a patch although ADR-0023 says a patch never changes the API and never needs a user action. The two exceptions accepted: an upper-case `bucket.<app>`, a name that the S3 rules already refuse for new buckets, is refused before any call, so a `Suite` that `v0.11.0` ran on one stops at the upgrade until its apps move to a lower-case bucket (only old us-east-1 buckets can have one; none on the lab); and the additive condition `GristNotAvailable` (reason `FeatureDisabled`), with no change of the CRD schema. The release notes announce both, and that every app with an OIDC connection rolls once at the upgrade.
- 2026-12-22, later the same morning: the user accepted two more exceptions in `v0.11.1` (asked directly by lsn-main, after lsn-operator's independent review of the release preparation). A `Secret` that the `Suite` controls, that someone made immutable and that holds a credential the `Suite` generated once (a database role password, the Valkey password, the keys of the file scanner) is no longer applied over: the `Suite` goes `Degraded` (`SecretNotControlled`) until that `Secret` is deleted, where `v0.11.0` applied over it when its data had not changed. And the `ca.crt` of a `Secret` that only carries the operator's labels (a client `Secret` that a team writes, or the one of a standalone app) is no longer mounted, so an app that reaches an external Keycloak with a private CA may need `network.tls.trustedCASecretRef` (the `v0.11.0` notes already listed it as a known limit). Both need someone to change a `Secret` by hand first, both show (`SecretNotControlled`, the `CANotTrusted` event), and the release notes list them under "Read before you upgrade", with the command that lists the immutable `Secrets` of each `Suite`.
- 2026-12-22, `v0.11.2` and `v0.11.3` (both patches of that day, no candidate, CI green on the tagged commit). `v0.11.2` (`816141b2`): Docs starts on CloudNativePG 1.31, whose revoked `CONNECT` on `postgres` made the yhub init Job of a new `Suite` fail, and the e2e tests can no longer touch a cluster other than their own kind cluster (the cause of the incident of that morning). It has no exception to the patch rule. `v0.11.3` (`dd1fb9d8`): every app hostname must be a public DNS name, the apps of a refused `Suite` wait with it, the client Secrets that a `Suite` no longer has are deleted, and the leader election Role of the operator reaches only its own Lease (F19). It has one exception to the patch rule, accepted by the user on 2026-12-22 (asked directly by lsn-main): the hostname rule can stop a whole `Suite` whose hostname is not a public DNS name, including some that worked in `v0.11.2` (an address, a single label, a wildcard on a Kubernetes Ingress), and the release notes say so under "Read before you upgrade".
- 2026-12-26, user decisions (asked directly by lsn-main). P1, a bug present in earlier releases: a `SuitePlatform` could act in a namespace that another platform owns (`NamespaceConflict`). It is fixed in a patch `v0.11.4`, cut from a `release/0.11` branch made from `main`, with a short ADR, the minimum patch gates, then the user's go for the tag. The scope was decided the same day: the platform pass, the `Suite` pass and delete, and the namespace of a CloudNativePG reference, with one helper. State on 2026-12-27: the branch is prepared and approved by lsn-security. Its push waits for the GitHub rules (`release/*` protected, creation of release branches and of all tags restricted, immutable releases), then the user's go to push, the CI, and the user's go for the tag. Nothing of it is on a remote yet.
- 2026-12-27/28: `v0.11.4` released (2026-12-27 23:35Z, from `release/0.11`, immutable release) and the SNO lab upgraded to it by OLM (23:43Z), see the [record](../../environments/openshift/lasuite-dev/2026-12-28-operator-v0.11.4.md).
