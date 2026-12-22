# WP-0014: lsn-grist-core, the fork, the chart and the image

- Status: draft
- Owner: Christophe Larue
- Created: 2026-12-14 · Updated: 2026-12-19
- Related: [ADR-0028](../adr/ADR-0028-grist-third-party-upstream-and-the-lsn-grist-fork.md), [ADR-0002](../adr/ADR-0002-upstream-scope-and-fork-model.md),
  [ADR-0015](../adr/ADR-0015-startx-artifact-registry.md), [ADR-0027](../adr/ADR-0027-ci-supply-chain-rules.md),
  [build-map-images-and-charts](../analysis/build-map-images-and-charts.md), lsn-operator
  [ADR-0031](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0031-grist-as-an-app-of-the-suite.md) and
  [WP-0014](https://github.com/startxfr/lsn-operator/blob/main/docs/wp/WP-0014-grist-app-in-the-suite.md)

## Objective

`startxfr/lsn-grist-core` exists as a fork of `gristlabs/grist-core` under the usual rules, it publishes a Helm chart of
Grist and carries the community image by digest on `quay.io/startx_lsn`, and the guardrails protect `gristlabs/*` as
they protect the two other upstream organisations.

## Scope

- In: the change of the guardrails (the upstream list and the guard hook); the creation of the fork with `lsn-fork`;
  the chart and its publication workflow; the image mirror by digest; the entry in the status, hooks and build map; the
  rules text.
- Out: the code of the operator (lsn-operator WP-0014); the full-edition image (not mirrored); any change of the Grist code.

## Tasks

- [x] T1 ADR-0028 (this repository, the Grist one; lsn-operator has an ADR-0028 too, the access model) accepted by the user on 2026-12-19. The user already chose the fork on 2026-12-14.
- [x] T2 (done: the commit is on `origin/devel` since 2026-12-14, 7597114, and its follow-up from lsn-security's review, the guard refusing a
  `gh api` call with fields, a GraphQL mutation and an owner in any case, is merged too, 0b5b6ee and 4da805f) Guardrails: add `gristlabs` to `LSN_UPSTREAM_ORGS` (`scripts/lib.sh`) and to the organisation pattern of
  `scripts/hooks/guard-upstream.sh`, a test for each, `make guards-test`; a commit of its own, read by lsn-security
  **before any push**.
- [x] T3 (done on 2026-12-14: `startxfr/lsn-grist-core` created, `devel` pushed, the push URL of the upstream remote reads
  `DISABLED-no-push-to-upstream`, the hooks installed, registered in `forks.tsv`) Create the fork: `scripts/lsn-fork.sh gristlabs/grist-core` (a GitHub write on the `startxfr` account, the user's
  go of 2026-12-14); check `origin` and `upstream` (push disabled), the branch `devel` on the fork, the entry in `forks.tsv`
  (name `lsn-grist-core`: check that the script derives it from `grist-core`, or pass the name), the hooks, `make status`.
  Commit the registry change with Conventional Commits.
- [ ] T4 Chart: `src/helm/grist` in the fork (the layout of the other forks), with the lsn-operator T2 of
  WP-0014; the publication workflow `startx-chart-oci.yml` on `devel` (guarded by `github.repository`), tags
  `<version>-startx.<run>` ([ADR-0017](../adr/ADR-0017-release-cadence-and-versioning.md)); test job on pull requests.
- [ ] T5 Image: mirror `gristlabs/grist-oss` by digest into `quay.io/startx_lsn/grist-oss` (`skopeo`, the user logs in
  to Quay; same method as `hack/mirror-e2e-fixtures.sh`); verify the digest, the signature if the project signs, and
  the licence file; public repository on Quay. Record whether upstream signs `grist-oss` and the full-edition image
  (cosign): if it does not, write what replaces the verification (the digest read twice, the SBOM, the date). The
  image of the full edition is pinned by digest by the user of it, never mirrored (lsn-security, 2026-12-14).
- [ ] T6 Supply chain ([ADR-0027](../adr/ADR-0027-ci-supply-chain-rules.md)): the workflows follow the rules (pinned actions, minimal
  permissions, signature, SBOM).
- [ ] T7 Documents: a row in `docs/analysis/build-map-images-and-charts.md`, the fork in `docs/workflow.md`, and the
  rules text (R1, R2) and the workspace summary, by lsn-main.
- [ ] T9 The boot key, in the fork (lsn-security, 2026-12-19; the proper fix of the blocking requirement of lsn-operator ADR-0031): `lsn-grist-core` stops
  printing `BOOT KEY` in the log and in the configuration echo, or disables the boot login (`/boot`) when an OIDC login is active. The operator cannot
  close the log path (the pod logs also go to the log aggregator of the cluster), so until this is done every user who can read the pod logs of the Grist
  namespace is treated as a possible administrator. A fix of this kind is a patch carried by the fork; a pull request to `gristlabs/grist-core` stays a team decision (R6).
  State on 2026-12-19: the patch is on the fork branch `fix/boot-key-in-service` (95214c9aa, two commits on `devel` 7d92ab029). When the install is in
  service and an external login system is set (`GRIST_LOGIN_SYSTEM_TYPE` other than `boot-key` or `minimal`), `getBootKey` returns no key. It was tested in
  a rootless container with no network: the new test passes 8 of 8 with the patch and fails its 4 in-service cases without it. lsn-security read it and the
  test log, and gave its OK on 95214c9aa. Open before T9 is done:
  1. The HTTP checks belong to lsn-operator T12 on the lab: the `x-boot-key` header on an API route answers 401; `POST /boot/verify-boot-key` and
     `POST /boot/login` are refused; `/BOOT` and `/Boot` are refused; no `BOOT KEY` line appears in the log.
  2. The image that ships is built from a commit that contains the patch, and its digest is tied to that commit (the user's build and signing).
  3. The deny of `/boot` in the chart stays as a second layer.
  4. How the branch reaches `devel`: `origin/devel` of the fork is 7d92ab029, so `devel` can fast-forward to 95214c9aa with no rebase and no new hash.
     A push of `devel` starts none of the fork's workflows (see Notes).
- [ ] T10 One issuer URL (lsn-security, 2026-12-19, D1): Grist reads `GRIST_OIDC_IDP_ISSUER` only, and ADR-0030 of lsn-operator has a public issuer for the
  browsers and an internal one for the pods. Decide with lsn-operator T1: the pods go through the router, or the fork carries an option for a second URL; and which
  CA semantics Grist gets (`NODE_EXTRA_CA_CERTS` adds to the system roots, the mechanism of ADR-0030 is the only CA).
- [ ] T11 The settings of the database, in the fork (lsn-security, 2026-12-19; a LATER task, not a condition of `adminEmail` in v0.11, user decision of 2026-12-19): a patch carried by `lsn-grist-core`
  that makes Grist ignore the environment variables stored in its database (`activation.prefs.envVars`), or refuse unknown keys on `PATCH /api/install/prefs`. It removes this risk: the administrator of a
  `Suite` (the customer, `adminEmail`) widening their own instance with any of the about 80 variables that `appSettings` reads and that the operator does not pin (a chat endpoint that receives the content
  of documents, webhook domains, the template org, the session check). Until it lands the residual of lsn-operator ADR-0031 stays open and is written in the user guide. A pull request to upstream stays a team decision (R6).
- [ ] T12 The settings list, classified (lsn-security, 2026-12-19): a script that reads `envVar:` in `app/server` at the pinned commit of the fork, and a table that classifies each variable as pinned (the pin table of
  lsn-operator ADR-0031), refused (the effect assertion refuses it) or free; a CI check fails when a variable is not in the table. The operator test `TestGristSettingsAreClassified` (lsn-operator WP-0014) is
  this check or reads its table; it lives where the list can be read.
- [ ] T13 The lab gate of Grist, which is T12 of lsn-operator [WP-0014](https://github.com/startxfr/lsn-operator/blob/main/docs/wp/WP-0014-grist-app-in-the-suite.md) (state of 2026-12-22; the operator side is on `devel` of lsn-operator since `0911d612`, with `--enable-grist` off).
  To run on the lab after its rebuild, with the image that carries the patches of the fork (T9 and the settings pins), and not before the user says so; this line only records what the gate must show:
  1. The HTTP checks of T9: the `x-boot-key` header on an API route answers 401; `POST /boot/verify-boot-key` and `POST /boot/login` are refused; `/BOOT` and `/Boot` are refused; no `BOOT KEY` line in the log.
  2. One real login through the Keycloak client `grist` of the Suite. The client requires PKCE with S256 (`pkce.code.challenge.method`): Keycloak refuses a login that sends none, and the fork says that Grist sends it by default, which is read and not run. If the login fails
     with a PKCE error, `GRIST_OIDC_IDP_ENABLED_PROTECTIONS` of the fork is the place to look.
  3. After the flag is turned off, the pods of Grist are gone, also with a foreign finalizer on the `Grist` resource (the real foreground cascade is not verified: the envtest of the operator has no garbage collector). What stays (the Valkey, the connection Secrets, the database, the
     documents in the bucket) is listed in the user guide of lsn-operator.
  4. A bucket with versioning, a database over TLS in the mode that the effective PostgreSQL component asks, and a Valkey that keeps `noeviction` (T10/T12 of the operator: whether anonymous requests write a session).
  Other conditions of the flag for tenants, recorded in the operator WP-0014 T17 and not decided here: D1 (S3 credentials per app, v0.12), the helper for the names and hosts that copies the trunc-40 of the chart, the realm made for a Grist-only Suite while the flag is off, and F20/F24
  (the operator revokes the client `grist` and the leftover Secret when a Suite stops managing the identity, or the user accepts the manual steps of the user guide for the lab).
- [ ] T8 Licence note (decision of the user, 2026-12-19: `edition: full` stays in the operator API and is refused by the controller until the user tells lsn-main that
  the licence is confirmed with Grist Labs; the licence itself is not ruled on): what STARTX may mirror, what a customer pulls itself; answered by lsn-main and the user.

## Done criteria

- `lsn-status` lists `lsn-grist-core` with `main` and `devel`; `git push upstream` on it fails; the guard refuses a write to
  `gristlabs/*`.
- The chart is published on Quay by digest and the image is mirrored and readable without a login.
- The guardrail tests pass and lsn-security has read the change.

## Upstream contribution

None planned. A pull request to `gristlabs/grist-core` is opened by hand from `main`, after a team decision recorded
here (rule R6) and the contributor rules of the project.

## Notes

- `lsn-fork.sh` today refuses an owner that is not an upstream organisation; T2 comes before T3.
- The chart is needed by the operator at its task T4 (the suite release lists it by digest).
- The fork's workflows (read on `origin/devel` 7d92ab029, 2026-12-19). The fork carries the upstream workflows, and Actions are enabled on
  `startxfr/lsn-grist-core`. None of them runs on a push of `devel`. A push of `main` starts `main.yml`: the full test suite, then a job that
  force-pushes the branch `latest_candidate` with `GITHUB_TOKEN`. The other workflows:
  - `docker.yml` runs on a published release and pushes images with Docker Hub and AWS secrets.
  - `docker_latest.yml` (daily cron) skips every job while the variable `RUN_DAILY_BUILD` is unset.
  - The `fly-*` workflows run on pull requests labelled `preview`; `fly-cleanup` is guarded by the owner `gristlabs`.
  - `cla-trigger.yml` and `cla.yml` run on pull requests and comments.
  - `self-hosted.yml` runs on issues, with no guard.
  - `translation_keys.yml` is guarded by the owner `gristlabs`.

  Before the first promotion of the fork's `main`, the user turns Actions off at the repository level ("Disable actions"). Turning off single workflows
  is the minimum alternative. It only works once GitHub has registered them, and the list is empty today.
