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
- [ ] `mediaProxy` component ([ADR-0013](../adr/ADR-0013-media-auth-proxy.md)), based on `docker/files/etc/nginx/conf.d/default.conf`.
- [ ] `oidc.preset: keycloak|proconnect|none`, merged under `backend.envVars`.
- [ ] Make the theme ConfigMap name release-scoped.
- [ ] Complete placement per component ([ADR-0012](../adr/ADR-0012-openshift-support-in-upstream-charts.md)):
      add `topologySpreadConstraints` and `priorityClassName` next to the existing
      `nodeSelector`, `tolerations` and `affinity`, on every Deployment and Job (yhub included).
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
