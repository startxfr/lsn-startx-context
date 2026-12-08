# WP-0004: Docs chart on OpenShift

- Status: in progress (started 2026-12-08, needed on SNO by `v0.5`, 2027-01-08, WP-0010)
- Owner: Christophe Larue; work done by lsn-assist (Claude session, coordinated by lsn-main)
- Created: 2026-12-07 · Updated: 2026-12-08
- Related: [ADR-0012](../adr/ADR-0012-openshift-support-in-upstream-charts.md), [ADR-0013](../adr/ADR-0013-media-auth-proxy.md),
  [docs.md](../analysis/openshift-readiness/docs.md), fork `lsn-docs` (chart `src/helm/impress`)

## Objective

The `docs` chart from `lsn-docs` `devel` installs Docs on OCP 4.22 under `restricted-v2`. Login,
collaborative editing and attachments all work, and the same chart still installs on kind.

## Scope

**In** (`lsn-docs`, feature branches started from `devel`):
- the `openshift` flag;
- Route templates;
- the UID helper;
- the reference implementation of the media auth proxy;
- the `oidc` preset.

**Out:** Docspec, PostHog, AI features, find integration.

## Tasks

- [x] Write a values-only overlay that works today: set the yhub and jwt-keys UIDs to `null`, use `className: ""` with the edge annotation, and set `timeout-tunnel`. Test it on SNO.
      Done 2026-12-08, see [Overlay results](#overlay-results-2026-12-08); browser checks still to do.
- [x] `openshift: auto|true|false` helper that strips the UIDs and renders a Route per enabled ingress, with timeouts and the metrics `ip_whitelist`.
      Done 2026-12-08 in `lsn-docs` (local commit `e58a9f0f` on `devel`, not pushed), see [Helper results](#helper-results-2026-12-08).
- [x] `mediaProxy` component ([ADR-0013](../adr/ADR-0013-media-auth-proxy.md)), based on `docker/files/etc/nginx/conf.d/default.conf`.
      Done 2026-12-08 in `lsn-docs` (local commit `bb36476c` on `devel`, not pushed), see [Media proxy results](#media-proxy-results-2026-12-08).
- [x] `oidc.preset: keycloak|proconnect|none`, merged under `backend.envVars`.
      Done 2026-12-08 (`lsn-docs` commit `7db3f3db`), see [Preset, theme and placement](#preset-theme-and-placement-2026-12-08).
- [x] Make the theme ConfigMap name release-scoped.
      Done 2026-12-08 (`lsn-docs` commit `a6a6d41b`).
- [x] Complete placement per component ([ADR-0012](../adr/ADR-0012-openshift-support-in-upstream-charts.md)):
      add `topologySpreadConstraints` and `priorityClassName` next to the existing
      `nodeSelector`, `tolerations` and `affinity`, on every Deployment and Job (yhub included).
      Done 2026-12-08 (`lsn-docs` commit `40b83112`).
- [ ] Test yhub with its own durable Valkey (`yhub.envVars.REDIS`, AOF, `noeviction`) and the
      backend and Celery on a second one, as the operator deploys them (lsn-operator ADR-0005).
- [ ] Add helm-unittest cases or `helm template` snapshots for both `openshift=true` and `openshift=false`. Check that kind still works (WP-0001).
- [ ] Split the work into upstream-sized PRs: media proxy, Routes, OIDC preset, ConfigMap name.

## Done criteria

- On SNO, under `restricted-v2`: log in, edit a document with two browsers, upload and download an attachment.
- On kind: same result with `openshift: false`.

## Upstream contribution

Target: suitenumerique/docs. Before any PR, a person opens an issue about the media proxy,
pointing out that ingress-nginx is retired. The decision is to be recorded here.

## Notes

Docs ships 2–3 releases a month: rebase often (`lsn-sync`).

## Overlay results (2026-12-08)

Test bed: namespace `lsn-docs-test` on the SNO (OpenShift 4.22.24), files in
[environments/openshift/docs-test/](../../environments/openshift/docs-test/README.md). Chart: `lsn-docs` `devel`
(`src/helm/impress`, 6.1.1), images `v6.1.1`, release `docs`. Infrastructure by hand: CNPG, two Valkey (one durable for yhub),
MinIO, Keycloak 26 in dev mode. No chart template changed.

**Proven (read on the cluster):**
- backend, Celery worker, frontend, y-provider and yhub all run under `restricted-v2` with the UID assigned by the SCC
  (`runAsUser: null` on yhub and on the jwt-keys job is enough, findings D1 and D2). The migrate and init-db jobs, and the jwt-keys job
  (Secret `docs-jwt-keys`, two keys), complete.
- The Ingress-to-Route controller produces 11 Routes, edge TLS with redirect, from the chart's Ingresses, **only if** `className: ""`,
  `tls.enabled: false` on every ingress (otherwise it reports `Invalid or missing TLS secret` and creates nothing) and the annotation
  `route.openshift.io/termination: edge` (D4). The WebSocket Route keeps `haproxy.router.openshift.io/timeout-tunnel` (D5).
- Through the Routes: `/` 200, `/api/v1.0/config/` 200, `/admin/login/` 200. The backend reaches the CNPG database, both Valkey and
  Keycloak in-cluster.

**Missing or not checked:**
- **Media (D3):** the `docs-media` Ingress is not converted (`No valid target port for backend service "docs-media"`, the ExternalName
  Service): `/media/` returns the router 404. An attachment cannot be downloaded until the in-chart media proxy exists (ADR-0013).
- Not checked yet, a browser is needed: OIDC login, collaborative editing with two sessions through the WebSocket Route, attachment upload.
- The nginx WebSocket annotations stay on the Route as dead metadata; the Route has no `ip_whitelist` (metrics Ingress not enabled).
- Two things the chart forces on a values-only install: `tls.enabled: false` on five ingresses and `backend.createsuperuser.enabled: false`
  (its default command needs variables nobody sets with OIDC only). Both are candidates for the `openshift` helper.

## Helper results (2026-12-08)

`openshift: auto|true|false` (default `auto`: `.Capabilities.APIVersions.Has "route.openshift.io/v1"`) and a `route.*` block
(`tls.termination`, `tls.insecureEdgeTerminationPolicy`, `annotations`, `timeout`, `timeoutTunnel` default `1d`, `metricsIpWhitelist`).
When on, the chart:
- renders **native Routes** (template `routes.yaml`, one per enabled ingress and path) and no Ingress, so there is no TLS Secret to
  name and no dependency on the ingress-to-route controller (`tls.enabled: false` is no longer needed). The WebSocket Route carries
  `timeout-tunnel`, the metrics Route `ip_whitelist`. Route paths are prefixes: the metrics paths are no longer `Exact`;
- drops `runAsUser`, `runAsGroup`, `fsGroup` and `supplementalGroups` from every pod and container security context (helper
  `impress.securityContext`, 15 call sites), the rest of the hardening is kept;
- does not render the redirects and PostHog Ingresses (D6, D8);
- renders the superuser job only when `DJANGO_SUPERUSER_EMAIL` and `DJANGO_SUPERUSER_PASSWORD` are in `backend.envVars`.

**Checks:**
- `tests/openshift.sh` (`helm template` only, no plugin): 16 checks, both modes and `auto` with and without the Route API.
- With `openshift: false`, and with `auto` where the cluster has no Route API, the render is **identical** to the chart before the
  change (`diff` empty, with default values and with the SNO overlay).
- On kind: `helm diff upgrade` of the live release `docs` (chart 6.1.1, kind values) against the local chart shows no difference.
- On the SNO: release `docs` uninstalled and installed again from the local chart with `openshift: true` and no UID or Ingress value:
  five pods Running under `restricted-v2` with an assigned UID, 11 Routes, `/` `/api/v1.0/config/` `/admin/login/` answer 200.

Not done: the media Route (next task), the `README.md` of the chart was edited by hand (the generator needs Docker and a clone
of `readme-generator-for-helm`): regenerate it before an upstream PR; `kubectl` image of the jwt-keys job unchanged (root image,
works once the UID is not forced).

## Media proxy results (2026-12-08)

`mediaProxy.*` values and templates `media_proxy.yaml` (ConfigMap, Deployment, Service) and `_media_proxy.tpl` (nginx.conf):
`nginxinc/nginx-unprivileged:1.29-alpine` on `:8080`, `auth_request` to the backend `media-auth` endpoint with `X-Original-URL`, then
the object storage with the `Authorization`, `X-Amz-Date` and `X-Amz-Content-SHA256` headers the backend returned; CSP
`default-src 'none'; sandbox` and `nosniff`. Placement keys are there (`nodeSelector`, `tolerations`, `affinity`,
`topologySpreadConstraints`, `priorityClassName`).
- `mediaProxy.enabled: null` follows `openshift` (on with OpenShift, off otherwise) and only applies when `ingressMedia.enabled`.
  This differs from ADR-0013 ("on every platform"): the default render of an existing install does not change, and kind keeps the
  annotation mode until someone turns it on. Decision to confirm with lsn-main.
- With the proxy on, the media Route (or Ingress, path `/media/`, `Prefix`) points to the proxy and the ExternalName Service is not
  rendered. With it off, the Ingress is the one upstream renders.
- `mediaProxy.s3.bucket` is required (path-style `/<bucket>/<key>`); `s3.host` is what the backend signs for, `s3.address` is what nginx
  connects to. **nginx ignores the DNS `search` domains**: an in-cluster Service must be given fully qualified in `s3.address`
  (found on the SNO: `minio could not be resolved`).

**Checks:** `tests/openshift.sh` now has 24 checks, all ok. `helm diff` of the live kind release against the local chart: no
difference. On the SNO (release `docs`, MinIO), with a throwaway user, document and file created in the backend pod and deleted
afterwards: through the proxy, **with a session 200** and the file content, `Content-Security-Policy` and `nosniff` present;
**without a session 403**; **unknown key 403**. The browser upload and download is still for the user.
Not done: S3 virtual-host addressing (only path-style), a real AWS S3 endpoint (`https`, region host) not tested, Drive reuse (WP-0005).

**On kind (same day):** `make up DOCS_CHART=<path>` (new, optional) installs the local chart with `mediaProxy.enabled: true`. Through
ingress-nginx, with the same throwaway user and file: **200 with a session** (content, CSP, `nosniff`), **403 without**, **403 for an
unknown key**. While doing it, the ingress-nginx controller became unready after the reload: `pthread_create() failed (11)`, the kind
node container had podman's default limit of 2048 pids. Lifted with `podman update --pids-limit -1` and now done by `cluster.sh`
(separate commit); the controller recovered on its own.

## Preset, theme and placement (2026-12-08)

**`oidc.preset`** (`lsn-docs` `7db3f3db`, `keycloak`, `proconnect`, `none` by default): derives `OIDC_OP_*_ENDPOINT`, scopes, user fields and,
for ProConnect, `acr_values` from `oidc.issuer` (the realm URL for Keycloak), with `oidc.internalIssuer` for the calls the backend
makes itself. It is aligned with the three identity modes of lsn-operator (managed Keycloak, external with admin, external
connection-only): the chart only takes an **issuer URL** and a **client Secret reference** (`oidc.existingSecret`, keys in
`oidc.secretKeys`, default `clientId` and `clientSecret`; or `oidc.clientId` as a value), and nothing assumes the realm was made by
the operator. The preset sits below `backend.envVars` (a variable set there wins) and reaches the backend, Celery and the jobs.
On the SNO the overlay no longer lists any `OIDC_*` variable: `/api/v1.0/authenticate/` redirects to the Keycloak auth endpoint
and Keycloak answers 200. The login itself is for the user's browser.

**Theme ConfigMap** (`a6a6d41b`): `<fullname>-theme-customization`. For a release called `docs` the name is unchanged and the render is
identical to the baseline.

**Placement** (`40b83112`): `topologySpreadConstraints` and `priorityClassName` on every Deployment and Job (backend, Celery,
frontend, y-provider, yhub, its worker and init-db job, docSpec, jwt-keys job, media proxy) and the whole placement on the backend
CronJobs, which had none. A test checks that every pod spec carries the priority class.

**Checks:** `tests/openshift.sh` has 38 checks, all ok. A last `helmfile diff` of the kind `docs` release against the final chart
showed one blank line in the env blocks (fixed by a later commit); it is now empty.
Still open in this WP: the Valkey test as the operator deploys them (the test bed has the two, with the operator's AOF and
`noeviction` settings, the check on a real login and a document is for the browser), and the upstream split.
