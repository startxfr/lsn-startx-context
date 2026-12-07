# Docs on OpenShift

- Upstream: [suitenumerique/docs](https://github.com/suitenumerique/docs), fork `lsn-docs`
- Audited: `lsn-docs` @ `04ef58c1` (2026-12-01), chart `src/helm/impress`, published as `docs` 6.1.1
- Date: 2026-12-07. Read-only audit; nothing was run on a cluster.
- Line references (`L`) point to `src/helm/impress/values.yaml` unless another file is named.

| Helm maturity | OpenShift readiness | Blockers |
|---|---|---|
| **4/5** | **Amber** | 2 values-only UID fixes; the `/media/` ingress needs a chart template change |

## Architecture

From `documentation/architecture.md`. Django decides who may do what; the collaboration
server owns the document content. Services authenticate to each other with
short-lived RS256 JWTs, checked against the JWKS that each side publishes.

| Component | Stack, port | Role | Data |
|---|---|---|---|
| frontend | Next.js static export on nginx-unprivileged, `:8080` | UI | none |
| backend | Django + DRF, uvicorn ASGI `:8000` | `/api/v1.0/`, `/external_api/v1.0/`, `/admin` | PostgreSQL (documents, users, rights), S3 (attachments, versions) |
| celery worker | Celery on Redis | async jobs. There is no beat: periodic work runs as CronJobs | – |
| yhub server | `@y/hub`, Node distroless, `:3002` | WSS `/collaboration/ws/`, REST `ydoc`, `activity`, `changeset`, `rollback`, `jwks` | Valkey stream (durable, AOF, no eviction), its own PostgreSQL database `yhub` |
| yhub worker | same image, `YHUB_ROLE=worker` (optional) | Yjs compaction | same as yhub server |
| y-provider | Express + BlockNote, `:4444` | `/api/convert/` (admin JWT) | stateless |
| docspec | `ghcr.io/docspec/api`, `:3000` (optional) | .docx import. **Unauthenticated**: keep it private | stateless |

- **Since 6.x the document content lives in yhub's PostgreSQL**, not in S3.
  So there are two databases and two Redis/Valkey uses; the yhub one must never evict keys.
- **External services**: OIDC, SMTP. Optional: LLM, Find, a malware scanner, Langfuse,
  Sentry and PostHog.
- **Routing**: one host for everything.
  - `/` goes to the frontend.
  - `/api/v1.0/` and `/external_api/v1.0/` go to the backend.
  - `/collaboration/ws/` and the five REST paths go to yhub.
  - `/media/` goes to S3 **after an nginx `auth_request`** to `/api/v1.0/documents/media-auth/`.

## Publication and lifecycle

- **Repository**: GitHub Pages `https://suitenumerique.github.io/docs/`. No OCI.
  Production publication on ArtifactHub is asked for in [#887](https://github.com/suitenumerique/docs/issues/887).
- **Versions**: `appVersion: latest`, and every default image tag is `latest`. Production must pin them.
- **Cadence**: 82 chart versions since 2025-05; app releases 2–3 times a month (v6.1.1 on 2026-11-26).
- **CI**: `release-helm-chart.yaml` publishes on **every push to the chart directory, on any branch**.
  `helmfile lint` runs for the dev and feature environments. There is no helm-unittest, no ct and no `values.schema.json`.
- **Docs**: README generated from `@param` annotations (545 lines), and a richly commented `values.yaml`.
- **Jobs**: migrate, createsuperuser, generic, yhub init-db, and jwt-keys (with its own SA, Role and RoleBinding).
  They are **plain Jobs**, not Helm hooks. They carry Argo CD annotations
  (`Replace=true,Force=true`, `PostSync`, sync-wave `-2`) and a 30 s TTL. That suits
  OpenShift GitOps; a plain `helm upgrade` can hit "field is immutable".
- **Other objects**:
  - PDBs on backend, frontend and y-provider.
  - ServiceMonitor and PodMonitor, with the bearer token taken from a Secret.
  - CronJobs.
  - 9 Ingresses: main, admin, collaboration-ws, collaboration-api, media, metrics, posthog, posthog-assets, redirects.
  - No subcharts, no HPA, no NetworkPolicy.
- **Kubernetes quality**:
  - Secrets: `secretKeyRef`/`configMapKeyRef` per variable, `envFrom`, `jwtKeys.existingSecret`, and `*_FILE` variables.
  - Extension points: `extraVolumes` and `sidecars`.
  - The container `securityContext` defaults to restricted values without UIDs (L342-349).
  - `resources` is `{}` by default.
  - The theme ConfigMap name is hard-coded to `docs-theme-customization`, so two releases in one namespace collide.

## Images

All images are already compatible with OpenShift's arbitrary UID.

- **backend** (`Dockerfile`)
  - Base `python:3.14-alpine`, `USER 1001:127`.
  - `chmod g=u /etc/passwd`, plus an entrypoint that adds the running UID to passwd.
  - Only writes to `/tmp`; static files are collected at build time.
- **frontend**: `nginx-unprivileged`, `USER 1001:127`, ports 8080 and 3000. `/var/cache/nginx` is group-writable.
- **y-provider**: `node:22-alpine`, `USER 1001:127`. Check that `$HOME` works under an arbitrary UID.
- **yhub**: distroless; writes nothing.
- **Job images**: the jwt-keys job uses `alpine/openssl` and `dtzar/helm-kubectl`, both root images.
  They work once the chart stops forcing the UID. `registry.redhat.io/openshift4/ose-cli`
  is the OpenShift alternative.

## OpenShift findings

Fix classes: **values** (values only), **template** (chart template change), **image**, **architectural**.

| # | Finding (evidence) | Effect on OpenShift | Fix class |
|---|---|---|---|
| D1 | yhub `securityContext.runAsUser`/`runAsGroup: 1000` (L1175-1184), also used by the yhub worker and the init-db job | restricted-v2 rejects the pods | **values**: set both to `null` |
| D2 | jwt-keys job `runAsUser`/`runAsGroup: 1000` (L1024-1033) | same | **values** |
| D3 | `ingressMedia`: `auth-url`, `auth-response-headers`, `upstream-vhost`, `configuration-snippet` (L274-301). The examples add `rewrite-target` and the regex path `/media/(.*)` (`ImplementationSpecific`). The backend is an `ExternalName` Service | The router ignores these annotations. The regex becomes a literal prefix, and ExternalName backends are not routed by default | **template**: in-chart media auth proxy ([ADR-0013](../../adr/ADR-0013-media-auth-proxy.md)). Reference config: `docker/files/etc/nginx/conf.d/default.conf` L8-32. The header name is configurable (`MEDIA_AUTH_ORIGINAL_URL_HEADER`) |
| D4 | No Route templates. The TLS secret is always `<fullname>-tls` | Ingress-to-Route only converts Ingresses whose class is empty or `openshift-default`. Without the secret, there is no TLS route | **values** short term: `className: ""`, TLS off, annotation `route.openshift.io/termination: edge`. **template** for native Routes |
| D5 | WebSocket nginx annotations `enable-websocket`, `proxy-read-timeout: 86400` (L85-88) | Ignored. HAProxy proxies WebSockets natively, with a 1 h tunnel timeout. No sticky session is needed: yhub replicas fan out through Valkey | **values**: `haproxy.router.openshift.io/timeout-tunnel` |
| D6 | `ingressRedirects` uses `permanent-redirect`/`temporal-redirect` (`ingress-redirects.yaml` L19-23) | No router equivalent | **template**, or drop the feature on OpenShift |
| D7 | Metrics IP filter through `whitelist-source-range` (L210-214) | Ignored | **values**: `haproxy.router.openshift.io/ip_whitelist`, or scrape in-cluster with user-workload monitoring |
| D8 | PostHog ingresses use ExternalName Services | Not routed | **values**: disable |
| D9 | `latest` tags, Docker Hub, third-party job images | Rate limits; disconnected clusters cannot pull | **values**: pin and mirror the images |

## Identity

- **Libraries**: `django-lasuite[all]==1.2.0`, `mozilla-django-oidc==5.0.2`. Everything is configured through environment variables.
- **OIDC settings**:
  - `OIDC_OP_*_ENDPOINT`.
  - `OIDC_OP_USER_ENDPOINT_FORMAT=AUTO`, which detects ProConnect's signed-JWT userinfo.
  - `OIDC_RP_CLIENT_ID` and `OIDC_RP_CLIENT_SECRET` (`_FILE` accepted). `OIDC_RP_SIGN_ALGO` defaults to RS256.
  - `OIDC_RP_SCOPES`, and `OIDC_AUTH_REQUEST_EXTRA_PARAMS` for `acr_values`.
  - `OIDC_USE_NONCE`, `OIDC_USE_PKCE`, and `OIDC_STORE_ID_TOKEN` (needed for logout).
  - `OIDC_USERINFO_ESSENTIAL_CLAIMS`, `OIDC_USERINFO_FULLNAME_FIELDS`, `OIDC_USERINFO_SHORTNAME_FIELD`.
  - `OIDC_FALLBACK_TO_EMAIL_FOR_IDENTIFICATION`, true by default.
  - Resource server: `OIDC_RS_*`.
- **Issuer tracking**: since 6.1.x, Docs stores the issuer of each user's `sub`.
  A migration of "users to accounts" is in progress upstream; follow it.
- **Switching providers is pure configuration.** When the IdP changes, users are
  matched again by email and their `sub` is rewritten.
- Docs needs no ProConnect-specific claim.

## Feature flags

**`openshift`** (`auto|true|false`; `auto` checks `.Capabilities.APIVersions.Has "route.openshift.io/v1"`) would:

1. drop `runAsUser`, `runAsGroup` and `fsGroup` through a helper (fixes D1 and D2);
2. render one Route per enabled ingress. The WebSocket route gets `timeout-tunnel`
   and the metrics route `ip_whitelist`. All use edge TLS with
   `insecureEdgeTerminationPolicy: Redirect`;
3. render the media auth proxy;
4. disable the redirects and PostHog ingresses;
5. use an OpenShift CLI image in the jwt-keys job.

This is about six Route templates, one helper and one proxy. No image change is needed.

**`oidc.preset`**: a helper merges default values under `backend.envVars`, and user values win.
It follows the same pattern as `jwtKeys.backendEnv` (`_helpers.tpl` L307-312). See
[identity-federation.md](identity-federation.md#chart-presets).

## Upstream contribution candidates

- The media auth proxy: it removes the dependency on ingress-nginx, which is retired.
- Optional native Routes.
- A unique, release-scoped theme ConfigMap name.
- Publish the chart from `main` only.

## To verify on a cluster

- ExternalName behaviour on OCP 4.22.
- Ingress-to-Route conversion when the TLS secret is missing.
- y-provider under an arbitrary UID.
- The docspec image under restricted-v2.
