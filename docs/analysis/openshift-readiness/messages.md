# Messages on OpenShift

- Upstream: [suiteterritoriale/messages](https://github.com/suiteterritoriale/messages) (formerly
  `suitenumerique/messages`). Fork: `lsn-messages`.
- Audited commit: `lsn-messages` @ `b8602af` (2026-12-07), 91 commits after v0.10.0.
- Date: 2026-12-07. This is a read-only audit; nothing was run on a cluster. Behaviour under an
  arbitrary UID was inferred from the Dockerfiles and the code.

| Deployment maturity | OpenShift readiness | Main gap |
|---|---|---|
| **2/5** on Kubernetes (3/5 on its own Scalingo/Ansible paths) | **Amber**: the web tier is near green; the mail edge needs platform work | **There is no Helm chart.** STARTX writes one ([WP-0006](../../wp/WP-0006-messages-helm-chart.md)) |

## Architecture (current `main`)

```mermaid
flowchart LR
  Internet((Internet MTAs)) -- "SMTP :25" --> LB[LoadBalancer Service<br/>MetalLB / cloud LB]
  LB -- "25 → 2525" --> PYMTA[pymta inbound]
  PYMTA -- "HTTP /api/v1.0/inbound/mta/* (JWT)" --> BE
  Browser((Users)) -- HTTPS --> RT[Route]
  RT --> FE[frontend: Caddy + SPA :8080]
  FE -- "/api /admin /static" --> BE[backend: gunicorn :8000]
  BE --> PG[(PostgreSQL: data, mail blobs, DKIM keys)]
  BE --> RD[(Redis / Valkey)]
  BE --> OS[(OpenSearch)]
  BE --> S3[(S3: imports, blobs, exports)]
  W[Celery workers + one beat] --> PG & RD & OS & S3
  W -- "HTTP /checkv2" --> MPA[rspamd + Valkey + unbound]
  W -- "SMTP: relay (MVP) or direct" --> Remote((Remote MX / smarthost))
  BE -- OIDC --> IdP[Keycloak]
  BE -. "Admin REST API (identity_sync)" .-> IdP
```

Key facts:

- **There is no MTA-out container.** The Celery workers send outbound mail themselves, in one of two modes:
  - `MTA_OUT_MODE=direct` (the default): straight to the recipient's MX, optionally through SOCKS5 proxies.
  - `relay`: through a smarthost.
- **DKIM signing happens in the backend.** Each domain has its own key, stored encrypted in PostgreSQL
  and protected by `SALT_KEY`.
- **Inbound delivery is synchronous.** pymta calls the backend at RCPT time and again at DATA time.
  It has no queue and keeps nothing on disk. The Postfix `mta-in` image is deprecated.
- **Mail bodies live in PostgreSQL by default.** Tiered storage (`MESSAGES_BLOBS_OFFLOAD_ENABLED`) moves
  them to S3, and that migration is one-way. Size PostgreSQL as a mail store, or enable offload early.

## Components

