# Drive on OpenShift

- Upstream: [suitenumerique/drive](https://github.com/suitenumerique/drive), fork `lsn-drive`
- Audited: `lsn-drive` @ `6d3db091` (2026-12-03), chart `src/helm/drive` 1.2.0
- Date: 2026-12-07. Read-only audit; nothing was run on a cluster.
- Line references (`L`) point to `src/helm/drive/values.yaml` unless another file is named.

| Helm maturity | OpenShift readiness | Blockers |
|---|---|---|
| **3/5** | **Amber** (Red if office editing is in scope) | The media and media-preview ingresses need a chart template change. S3 must be reachable from browsers. |

## Architecture

`docs/architecture.md` is short. The table below was rebuilt from the chart and the settings.

| Component | Stack, port | Role | Data |
|---|---|---|---|
| frontend | Next.js static on nginx-unprivileged, `:8080` | UI | – |
| backend | Django + DRF, gunicorn WSGI `:8000` (3 workers) | `/api/v1.0/`, `/external_api`, `/admin`, WOPI | PostgreSQL (item tree, accesses), S3 (files, previews) |
| celery workers | one Deployment per `backend.celeryWorkers` entry (one per queue) | async jobs | – |
| celery beat | `replicas: 1`, RollingUpdate | periodic jobs | schedule in `/tmp` |
| media / media-preview | ingress-nginx `auth_request` to `/api/v1.0/items/media-auth/`, then S3 | protected downloads | – |

- **Browsers upload straight to S3** using a presigned policy (`core/api/utils.py` L107-130, `AWS_S3_DOMAIN_REPLACE`).
  The S3 endpoint therefore needs a public Route with valid TLS and CORS.
- **Other external services**:
  - WOPI editors, Collabora and/or OnlyOffice (`WOPI_CLIENTS`, `WOPI_<X>_DISCOVERY_URL`).
  - Find.
  - Malware detection: `DummyBackend` by default, or file-scanner.
  - DeployCenter entitlements, which use the `siret` claim.
  - Optional: DS Proxy, PostHog, Sentry.

## Publication and lifecycle

- **Repository**: GitHub Pages `https://suitenumerique.github.io/drive/`.
- **Versions**: chart 1.2.0 (2026-12-02) with `appVersion: latest`; every default tag is `latest`.
- **Cadence**: 47 chart versions since 2025-05; app releases about once a week (v1.1.1 on 2026-11-23).
- **CI**: same release workflow and the same `helmfile lint` as Docs. The helmfile still pins chart `0.25.0`.
  There are no tests and no schema.
- **Objects deployed**:
  - Jobs: migrate, createsuperuser, generic, configure-wopi. They are plain Jobs with Argo CD annotations, not Helm hooks.
  - 4 CronJobs: clean-pending-items, purge-deleted-items, and two malware checks.
  - PDBs on backend and frontend.
  - ServiceMonitor and PodMonitor.
  - 7 Ingresses: main, admin, media, media-preview, metrics, posthog, posthog-assets.
- **Weaker than Docs**:
  - `securityContext` is `null` by default (L270, L577).
  - No `serviceAccountName`.
  - No `envFrom`, only `secretKeyRef` per variable.
  - No HPA, no NetworkPolicy, `resources: {}`.
- **Celery beat**:
  - The rollout strategy is RollingUpdate, so two beats run for a short time during an upgrade.
  - Its probe runs `celery inspect ping`, which checks the workers, not beat.

## Images

- **backend**: `USER 1001:127`, `chmod g=u /etc/passwd`, plus an entrypoint that adds the user. It only writes to `/tmp`.
- **frontend**: `nginx-unprivileged`, `USER 1001:127`, port 8080.
- **No UID is hard-coded in the chart.** With `securityContext: null`, the restricted-v2 SCC fills in the values itself.

## OpenShift findings

| # | Finding (evidence) | Effect | Fix class |
|---|---|---|---|
| R1 | `/media/` and `/media/preview/` use `auth-url`, `auth-response-headers`, `upstream-vhost` and regex paths. A `configuration-snippet` adds the CSP, `X-Content-Type-Options` and relays `Content-Disposition` through `auth_request_set` (L75-155; `_helpers.tpl` L295-323) | Downloads and previews are broken, or exposed without protection | **template**: media auth proxy ([ADR-0013](../../adr/ADR-0013-media-auth-proxy.md)) based on the Compose config `docker/files/etc/nginx/conf.d/default.conf`. The backend reads the header `HTTP_X_ORIGINAL_URL` (hard-coded, `core/api/viewsets.py` L2075-2096) |
| R2 | Browsers upload straight to S3 | S3 needs a Route with TLS and CORS | **values / platform**: `AWS_S3_DOMAIN_REPLACE`, plus an S3 Route on ODF or the customer's S3 |
| R3 | No Route templates | Same as Docs D4 | **values** short term, **template** for native Routes |
| R4 | WOPI editors: Collabora needs extra capabilities, OnlyOffice DocumentServer runs as root | Cannot run under restricted-v2 | **architectural**: dedicated SCC, or external editors. Out of the MVP ([ADR-0014](../../adr/ADR-0014-deployment-waves-and-mvp.md)) |
| R5 | `securityContext` `null`, no ServiceAccount | Admitted, but no dedicated SA and no restricted defaults on vanilla Kubernetes | **values** (securityContext) and **template** (SA) |
| R6 | The example values use `OIDC_USER_FIELD_TO_SHORTNAME` and `OIDC_USER_FIELDS_TO_FULLNAME` (examples L46-47), but the settings read `OIDC_USERINFO_*` | Silently ignored on every platform | documentation fix (small upstream PR) |
| R7 | Metrics allowlist annotation, PostHog ExternalName | Same as Docs D7/D8 | **values** |

## Identity

- **Libraries**: `django-lasuite[all]==1.0.0`, `mozilla-django-oidc<5`.
  - AUTO detection of the userinfo format is present.
  - Issuer tracking is not.
- **Same `OIDC_*` settings as Docs, with these differences**:
  - The essential claims variable is **`OIDC_USER_INFO`** (`OIDC_USERINFO_ESSENTIAL_CLAIMS` in Docs).
  - **`OIDC_STORE_CLAIMS`** stores claims such as `siret` on the user. They feed the DeployCenter entitlements and the metrics API.
  - `OIDC_REDIRECT_FIELD_NAME` defaults to `returnTo`.
- **Switching providers is pure configuration.** With Keycloak, add a `siret` user-attribute
  mapper, or use the local entitlements backend.

## Feature flags

**`openshift`**: same as Docs, minus the UID stripping. It also adds:

- a restricted default securityContext;
- support for `serviceAccountName`;
- Routes for main, admin and metrics;
- one media auth proxy that serves both media paths and keeps the CSP, `nosniff` and
  `Content-Disposition` headers in native nginx.

WOPI stays out of the chart.

**`oidc.preset`**: same helper as Docs, but with Drive's variable names (`OIDC_USER_INFO`,
`OIDC_STORE_CLAIMS`). Because the names differ between products, the preset lives in each
chart; a shared library chart would not fit.

## Upstream contribution candidates

- Media auth proxy (shared design with Docs).
- `envFrom` and `serviceAccountName`.
- Fixed environment variable names in the example values.
- `Recreate` strategy for celery beat.
- Bump the helmfile chart version.

## To verify on a cluster

- S3 presigned uploads through an ODF route.
- Collabora under a dedicated SCC (wave 3).
