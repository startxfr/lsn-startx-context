# WP-0006: Messages Helm chart

- Status: in progress (chart published and proven on the SNO 2026-12-09: all four done criteria shown; left: the kind half of the end-to-end test (`v0.9`, with inbound mail), the real port 25 (`v0.9`), the `identity_sync` wiring in the overlay, and the upstream contribution)
- Owner: Christophe Larue
- Created: 2026-12-07 · Updated: 2026-12-11
- Related: [ADR-0012](../adr/ADR-0012-openshift-support-in-upstream-charts.md), [ADR-0014](../adr/ADR-0014-deployment-waves-and-mvp.md),
  [messages.md](../analysis/openshift-readiness/messages.md), fork `lsn-messages`, upstream issue
  [#630](https://github.com/suiteterritoriale/messages/issues/630)
- Lab naming: on 2026-12-09 the SNO lab moved to `lasuite-dev*` ([ADR-0021](../adr/ADR-0021-dev-environment-naming.md)). The `lsn-messages-test` test bed of the notes below is retired
  and kept as a record; Messages now runs in `lasuite-dev-allinone`, deployed by lsn-operator on the Secrets of its `Suite` ([lasuite-dev/allinone/](../../environments/openshift/lasuite-dev/allinone/README.md); the per-app `lasuite-dev-messages` was retired on 2026-12-10).

## Objective

`lsn-messages` provides a `src/helm/messages` chart (MIT, La Suite conventions) that installs Messages on
OCP 4.22 SNO and on kind. Users can log in, receive mail on port 25 and send mail through a relay.

## Scope

- **In:**
  - Workloads: frontend, backend, a `worker-beat` (one replica) and the workers list.
  - Inbound mail: pymta with a LoadBalancer Service (port 25 → 2525) and a cert-manager certificate.
  - Bootstrap jobs (migrate, search index, buckets/CORS).
  - Exposure and platform objects: Route or Ingress, NetworkPolicies, ServiceMonitors.
  - Placement per component (`nodeSelector`, `tolerations`, `affinity`,
    `topologySpreadConstraints`, `priorityClassName`), as in the common values contract of
    [ADR-0012](../adr/ADR-0012-openshift-support-in-upstream-charts.md).
  - The OpenSearch index prefix from [WP-0009](WP-0009-messages-configurable-search-index.md), so
    that several tenants can share one OpenSearch cluster.
  - An optional `mpa` subchart: stock rspamd, Valkey and unbound, without antivirus.
  - Relay mode for outbound mail.
  - Settings for Keycloak `identity_sync`, using the standard RHBK image. `FEATURE_MAILDOMAIN_MANAGE_TOTP` stays off ([ADR-0011](../adr/ADR-0011-identity-federation-keycloak-broker.md)).
- **Out:**
  - Direct outbound delivery and the socks-proxy.
  - ClamAV/exav (wave 3).
  - Mobile push, imports beyond a smoke test.
  - DNS automation, which belongs to the operator.

## Tasks

Reconciled with the Notes on 2026-12-09: a ticked task is shown in the Progress section below.

- [x] Use the `suiteterritoriale/ansible` `messages` role and `compose.yaml` as the functional specification. Study the MijnBureau design without copying it (EUPL).
      Done in the audit (2026-12-09); the MijnBureau study is not recorded.
- [x] Write the core chart: frontend (Caddy XDG settings in `/tmp`), backend (HPA, probes), `worker-beat` with `Recreate`, and workers with `--disable-scheduler`.
      The backend liveness probe is a TCP one: the backend has no `/__lbheartbeat__/`.
- [x] pymta:
  - LoadBalancer Service with `externalTrafficPolicy: Local` and the MetalLB pool annotation.
  - Metrics Service, kept off the LoadBalancer.
  - PDB and anti-affinity.
  - Certificate, plus a rollout when the certificate is renewed.

  Proven through an AWS NLB on port 8025 (the pool annotation goes in `pymta.service.annotations`). Anti-affinity is
  available through `pymta.affinity`, with no default.
  The rollout on renewal is partial: see "pymta certificate rollout" in the Progress section (lsn-operator owns it from `v0.7`).
- [x] Jobs: `migrate`, `search_index_create`, bucket and CORS creation, and an optional superuser.
      No bucket or CORS Job: the bucket and its CORS are prepared outside the chart (N5).
- [x] `mpa` subchart: rspamd, Valkey and unbound, wired through `SPAM_CONFIG`.
      Written as templates of the chart (`mpa.enabled`), not as a subchart; proven on the SNO.
- [x] Expose the OpenSearch index setting of [WP-0009](WP-0009-messages-configurable-search-index.md)
      as a value, defaulting to today's index name.
      `opensearch.indexPrefix`, proven with two prefixes on the SNO.
- [x] `openshift` flag, Routes and `oidc.preset`, following the common contract.
- [x] Workaround for the hard-coded `SECURE_SSL_REDIRECT`: in-cluster callers go through the frontend Service.
      Not needed (N1): the backend exempts the MTA routes from the redirect, and pymta calls the backend Service directly.
- [x] CI: lint and template both profiles.
      Written 2026-12-09, `lsn-messages` `d90d9dc0` (`.github/workflows/startx-chart-test.yml`): `helm lint --strict` and `helm template` in the kubernetes and
      OpenShift profiles, then `tests/openshift.sh` (82 checks, all `ok` locally), on pushes to `devel` and pull requests towards `devel` that touch the chart. First run green on 2026-12-09 (run 48385195369, all steps `success`);
      it does not gate the publication workflow.
- [ ] End-to-end test on kind and on SNO. Target: the kind half (outbound mail, rspamd) in `v0.9`, with inbound mail (moved from `v0.7` on 2026-12-10: the `v0.7` e2e covers the Messages sign-in only, `pymta` and `mpa` are off until `v0.9`; item in lsn-operator [WP-0005](https://github.com/startxfr/lsn-operator/blob/main/docs/wp/WP-0005-wave-1-apps.md), `v0.9`, commit `6967c50`; [WP-0010](WP-0010-release-roadmap.md)).
      SNO: the four done criteria are shown. kind: login, inbound mail, search and imports are shown; outbound mail and
      rspamd are not (rspamd is off on kind).
      Since the `v0.5` gate (2026-12-09) the SNO run also covers the sign-in on the realm that lsn-operator manages. The lab user needs a mailbox to get past
      "No access" (made by hand, [allinone/README.md](../../environments/openshift/lasuite-dev/allinone/README.md#the-lab-user-needs-a-mailbox)); the chart does not create one.
- [x] NetworkPolicies (lsn-operator, v0.8). Done in `v0.8.0` (tag `3ef1189`, 2026-12-10), ingress only, as [operator ADR-0019](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0019-networkpolicies-of-a-suite.md) decides. Proof in the [v0.8 gate page](../../environments/openshift/lasuite-dev/v0.8-gate.md): 3.1 (policies of each `Suite`, a router policy for `messages-frontend`, none for `messages-backend`, which no `Route` points to), 3.2 (probe matrix; N7 the Messages route answers, N13 `messages-backend` reaches OpenSearch), 3.5 (`AppsReady` kept under the policies). Accepted gap of that page: 3.6 (policies switched off and on) not run, accepted by the user for `v0.8.0`.
- [x] `identity_sync` settings against Keycloak (they go through `envVars`).
      Tested on 2026-12-09 against the real realm `messages` and its `serviceaccount-messages` ([findings](../analysis/openshift-readiness/keycloak-v0.5-lab-findings.md), section 1): the
      environment `IDENTITY_PROVIDER`, `KEYCLOAK_URL`, `KEYCLOAK_REALM`, `KEYCLOAK_CLIENT_ID`, `KEYCLOAK_CLIENT_SECRET` and `KEYCLOAK_GROUP_PATH_PREFIX` (prefix `/`) created the group, the user
      and their attributes, and `identity list-users` and `resync-all` worked, with the four `realm-management` roles. Still open: a prefix other than `/`, the TOTP role, and the chart
      wiring: the operator now writes the Secret `<suite>-messages-identity-sync` (`url`, `realm`, `clientId`, `clientSecret`), and the overlay does not enable `identity_sync` yet.
- [ ] Inbound mail on the real port 25 from outside (proven on port 8025 only). Target: `v0.9` (moved from `v0.8`, replan of 2026-12-10), with the platform LoadBalancer for inbound mail ([WP-0010](WP-0010-release-roadmap.md)).
- [ ] Upstream issue and pull request ([WP-0011](WP-0011-upstream-contributions.md), after `v1.0.0`).

## Done criteria

- On SNO, under `restricted-v2`:
  1. Log in through Keycloak.
  2. An external server delivers a mail through MetalLB on port 25, and it appears in the inbox.
  3. A reply leaves through the relay and is DKIM-signed.
  4. rspamd scores the inbound mail.

## Upstream contribution

- **Target:** `suiteterritoriale/messages`.
- **First step:** a person opens an issue offering the chart, citing the demand from MijnBureau and Wqrld. The decision is recorded here.
- **Small PRs:**
  - An SSL-redirect setting (#630).
  - An `MTA_OUT_EHLO_HOSTNAME` setting.
  - A non-root `USER` in the backend image.

## Notes

The effort is estimated at about 10–14 person-days for this scope.

## Jobs and upgrades

Found on `lasuite-dev-allinone` (2026-12-10): a `helm upgrade` that changes the pod template of a Job still inside its `ttlSecondsAfterFinished` is refused (`spec.template: field is immutable`).
The Jobs of the three charts (Docs `migrate`, `createsuperuser`, `jwt-keys`, `init-db`; Drive `migrate`, `createsuperuser`, `configure-wopi`; Messages `migrate`, `search-index`, `createsuperuser`) have fixed names.

- **The operator never hits it.** `internal/apply` removes the TTL, stamps the Job with the hash of its render (`lasuite.startx.fr/render-hash`) and, when the hash changes, deletes the Job and creates it again;
  it never patches one. Prune deletes a Job that a render drops (only if it carries the label of the app), once every phase is done.
- **So the charts keep fixed names on purpose.** A name with a hash of the pod template would widen the gap with upstream, change the operator goldens and drop the `Replace=true,Force=true`
  semantics upstream relies on (Argo CD). Decision of `lsn-main`, 2026-12-10.
- **Where Helm still drives** (kind; the hand installs of `lasuite-dev` end at the v0.7 gate, [lasuite-dev/v0.7-gate.md](../../environments/openshift/lasuite-dev/v0.7-gate.md)): delete the finished Jobs before the upgrade.
  On kind a presync hook of each release does it (`kubectl delete job -l app.kubernetes.io/instance=<release> --field-selector status.successful=1`, completed Jobs only).
  A Job that failed (backoff exhausted) is not completed: delete it by hand.

## Audit (2026-12-09)

Read on the fork `lsn-messages` at `b8602af0` (the commit audited in [messages.md](../analysis/openshift-readiness/messages.md); nothing has been synced since) plus the WP-0009 change (`7d49b314`),
and on the `suiteterritoriale/ansible` documentation (read only: `docs/04-messages`, the `messages` role and the `st-cli` templates). Nothing was run on a cluster yet. The M1 to M14 findings of the analysis stay valid;
this section adds what the code of the forks and the lessons of Docs and Drive ([WP-0004](WP-0004-docs-chart-openshift.md), [WP-0005](WP-0005-drive-chart-openshift.md)) change.

### Images

| Image | Published by upstream | Use |
|---|---|---|
| `ghcr.io/suitenumerique/messages-backend` | tags `0.10.0` (= `latest`) and `main`, anonymous pull works, amd64 and arm64 | backend, workers, jobs |
| `ghcr.io/suitenumerique/messages-frontend` | same | Caddy + SPA on `:8080`, distroless, uid 65532 |
| `ghcr.io/suitenumerique/messages-mta-in-py` | same | pymta, distroless, uid 65532, read-only rootfs |

The `main` tag of the three images was built from **`b8602af`, exactly the commit of the fork** (read in the image labels on 2026-12-09; index digests backend `sha256:f4da3975…`, frontend `sha256:8f7a73c3…`,
mta-in-py `sha256:ed0d649d…`). So the chart can be developed and tested on the SNO with the upstream images **by digest** and a code identical to the fork, **except for the `OPENSEARCH_INDEX_PREFIX` setting of WP-0009**,
which no upstream image has. The registry is `ghcr.io/suitenumerique`, not `suiteterritoriale` (403 there).

**Proposal for STARTX images (ADR-0015: "we republish an app image only when we have to rebuild it").** WP-0009 is such a case for the **backend**. A workflow `.github/workflows/startx-images-quay.yml` in `lsn-messages`,
on `devel`, if the paths of the backend change: build the shared base `deploy/python-uv` then the `runtime-prod` target of `src/backend/Dockerfile`, **linux/amd64 only**, and push
`quay.io/startx_lsn/messages-backend:<upstream version>-startx.<run number>` (the version of the last tag, as for the charts), with the digest in the run summary. The frontend and pymta stay on the upstream images by digest until
a change needs a rebuild. Skew risk: the frontend and the backend must come from the same commit; the chart pins both by digest and the workflow summary names the commit.
**Quay repositories the user has to create** (public, with the STARTX description): `quay.io/startx_lsn/messages-backend` and `quay.io/startx_lsn/charts/messages` (the chart, same way as `charts/docs` and `charts/drive`),
and the repository variables `QUAY_USERNAME`, `QUAY_NAMESPACE` and the secret `QUAY_PASSWORD` on `startxfr/lsn-messages` (ADR-0015). Until then the chart work goes on with the upstream images and the default index name.

### What the chart must handle, beyond the M findings

| # | Finding | Decision |
|---|---|---|
| N1 | **Server-to-server calls (the D10 pattern).** pymta posts to the backend at RCPT and DATA time (`MDA_API_BASE_URL`, secret `MDA_API_SECRET`). Through the public host it would meet the self-signed router certificate on the SNO (D10). **Correction after reading the settings:** the Production configuration exempts `^api/v1.0/inbound/mta/` and `^api/v1.0/mta/` (and the heartbeats) from `SECURE_SSL_REDIRECT`, so a plain-HTTP call to the backend Service is not redirected. The frontend Caddy also sets `X-Forwarded-Proto: https` on `/api` and keeps the `Host` | **no door needed**: `MDA_API_BASE_URL=http://<backend Service>:80/api/v1.0/`, the Service host name is in `DJANGO_ALLOWED_HOSTS` (the chart adds it). Nothing else calls the backend by URL. To prove with a real inbound mail |
| N2 | Components that do not call the backend or the frontend by a URL: the workers (database, Redis, OpenSearch, S3, rspamd Service, relay), rspamd (Redis only) | no door needed |
| N3 | OIDC: the backend calls the provider server-side (token, JWKS, userinfo) and redirects the browser to the authorization endpoint. Same variable names as Drive (`OIDC_OP_*`, `OIDC_RP_*`) | `oidc.preset` like Drive (`keycloak`, `proconnect`, `none`) with `internalIssuer` for the server-side calls; `OIDC_CREATE_USER` is false by default and must be true for a first login (as the ansible template does); `OIDC_AUTH_REQUEST_EXTRA_PARAMS` defaults to `acr_values=eidas1`, to override with the preset (WP-0007) |
| N4 | **Caddy trusted proxies.** `MESSAGES_FRONTEND_TRUSTED_PROXIES` is empty by default: no proxy is trusted, so behind the router the client IP is the router pod and the Django admin allowlist cannot work | `private_ranges` by default under `openshift`, values to narrow it; checked on the SNO |
| N5 | **S3:** four storages: the media storage `AWS_S3_*` (default bucket name `st-messages-media-storage`), and `message-imports`, `message-blobs`, `message-exports` (`STORAGE_MESSAGE_*`, each with endpoint, bucket, keys, region). Only imports are touched by the browser (presigned `PUT` and multipart parts, [s3 README](../../environments/openshift/s3/README.md)); the keys of imports are `<32 hex>/<32 hex>`, so the four can share **one bucket** (`startx-lsnsno-messages` on the SNO, CORS `PUT` + `ETag` already set). Blobs offload is off by default (bodies stay in PostgreSQL); enabling it is one-way and wants `MESSAGES_BLOBS_ENCRYPT_KEYS` (a JSON dict with one `active` key, `docs/tiered-storage.md` of the fork), so the chart leaves it off | one `s3` block in the values (endpoint, region, one bucket, `existingSecret` with `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`), rendered to the four storages; no media proxy (nothing is served from S3 through the app); no bucket or CORS job on AWS (the IAM user cannot create them), those jobs stay for MinIO |
| N6 | **Secrets and keys.** `DJANGO_SECRET_KEY`, `MDA_API_SECRET` (shared by backend and pymta), `SALT_KEY` (encrypts the DKIM keys in PostgreSQL, comma-separated for rotation, losing it loses the keys), `OIDC_RP_CLIENT_SECRET`, `DB_PASSWORD`, `MTA_OUT_RELAY_PASSWORD`, rspamd password. The settings accept `<NAME>_FILE` for the secrets on `main` but not in `0.10.0` (M14) | `existingSecret` per group with `secretKeyRef` env; none generated by the chart for `SALT_KEY` (a Helm upgrade must never change it) |
| N7 | **Workers.** `python worker.py` reads `WORKER_CONCURRENCY`, queues `management, inbound, outbound, default, imports, reindex` in this priority; `--disable-scheduler` is accepted since 0.10.0; beat is the scheduler embedded in the worker | `worker-beat` (1 replica, `Recreate`, `--disable-scheduler` absent) and workers with `--disable-scheduler`, split by queues: `rest` (all but `imports` and `reindex`), `imports`, `reindex`; outbound optional on its own pool. Job and CronJob pods carry their own component label (D11) |
| N8 | **Gunicorn.** `CMD gunicorn -c /app/gunicorn.conf.py` binds `0.0.0.0:8000`, 3 workers, 90 s timeout; whether it writes under `$HOME` (the `/.gunicorn` warning seen with Drive) is to check | `HOME=/tmp` and an `emptyDir` on `/tmp` under `openshift`; check the entrypoint (it creates the user in `/etc/passwd`, which is `g=u`, so any UID of the root group works) |
| N9 | **pymta.** Env `PYMTA_SMTP_BIND_PORT=2525`, `PYMTA_SMTP_HOSTNAME` (the MX name), `PYMTA_MAX_INCOMING_EMAIL_SIZE` = backend `MAX_INCOMING_EMAIL_SIZE`, `PYMTA_MAX_CONCURRENT_DATA`; peak memory = `concurrent data × max size × 2.2 + 64 MiB` (40 × 35 MiB gives about 3.1 GiB). STARTTLS needs one PEM with **the key first, then the chain**, read at start (SIGHUP reloads). ANCT runs it behind a load balancer with the PROXY protocol, we use `externalTrafficPolicy: Local` (M2, proven for the client address with the NLB on port 8025) | memory limit from the formula (a small default, documented), cert-manager `Certificate` with the key and the chain in one file (a Secret template or an init step to check), rollout on renewal; PROXY protocol off |
| N10 | **MPA.** The `src/mpa` image (Debian + rspamd + nginx + Ruby for the dev stack) is not published. ANCT runs stock `rspamd/rspamd` behind a Caddy with **bearer authentication** (`/checkv2`), with unbound for DNS, Valkey for rspamd state (bayes, history, persisted) and ClamAV or exav (out of the MVP). Messages bypasses the MPA if it is unreachable, so one standalone instance is enough. The backend reads `SPAM_CONFIG` (JSON): `rspamd_url` (`/checkv2` appended), `rspamd_auth` (the `Authorization` header value), `inbound_auth` (`native`, `rspamd`, `arc`...) | subchart on stock `rspamd/rspamd` + unbound + Valkey; the bearer check can be rspamd's own `Authorization`/controller password instead of a Caddy to keep it to three images (to settle by test); `SPAM_CONFIG` rendered from values with `rspamd_auth` from a Secret. A `reject` action in rspamd marks mail as spam, it is not dropped |
| N11 | **Outbound.** MVP is `relay` (`MTA_OUT_MODE=relay`, `MTA_OUT_RELAY_HOST/USERNAME/PASSWORD`); on AWS port 25 outbound is blocked, so a relay on 587 (SES SMTP) is a separate test that needs a SES identity | `smtp.relay` values with an `existingSecret`; the real DKIM-signed send is a done criterion that needs the user's relay |
| N12 | **Bootstrap.** migrate, `search_index_create`, bucket and CORS creation (dev only here), superuser; the `search_index_create` job needs OpenSearch reachable and its CA (`OPENSEARCH_CA_CERTS`) | Jobs as for Drive; the superuser guard of D-lessons (off by default with OIDC only) |
| N13 | **OpenSearch on the SNO is the operator's with TLS and the security plugin** (WP-0003): `OPENSEARCH_URL` carries the credentials, `OPENSEARCH_CA_CERTS` points to `ca.crt` only (the Secret also holds `ca.key`, mount `ca.crt` alone) and the `opensearch` ServiceAccount, Role and RoleBinding for the SCC `lsn-opensearch` (ADR-0020) must exist in the **test namespace** (a user command, the permission check of the assistant session refused it last time) | the test namespace gets `rbac-per-namespace.yaml`; the exact command is prepared for the user |
| N14 | **Probes:** backend `/__lbheartbeat__/` and `/__heartbeat__/` (the latter needs a valid Host), frontend `/__lbheartbeat__`, pymta metrics `:9100`. The Docker HEALTHCHECK sends `X-Forwarded-Proto: https` and a Host | probes with `httpHeaders` Host + `X-Forwarded-Proto` like the image HEALTHCHECK |

### Test bed and order

1. Namespace `lsn-messages-test` on the SNO (`environments/openshift/lasuite-dev/retired-test-beds/messages-test/`): CNPG `pg`, one Valkey with AOF, the bucket `startx-lsnsno-messages`, and the OpenSearch of the platform or a smoke cluster (to settle with lsn-main, see the questions), Keycloak realm from WP-0007.
2. Chart, step by step like Drive: `openshift` flag and Routes, the core (frontend, backend, beat, workers), jobs, `oidc.preset`, `s3`, placement, then pymta with the LoadBalancer and the certificate, then the `mpa` subchart.
3. Proof: login, an inbound mail through the NLB on port 8025 (the pattern of the WP-0003 test, port 25 from outside cannot be shown from the user's network), search through OpenSearch with a prefix (WP-0009), an import with a browser upload to the real bucket (the user), a mail out through a relay.
4. Publication as `oci://quay.io/startx_lsn/charts/messages` once the Quay repository exists, then the kind pin (the kind stack gets Messages in a later step).

### Questions for lsn-main and the user

- OpenSearch for the SNO test bed: the smoke cluster of WP-0003 was deleted (the operator, the SCC and the Tuned profile stay). A dedicated test cluster in `lsn-messages-test` (1 node, TLS, about 2.4 GiB) or the platform one when lsn-operator creates it (v0.6)? Proposal: a dedicated one now.
- The relay for the outbound proof: SES SMTP (needs the user's AWS), or another smarthost the user has.
- The three Quay repositories and the CI credentials above.

## Progress (2026-12-09)

- **Chart** `src/helm/messages` in `lsn-messages` `devel` (local commits `2f59d87b`, `b9237e70`): frontend, backend, `worker-beat` (one replica, `Recreate`), three worker pools with the scheduler disabled (`default`, `imports`, `reindex`),
  the `migrate` and `search-index` Jobs, an optional superuser Job (off), pymta with a `LoadBalancer` Service (`externalTrafficPolicy: Local`), a metrics Service of its own, a cert-manager `Certificate` (cert and key as two files)
  and a rollout annotation (holding only the Secret name until `394b3a9a`, see "pymta certificate rollout" below), an optional stock rspamd, Route under `openshift` (an Ingress elsewhere), `oidc.preset`, placement keys on every component, `existingSecret` for every secret, `OPENSEARCH_INDEX_PREFIX`,
  `HOME=/tmp` and Caddy trusted proxies under `openshift`. `tests/openshift.sh`: 53 checks with `helm template` only, `helm lint` clean, a server-side dry run of every object on kind.
  Not done yet: NetworkPolicies, a CronJob list, the `identity_sync` settings (they go through `envVars`), a Valkey subchart (the connection is a URL).
- **Decision:** the `mpa` is written as templates of the chart (`mpa.enabled`), not as a subchart of its own: nothing to package, and the chart stays one OCI artifact.
- **Workflows** in `lsn-messages` (`a9231a49`): `startx-chart-oci.yml` (the chart) and `startx-images-quay.yml` (the backend image, `quay.io/startx_lsn/messages-backend:<appVersion>-startx.<run>`, amd64, `runtime-prod`). They need the Quay repositories
  `messages-backend` and `charts/messages` to exist before the first push of `devel`.
- **SNO test bed** `lsn-messages-test` (`environments/openshift/lasuite-dev/retired-test-beds/messages-test/`): CNPG, Valkey, the Secrets, the Keycloak client secret reset. First install with the search and S3 off and pymta off, upstream `main` images by digest:
  all pods **Running under `restricted-v2`** with an assigned UID (`1000800000`, group `root`), gunicorn works with `HOME=/tmp`, the migrate Job runs, `/`, `/api/v1.0/config/` and `/admin/login/` answer 200 through the Route,
  and `/api/v1.0/authenticate/` redirects to the lab realm with the client `messages`.
  Two findings fixed on the way: the backend has **no `/__lbheartbeat__/`** (404): `/__heartbeat__/` checks the database, so it is readiness and startup only and the liveness probe is a TCP one;
  and the OpenSearch CA volume must only be mounted when the search is on.
- **Inbound mail through the NLB (2026-12-09, port 8025, search and S3 off):** pymta runs under `restricted-v2` (read-only root filesystem, no capability), the cert-manager `Certificate` (a self-signed `Issuer` of the test namespace, `20-issuer.yaml`)
  is mounted as two files and STARTTLS is advertised. From the workstation, through the AWS NLB (source range limited to its address as a /32, never committed): the greeting carries the MX name, STARTTLS works (TLS 1.3), a message to an existing
  mailbox is accepted and **appears as a message and a thread in the database** (not spam, no filter yet), a message to an unknown address is refused with `550 5.1.1 No such recipient`, and pymta logs the **real client address**
  (`externalTrafficPolicy: Local`, no PROXY protocol). pymta calls the backend Service over plain HTTP and warns that the JWT crosses the cluster network in clear (the token is signed and short-lived; a NetworkPolicy is the answer, not done yet).
  Port 25 itself stays unproven from the user's network (outbound 25 is filtered), as in WP-0003.
- **OpenSearch, S3 and search (2026-12-09, after the user's two commands):** the dedicated OpenSearch cluster of `lsn-messages-test` is `green` (TLS, the SCC `lsn-opensearch` for the `opensearch` ServiceAccount only, the CA mounted as `ca.crt` alone), the `search-index` Job created the index over TLS with the CA checked,
  and a reindex then a search through the API finds the inbound mail (2 documents, thread and message). Against the **real bucket** `startx-lsnsno-messages`: the API mints a presigned `PUT` for an import, the upload answers **200**,
  the CORS preflight from the app origin answers 200 with `ExposeHeaders: ETag`, an anonymous read answers 403, and the objects are cleaned. These ran with the upstream `main` images, so without the index prefix (it needs the STARTX backend image, built by CI after the push).
- **Finding, a real bug: multipart imports fail on AWS S3.** The part and complete routes take the upload id from the URL with the router's default pattern `[^/.]+`, and AWS upload ids hold dots (`OTy8hn.SKb_Yr...`): the first part answers **404**. The single `PUT` works, the multipart path (large archives) does not.
  Fixed in `lsn-messages` `484aa5d7` (`lookup_value_regex = "[^/]+"`) with a test that fails without it (`NoReverseMatch`) and passes with it; it needs the STARTX backend image to be seen on the SNO. A candidate for WP-0011, with the prefix.
- **Outbound relay:** the chart reads the relay `host:port`, user name and password from one Secret (`smtp.relay.existingSecret`, `hostKey`) and `smtp.tlsSecurityLevel` sets `MTA_OUT_SMTP_TLS_SECURITY_LEVEL` (`secure` for the test): nothing names a provider. `messages-relay.yaml` of the test bed is the overlay.
  The test mailbox is `test@mail.lsnsno.startx.fr`, with its DKIM key (selector `stmessages`, RSA 2048, stored encrypted in PostgreSQL). To prove: the DNS record published by the user, the Secret created, a mail sent to an address the user owns, `dkim=pass` in its headers.
- **Publication and the STARTX image (2026-12-09, after the user's push go):** chart `oci://quay.io/startx_lsn/charts/messages` `0.1.0-startx.1` (`sha256:11cf89ff…`) and `0.1.0-startx.2` (`sha256:62642a2c…`, from `b32caba0`, with the extra volumes), image `quay.io/startx_lsn/messages-backend:0.10.0-startx.1`
  (index `sha256:b9323255…`, linux/amd64, built from `d955c7e6`, so with `OPENSEARCH_INDEX_PREFIX` and the multipart fix). The test bed now runs the **published chart by digest** and the STARTX backend image by digest
  (`messages-overlay.yaml`; the frontend and pymta stay the upstream `main` images by digest). All pods Running under `restricted-v2`.
- **Proofs with the STARTX image on the SNO:**
  - **Multipart import on the real bucket:** an AWS upload id (it holds a dot) now resolves on the part route (**201**), the part `PUT` to S3 answers **200**, the multipart completes (**204**) and the object has the right size; cleaned.
  - **`OPENSEARCH_INDEX_PREFIX`, two prefixes on the real OpenSearch:** with the default the index is `messages` (2 documents, the search finds the mail). Prefix `tenant1_` makes `tenant1_messages`, prefix `tenant2_` makes `tenant2_messages`, both empty
    and found nothing; after a reindex under `tenant1_` it holds 2 documents and its search finds the mail, while `tenant2_` stays at 0 and `messages` is untouched. The two test indices were deleted.
    This is WP-0009's done criterion, on the SNO. The proof switches the setting inside one Django process; the role pattern `<prefix>*` of lsn-operator is its own test.
- **Browser login:** the user confirmed on 2026-12-09 that the Messages login works on the SNO. They also wrote "Kind aussi"; Messages is not in the kind environment (`environments/kind` has no Messages), so what that refers to is not established here.
- **Messages on kind (2026-12-09):** `environments/kind` has Messages from the published chart (`0.1.0-startx.2`) and the three images by digest, with a small OpenSearch (512 MiB heap, no security plugin), one worker pool and no spam filter, the database, the bucket and the Keycloak client made by presync Jobs.
  Proven: the whole OIDC login through the Keycloak realm `docs` (user `docs`, `users/me` answers), an inbound mail through a port-forward to pymta (no LoadBalancer on kind) delivered and found by the search, an import `PUT` through MinIO at its public name,
  and a multipart upload (part `PUT` 200, completion 204). Memory: about 2.1 GiB for the namespace, the kind node 6.3 to 8.9 GiB. Two things the first installs taught: a secret on `backend.envVars` is not seen by the workers (use the top-level `envVars`),
  and pymta needs `MDA_API_SECRET` in its own `envVars` (or the shared Secret). Not done: the browser, the outbound mail, rspamd.
- **Outbound mail with DKIM through an authenticated SMTP relay (2026-12-09, 01:54:38 UTC):** the relay settings come from one Secret (`host`, `username`, `password`, port 587 with STARTTLS) and the TLS level is `secure` (mandatory STARTTLS, chain and host name checked).
  A draft created and sent through the API as a user with the sender role on `test@mail.lsnsno.startx.fr` is picked up by the `outbound` queue of the worker, handed to the relay, which accepted it with no refused recipient (worker log: `status=delivered`, delivery status `SENT_EXTERNAL`),
  to an address the user verified on the relay side. The stored message carries the signature `DKIM-Signature: v=1; a=rsa-sha256; c=relaxed/simple; d=mail.lsnsno.startx.fr; s=stmessages`, and the public record `stmessages._domainkey.mail.lsnsno.startx.fr`
  holds exactly the key of the database (compared before sending). `Message-ID: <179678127825.13.13415611881245614616.lstmsgs@mail.lsnsno.startx.fr>`.
  **The verdict at the receiver:** `dkim=pass` for `d=mail.lsnsno.startx.fr` at the first receiving hop (ARC results), and `dmarc=pass`. The relay also signs with that domain, so the verdict of the `s=stmessages` signature itself is not isolated. The signature is present in the sent message and its key matches DNS.
  The mail then went to spam after being forwarded; the user did not want that followed up.
- **Test bed back to the default outbound mode (2026-12-09):** the relay Secret, the sender identity at the relay and the DKIM record were deleted by the user. The release now runs without the relay overlay: `MTA_OUT_MODE` is the application default and no relay variable is set (checked in a worker).
  The mail domain `mail.lsnsno.startx.fr` has no DKIM record published any more.
- **Spam filter (2026-12-09):** stock `rspamd/rspamd` 4.3.2, Valkey and unbound, by digest, no antivirus, all three **Running under `restricted-v2`** (arbitrary user ID, read-only root filesystem, no capability). rspamd's configuration is a ConfigMap in `local.d`, the writable paths are `emptyDir` volumes, `SPAM_CONFIG` carries its address.
  Three things found by running it: unbound cannot bind port 53 without a capability (it listens on 5353, the Service answers on 53); a TCP probe on a port name declared for two protocols is not resolved (the number is used); and rspamd answers a first mail with a **soft reject** (greylisting), which Messages holds back for its deferral time, so greylisting is off by default.
  **Scored mails:** posted to rspamd, the GTUBE test string gets `reject` at 15.0 and a clean mail `add header` at 7.0 (below the reject threshold). Through the NLB, the GTUBE mail is stored with `is_spam` true and the clean one with `is_spam` false (marked `possible`).
  Not done: the DNS lists reached through unbound were not checked one by one, the bayes state was not exercised, no antivirus.
- **Spam filter images and Valkey (2026-12-09, night):** the chart pins rspamd `4.3.2`, Valkey `8.1.12-alpine` and unbound by digest (`lsn-messages` `f56c07e5`, published as chart `0.1.0-startx.4`); unbound publishes no version tag, only `latest`, so the digest is the only pin.
  The Valkey of the spam filter has **no password**: it relies on the NetworkPolicies of lsn-operator `v0.8` to keep other pods out.
- **pymta certificate rollout (2026-12-09, `lsn-messages` `394b3a9a`, chart `0.1.0-startx.5`):** pymta reads its certificate once, at start. The pod annotation `messages.startx.fr/tls-secret` held the Secret name, which never changes, so nothing rolled the pods after a renewal.
  It now holds a hash of `tls.crt` when the Secret can be read at render time (`helm upgrade`), so the next upgrade after a renewal rolls the pods. A renewal alone still does not: use a reloader, or restart the Deployment.
  When the chart is rendered offline (lsn-operator, GitOps), the annotation stays the Secret name, so lsn-operator must own that rollout when it takes Messages over (`v0.7`).
- **Beat waits for the migrations (2026-12-09, `lsn-messages` `d54f45eb`, chart `0.1.0-startx.6`):** found on the SNO dev platform: the beat is a worker with the embedded scheduler, started with everything else on a first install. Started before the `migrate` Job, its scheduler process died on a missing `django_celery_beat` table while the worker stayed Ready, so no periodic task ran and no mail was indexed. The beat Deployment now has an init container `wait-for-migrations` (`manage.py migrate --check`, every 5 s, up to 120 tries, one log line per try, same image, environment, volumes and security context as the beat). `tests/openshift.sh` checks that only the beat has it. Published as `0.1.0-startx.6` (`sha256:33610ea8e444748dbcb6ff7cc3d8afe30e22bd0a174e329ae4c61bcd7d1ecb41`) and installed on the SNO dev platform: the init container ends after one try on an upgrade and the beat schedules again, and the search proof passes (a delivered mail is found in about 30 s). The wait on an empty database was only simulated.
- **Full name from Keycloak (2026-12-09, `lsn-messages` `79d1ccee`, chart `0.1.0-startx.7`, `sha256:9a5d2b741f92e05b6f20f3052b1180fde64ba4a21079d6d7c1e6911fd651e240`):** found on the dev platform after the real sign-in: Docs and Drive stored `Docs One`, Messages stored no name. The preset `oidc.preset: keycloak` set the endpoints and scopes but not `OIDC_USERINFO_FULLNAME_FIELDS`; the application default `first_name,last_name` does not match the claims `given_name` and `family_name` that Keycloak sends. The preset now sets `given_name,family_name` (an `envVars` entry still wins; the `proconnect` preset leaves it to the application, to confirm at `v0.11`, with ProConnect). The application has no setting for the short name. Installed on the SNO dev platform (`--reset-then-reuse-values`): the running backend has `OIDC_USERINFO_FULLNAME_FIELDS=given_name,family_name`, and the claims of `docs1` (`given_name` Docs, `family_name` One) give `full_name` `Docs One` through the application's own `get_extra_claims`. The stored user keeps an empty name until its next real sign-in; that sign-in is the user's.
- **What is left in WP-0006 (2026-12-09, reconciled again with the task list later the same day):** the open items are NetworkPolicies (lsn-operator, `v0.8`), the kind half of the end-to-end
- **Kind half moved to `v0.9` (2026-12-10, answer of lsn-operator):** it was not done in `v0.7`. The `v0.7` e2e on kind (operator WP-0005 S6) covers single sign-on, global logout, a Drive upload and a Messages sign-in, with no outbound mail and no rspamd. The item is in lsn-operator WP-0005, `v0.9` section, commit `6967c50` (not pushed when written).
  test (outbound mail and rspamd are not shown there; rspamd is off; `v0.7`, when the operator deploys Messages), inbound on the real port 25 (unproven from the user's network; `v0.9` since the replan of 2026-12-10, with the platform LoadBalancer for inbound mail), and the upstream issue and pull request (WP-0011, after `v1.0.0`). The CI lint of both profiles is done (`startx-chart-test.yml`, first run green on 2026-12-09), and the `identity_sync` settings are tested against Keycloak; only their wiring in the overlay is left (the operator writes the Secret `<suite>-messages-identity-sync`). The done criteria: login (the user, SNO), inbound through the NLB (port 8025), outbound with DKIM (relay), rspamd scoring: all four shown.
- **Backend suite on the fork (WP-0009):** 4592 passed, 14 failed on the first run with 2 xdist workers: 5 were my own tests asserting the plain index name under xdist (fixed in `6894a54d`), 9 fail identically on the untouched commit `b8602af0` in this local podman stack (admin pages need the collected static manifest, two end-to-end outbound tests need a mail catcher).