| Component | Image | Process, ports | Notes |
|---|---|---|---|
| frontend | `ghcr.io/suitenumerique/messages-frontend` (distroless, uid 65532) | Caddy `:8080` | Serves the SPA and proxies `/api`, `/static`, the admin and `/__heartbeat__` to `MESSAGES_FRONTEND_BACKEND_SERVER`. Always sends `X-Forwarded-Proto: https`. Set `XDG_CONFIG_HOME=XDG_DATA_HOME=/tmp/caddy`. |
| backend | `messages-backend` (Debian slim, **image USER empty = root**) | gunicorn `:8000` | `/__heartbeat__/`, `/__lbheartbeat__/`, metrics with a bearer token. `SECURE_SSL_REDIRECT` is hard-coded ([#630](https://github.com/suiteterritoriale/messages/issues/630)). |
| workers | backend image, `python worker.py` | none | Queues: management, inbound, outbound, default, imports, reindex. Beat is embedded unless `--disable-scheduler` is passed (DB scheduler). |
| pymta | `messages-mta-in-py` (distroless, uid 65532, read-only rootfs, no capabilities) | SMTP (`PYMTA_SMTP_BIND_PORT`), metrics `:9100` | PROXY v1/v2 optional. About 640 MiB with default limits. Reloads its TLS certificates on SIGHUP. |
| MPA (spam filter) | The repository's `src/mpa` is dev-only and **not published**. ANCT production uses stock `rspamd/rspamd`, ClamAV or exav, unbound and Valkey. | rspamd `:11333` (`/checkv2`) | Wired through `SPAM_CONFIG`. |
| socks-proxy | `messages-socks-proxy` (Dante, root, host network) | `:1080` | Holds the outbound IPs. Its hostname becomes the EHLO name. Out of the MVP. |
| messages-keycloak | Keycloak 26.8.2 + Caddy, uid 1000/gid 0 | `:8080` | Adds three providers: the `lst-dsfr` theme, the `map-group-attribute` script mapper and `bulk-role-membership`. |

Published images are on `ghcr.io/suitenumerique/messages-*`, with tags up to 0.10.0, multi-arch.
The `ghcr.io/suiteterritoriale/...` path returned 403. Pin images by digest and mirror them.

## Dependencies

- **Required**:
  - PostgreSQL.
  - Redis or Valkey, with AOF.
  - S3. Browsers upload imports to it directly, so it must be public and allow CORS.
  - An OIDC provider.
- **OpenSearch 2.19**: mandatory in practice. `OPENSEARCH_INDEX_THREADS=False` turns it off, but mailbox
  search goes with it. OpenSearch needs `vm.max_map_count`.
- **DNS records**:
  - On the technical domain: `mx1`/`mx2` pointing to the inbound LB IPs, and `_spf.<tech>`.
  - On each customer domain: MX, SPF `include:`, DKIM `stmessages._domainkey`, and DMARC.
  - PTR records on the egress IPs.
- **Optional**: Drive (`DRIVE_BASE_URL`), CalDAV/Calendars, AI, push notifications, DeployCenter
  entitlements, Sentry, and imports (IMAP/PST/MBOX up to 50 GiB, in the `imports` queue).

## Identity

Messages separates two roles:

| Role | Setting | Provider | Function |
|---|---|---|---|
| Authentication | `OIDC_*` | any OIDC provider | Standard relying party. Mailboxes are matched by email. `OIDC_AUTH_REQUEST_EXTRA_PARAMS` defaults to `acr_values=eidas1`. `OIDC_CREATE_USER` defaults to **False**. |
| Provisioning | `IDENTITY_PROVIDER=keycloak` | **Keycloak only** | For domains with `identity_sync`, a mailbox created by an admin becomes a Keycloak user (username = email) in the group `<prefix><domain>`. This needs a service-account client with user-management rights. It also enables password reset and mandatory TOTP. |

- **The Keycloak admin API is not required.** ProConnect alone works with `oidc_autojoin` domains and
  shared mailboxes.
- Creating addresses for people who have no identity yet requires Keycloak.
- This fits [ADR-0011](../../adr/ADR-0011-identity-federation-keycloak-broker.md): the apps use Keycloak,
  ProConnect is federated into it, and Messages' `identity_sync` targets that same Keycloak.
- **Upstream asks for the `messages-keycloak` image.** We use the standard RHBK image instead
  (ADR-0011). Consequences:
  - `identity_sync` works.
  - Mandatory TOTP per domain (`bulk-role-membership`) is lost.
  - Custom-attribute claims (`map-group-attribute`) are lost.
  - The `lst-dsfr` theme is lost.

## OpenShift findings

| # | Finding | Fix class | MVP decision |
|---|---|---|---|
| M1 | Inbound SMTP on port 25: the router only carries HTTP and TLS with SNI. | **architectural + template** | LoadBalancer Service on **MetalLB L2** ([ADR-0014](../../adr/ADR-0014-deployment-waves-and-mvp.md)) |
| M2 | pymta needs the client IP. | **values + template** | `externalTrafficPolicy: Local`, no PROXY protocol. NetworkPolicy. |
| M3 | Privileged port 25. | **values** | `PYMTA_SMTP_BIND_PORT=2525`, Service 25 → 2525. |
| M4 | The STARTTLS certificate is reloaded only on SIGHUP. | **template** | cert-manager Certificate, plus a rollout on renewal. |
| M5 | The backend image runs as root; only `/tmp` is written. | **values** (upstream image PR: non-root USER) | Arbitrary UID, `/tmp` emptyDir. |
| M6 | Caddy writes its state under `$HOME`. | **values** | XDG variables set to `/tmp/caddy`. |
| M7 | Beat is embedded in every worker. | **template** | One `worker-beat` Deployment (1 replica, Recreate). The other workers get `--disable-scheduler`. |
| M8 | No bootstrap jobs. | **template** | Jobs for migrate, `search_index_create`, bucket/CORS creation, and the superuser. |
| M9 | Outbound mail needs an IP with a good reputation and a PTR record, and the EHLO name is the pod's FQDN when no proxy is used. | **architectural** | **Relay mode (smarthost)** in the MVP. Upstream PR proposed: an `MTA_OUT_EHLO_HOSTNAME` setting. |
| M10 | socks-proxy runs as root with host networking. | **image / architectural** | Not deployed. |
| M11 | The MPA image is dev-only. | **template + image choice** | **Stock rspamd + Valkey + unbound, no antivirus** in the MVP. ClamAV or exav in wave 3. |
| M12 | OpenSearch needs `vm.max_map_count`, and the upstream chart uses a privileged init container. | **platform** | Node Tuning Operator, or the operator with `setVMMaxMapCount: false`. |
| M13 | `SECURE_SSL_REDIRECT` is hard-coded, so plain-HTTP calls inside the cluster get a 301. | **upstream** | In-cluster calls go through the frontend Service. Support issue #630. |
| M14 | `*_FILE` secrets are on `main` but not in v0.10.0. | **values** | `envFrom` Secrets for now. |

## Upstream status

- **No chart upstream.** The self-hosting doc says: "might be supported in future releases with official
  Helm charts". No helm/k8s issue, PR or branch exists, and Discussions are off.
- **How ANCT runs it**: the web tier and the workers on Scalingo. pymta, socks-proxy, MPA and Keycloak run on
  Debian/Podman VMs, deployed with [suiteterritoriale/ansible](https://github.com/suiteterritoriale/ansible).
  This is the best functional specification for a chart.
- **Third-party charts**: none targets OpenShift. Their licences (EUPL, AGPL) forbid copying their templates
  into an MIT upstream contribution. Study the designs only.
  - [MinBZK/mijn-bureau-infra](https://github.com/MinBZK/mijn-bureau-infra) (Dutch government, EUPL-1.2, active):
    pymta on 2525 behind an LB on port 25 with `externalTrafficPolicy: Local`, plus an rspamd chart.
  - Wqrld/messages (MIT, one commit).
  - corentingiraud/ownsuite (AGPL).
- **Project activity**:
  - Releases v0.1.0 (2026-01) to v0.10.0 (2026-09-29).
  - 122 commits in the last 90 days, about 19 contributors.
  - 219 stars.

## Chart to write

Location: `lsn-messages` `src/helm/messages`, MIT, following the layout of the La Suite charts
([ADR-0012](../../adr/ADR-0012-openshift-support-in-upstream-charts.md)). Contents:

- **frontend**: Deployment + Service.
- **backend**: Deployment + Service + HPA.
- **worker-beat**, plus a list of workers: `rest`, `imports`, `reindex`, and an optional `outbound`.
- **pymta**:
  - LoadBalancer Service 25 → 2525 and a metrics Service.
  - PDB and anti-affinity.
  - cert-manager certificate.
- **Jobs**, Route/Ingress, NetworkPolicies, ServiceMonitors, and a ServiceAccount.
- **Optional `mpa` subchart**: rspamd + Valkey + unbound. Antivirus comes later.

The effort is estimated at **M (≈ 10–14 person-days)** for the MVP scope (relay, no antivirus). It would be
L (15–21 days) with direct delivery and the full MPA.

## Upstream contribution candidates

- The chart itself. A person first opens an issue upstream and cites the demand from MijnBureau and Wqrld.
- An SSL-redirect setting (#630).
- An `MTA_OUT_EHLO_HOSTNAME` setting.
- A non-root USER in the backend image.
- A Kubernetes section in `self-hosting.md`.
