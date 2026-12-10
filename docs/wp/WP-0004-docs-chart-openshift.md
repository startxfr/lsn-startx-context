# WP-0004: Docs chart on OpenShift

- Status: done (2026-12-08; needed on SNO by `v0.5`, 2027-01-08, WP-0010). The upstream contributions are tracked in [WP-0011](WP-0011-upstream-contributions.md)
- Owner: Christophe Larue; work done by lsn-assist (Claude session, coordinated by lsn-main)
- Created: 2026-12-07 · Updated: 2026-12-09
- Related: [ADR-0012](../adr/ADR-0012-openshift-support-in-upstream-charts.md), [ADR-0013](../adr/ADR-0013-media-auth-proxy.md),
  [docs.md](../analysis/openshift-readiness/docs.md), fork `lsn-docs` (chart `src/helm/impress`)
- Lab naming: on 2026-12-09 the SNO lab moved to `lasuite-dev*` ([ADR-0021](../adr/ADR-0021-dev-environment-naming.md)). The `lsn-docs-test` test bed below is retired
  and kept as a record; Docs now runs in `lasuite-dev-allinone`, deployed by lsn-operator ([lasuite-dev/allinone/](../../environments/openshift/lasuite-dev/allinone/README.md); the per-app `lasuite-dev-docs` was retired on 2026-12-10).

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
- [x] Test yhub with its own durable Valkey (`yhub.envVars.REDIS`, AOF, `noeviction`) and the
      backend and Celery on a second one, as the operator deploys them (lsn-operator ADR-0005).
      Done 2026-12-08 on the SNO test bed, see [Browser check on the SNO](#browser-check-on-the-sno-2026-12-08).
- [x] Add helm-unittest cases or `helm template` snapshots for both `openshift=true` and `openshift=false`. Check that kind still works (WP-0001).
      Done 2026-12-08: `tests/openshift.sh` in the chart, 50 `helm template` assertions in both modes (a shell script, not snapshots nor
      `helm-unittest`: the format is an open point of the upstream split); kind checked with `helmfile diff` and `make up`.
- [x] Split the work into upstream-sized PRs: media proxy, Routes, OIDC preset, ConfigMap name.
      Analysis done 2026-12-08 ([below](#upstream-split-analysis-2026-12-08)); the decision and the PRs themselves are [WP-0011](WP-0011-upstream-contributions.md).

## Done criteria

- On SNO, under `restricted-v2`: log in, edit a document with two browsers, upload and download an attachment.
- On kind: same result with `openshift: false`.

**Status (2026-12-08):** SNO criterion checked in a browser by the user (see below). Kind: the user reported "ça marche sur kind" the same day, when
kind ran the STARTX chart `6.1.1-startx.3` with the media proxy: **login and editing checked by the user**; the attachment on kind was not
stated, and is covered by the media checks (200 with a session, 403 without, 403 unknown key) and the identical `openshift: false` render.

## Upstream contribution

The decision and the work are in [WP-0011](WP-0011-upstream-contributions.md) (after `v1.0.0`). The analysis of the six PRs, what stays
STARTX only and the upstream requirements are kept here, in [Upstream split analysis](#upstream-split-analysis-2026-12-08).

## Notes

Docs ships 2–3 releases a month: sync often (`lsn-sync` merges upstream into `main`, then `main` into `devel`; `devel` is never rebased).

## Overlay results (2026-12-08)

Test bed: namespace `lsn-docs-test` on the SNO (OpenShift 4.22.24), files in
[environments/openshift/lasuite-dev/retired-test-beds/docs-test/](../../environments/openshift/lasuite-dev/retired-test-beds/docs-test/README.md). Chart: `lsn-docs` `devel`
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

## Upstream split analysis (2026-12-08)

Analysis only. **No issue, PR or comment has been or will be opened from automation (rule R1)**; the team decision is recorded
below once taken. Base: `lsn-docs` `main` = `upstream/main` = `1503e53d` (2026-12-07), `devel` = `638e13ca`.

**What is upstream-sized and what is not.** Six commits of `devel` carry this WP's chart work (`e58a9f0f`, `bb36476c`, `7db3f3db`,
`a6a6d41b`, `40b83112`, `638e13ca`), and two more came later (`f1f6696a` the internal door, `017e84ba` the Job labels). They were written for STARTX review, not for upstream, and break two upstream rules
([CONTRIBUTING.md](https://github.com/suitenumerique/docs/blob/main/CONTRIBUTING.md)): *one commit = one concern* (`e58a9f0f` mixes
the UID helper, the Routes, the superuser guard and the redirects) and *tests and docs in the same commit as the change* (the
`tests/openshift.sh` and README rows grew across several commits, and `638e13ca` is a fix of `7db3f3db`). Changelog lines are 99 to
119 characters, the limit is 80. So the PRs are **re-authored from `upstream/main`**, not cherry-picked as they are.

**STARTX only, never proposed:** `dfdee570` and `e1948092` (workflow `startx-chart-oci.yml`, publication on `quay.io/startx_lsn`),
the kind environment (`DOCS_CHART`, `docs.chartSource`, the pids limit), the `environments/openshift/lasuite-dev/retired-test-beds/docs-test` test bed, and the
branch `devel` itself.

**PR candidates, in the proposed order** (each independent of the next ones; one commit each unless said otherwise; type `helm`, 74
upstream commits already use it):

| # | PR | From | Needs | Size | Risk upstream |
|---|---|---|---|---|---|
| 1 | Name the theme ConfigMap after the release | `a6a6d41b` | nothing | 3 templates, a helper | none: release `docs` renders the same |
| 2 | `topologySpreadConstraints` and `priorityClassName` on every workload, placement on the CronJobs | `40b83112` | nothing | 13 templates, 8 value blocks | none: defaults empty |
| 3 | `oidc.preset` (keycloak, proconnect) | `7db3f3db` + `638e13ca` squashed | nothing | helper, 6 call sites, 7 values | low: `none` by default; variable names are Docs ones (`OIDC_USERINFO_*`), each chart keeps its own preset |
| 4 | `mediaProxy`, default **off**, no OpenShift notion | `bb36476c` minus the `openshift` follow | the issue below | 3 new templates, `ingress_media` | medium: new component, to discuss; `mediaProxy.enabled` default `false` instead of `null` |
| 5 | `openshift` flag: the UID helper only (`impress.securityContext`), `auto` detection | part of `e58a9f0f` | 1 to 4 not required | 15 call sites | medium: touches every security context |
| 6 | Routes (`routes.yaml`), no Ingress when on, `route.*`, superuser guard, redirects and PostHog off; `mediaProxy.enabled: null` follows `openshift` | rest of `e58a9f0f` + the follow of `bb36476c` | 4 and 5 | one template, one helper | medium: a second exposure path to keep in sync with the Ingresses |

Two items came after the table: the Job label fix of D11 (`017e84ba`, independent of OpenShift, small, with a clear failure case: the best first PR) and
the internal door of D10 (`f1f6696a`, a second server block of the media proxy: it goes with PR 6, or on its own once PR 4 is in).

PRs 1 to 3 are the easy ones and show good faith; 4 is the argument (ingress-nginx is retired); 5 and 6 are the OpenShift support
itself and only make sense if upstream wants it, which the issue asks first. The tests (`tests/openshift.sh` today) split the same
way: each PR carries its own checks, in the same commit. Upstream has no chart test framework: ask which one they want
(`helm-unittest` is the usual one) before writing 20 more checks in a shell script.

**Issue to open first, by a person** (media proxy and OpenShift), as CONTRIBUTING.md asks for large features: one EPIC with the six
sub-issues above, written around ingress-nginx being retired since March 2026 (so the `auth-url`, `configuration-snippet` and regex
path annotations lose their only implementation), with the Compose nginx `auth_request` as precedent, and the ask: *do you want the
chart to carry a controller-independent media path and OpenShift support, and in which slicing?* No code before the answer. Contact
the product manager before a significant feature (PR template). Disclose the AI-assisted work in each PR (CONTRIBUTING.md,
"Human accountability"): the person who opens it must be able to explain every line.

**Upstream requirements per PR** (CONTRIBUTING.md, AGENTS.md, PR template): gitmoji commit `<gitmoji>(helm) lowercase title` under 80
characters with a mandatory body; `--signoff` and `-S`; one concern per commit with tests and docs inside it; `CHANGELOG.md` line under
`[Unreleased]` of at most 80 characters, with the PR number added once it exists; every value documented with `@param` and the chart
`README.md` regenerated with `generate-readme.sh` (Docker and a clone of `readme-generator-for-helm`: **not done yet**, the README was
edited by hand here); `make lint` and `make test` green; the `helmfile -e <env> lint` job (envs `dev` and `feature`, helmfile v0.171.0)
must still pass: **not run yet**, and the kind-side `helmfile diff` I ran is not that check. The maintainers bump `Chart.yaml` in their
release commits, so the PRs do not touch it. Docs ships two to three releases a month: create each PR branch from the current `upstream/main`.

**Open points** (branching, six PRs or only 1 to 4, who opens the issue, the test format): moved to [WP-0011](WP-0011-upstream-contributions.md), to
decide before the first upstream PR, after `v1.0.0`. The leading option for the branching is one topic branch per PR on the fork, created
from `upstream/main`, with `main` kept as a mirror of upstream.

## Finding D10: yhub cannot reach the backend through the router (2026-12-08, user's browser test on the SNO)

**Symptom.** Documents cannot be edited on the SNO (kind works). yhub answers every WebSocket upgrade, for example on
`/collaboration/ws/v1/docs/<id>`, with `503 Authentication backend is unavailable`. Reproduced in-cluster with a throwaway user and
document (session cookie from the backend pod, upgrade request sent to the yhub Service): 503.

**What `COLLABORATION_BACKEND_BASE_URL` is.** Read in the yhub and y-provider sources: it is only used server to server (the JWKS of the
backend, `users/me`, the document abilities and accesses with the browser's cookie forwarded, `content-updated`). Nothing browser-facing
uses it; the origins a browser may come from are `COLLABORATION_SERVER_ORIGIN`, which stays the public URL.

**Cause (lsn-main's diagnosis, confirmed).** The value is the public URL, so the call leaves the cluster and comes back through the router,
whose certificate on the lab is the self-signed default one: Node refuses it (`SELF_SIGNED_CERT_IN_CHAIN`). On kind the mkcert CA is
trusted, which is why kind works. On a cluster whose router has a certificate the pods trust, nothing breaks.

**Pointing it at the Service is not enough.** With `http://docs-backend`: Django answers `400 DisallowedHost` (add the Service name to
`DJANGO_ALLOWED_HOSTS`), and then **`301` to https** on every call, because `SECURE_SSL_REDIRECT = True` is hard-coded in the `Production`
configuration (`settings.py`) and the request carries no `X-Forwarded-Proto: https` (the setting `SECURE_PROXY_SSL_HEADER` only trusts that
header). Node then follows the redirect to https and fails the same way. There is no environment toggle for it, and the images are
upstream's: no chart value can switch it off.

**Fix in the test bed** (`50-backend-internal.yaml`): a small nginx, `docs-internal`, in front of the backend Service. It adds
`X-Forwarded-Proto: https` and sets `Host` to the public host, exactly what the router does, so neither `ALLOWED_HOSTS` nor the router
certificate matter. yhub and y-provider use `COLLABORATION_BACKEND_BASE_URL: http://docs-internal`. Proven: the WebSocket upgrade now
answers `101 Switching Protocols`, yhub's calls (`users/me`, abilities, accesses, JWKS) are `200` in the nginx log, and the media checks
on the SNO still give 200 with a session, 403 without, 403 for an unknown key. The browser editing check is the user's.

**Chart options** (not done, for the team; nothing is changed in `lsn-docs` for this finding yet):

| Option | Effect | Cost |
|---|---|---|
| 1. An in-chart internal gateway (recommended) | with `openshift` on (or a value), a tiny nginx Deployment and Service in front of the backend, the default of yhub and y-provider `COLLABORATION_BACKEND_BASE_URL`; the Host comes from `ingress.host` | one more small Deployment, like the media proxy (it could be the same nginx on a second port); no CA, no `ALLOWED_HOSTS`, no Django change; the operator sets nothing |
| 2. Trust the router CA in yhub and y-provider (`NODE_EXTRA_CA_CERTS`) | keeps the hairpin through the router | rejected as the default (lsn-main); a documented alternative for setups that keep the public URL; the operator must provide the CA |
| 3. Service URL + `DJANGO_ALLOWED_HOSTS` | does not work alone (301) | needs an upstream backend change (an environment switch for `SECURE_SSL_REDIRECT`, or an exemption for in-cluster calls) and our own image until it lands |
| 4. Do nothing | works on clusters whose router certificate the pods trust (public or corporate CA mounted) | lab and customers with a private CA break silently: the document opens and cannot be edited |

If option 1 is chosen it also belongs in the upstream split (PR 6, or its own PR): it is generic to any cluster where the public host is
not reachable or trusted from the pods.

### D10 resolved by option 1 (user decision 2026-12-08)

Built in `lsn-docs` (commit `f1f6696a`, local): the media proxy nginx gets a second server block and port, the **internal door** to the
backend. Final value names:

| Value | Default | Meaning |
|---|---|---|
| `mediaProxy.internal.enabled` | `null` | on when `true`, or when unset and `openshift` is on; off otherwise. Independent of `ingressMedia` and of `mediaProxy.enabled` |
| `mediaProxy.internal.port` | `8081` | port of the door, on the Service (port name `internal`) and the pod. The public part keeps port `8080`, named `http` |
| `mediaProxy.internal.host` | `""` | `Host` sent to the backend, the public host; defaults to `ingress.host` (else the first of `ingress.hosts`), and the render stops if none |

- **Gating.** The proxy Deployment, ConfigMap and Service are rendered when **/media/ goes through it** (`ingressMedia.enabled` and
  `mediaProxy.enabled` true or `null` with `openshift`) **or the door is on**. The nginx configuration is built from the two independent
  conditions: port 8080 always has the probe and has `/media/` only when media is on (so `mediaProxy.s3.bucket` is required only then); port
  8081 exists only when the door is on. The names `mediaProxy.*` are kept (no rename), so what is published in `6.1.1-startx.3` still means
  the same; only `mediaProxy.internal.*` is new.
- **What it does.** `proxy_pass` to the backend Service, `Host` = the public host, `X-Forwarded-Proto: https`, the original headers and cookies
  pass through. The door is on the Service only: no Route and no Ingress targets it (a test checks that the Routes only use the `http`
  port). **Anyone in the cluster who can reach the Service reaches the backend as if through the router**: the same exposure as the backend
  Service itself, there is no NetworkPolicy in the chart.
- **Defaults.** With the door on, `COLLABORATION_BACKEND_BASE_URL` of yhub (server and worker) and of y-provider is
  `http://<fullname>-media-proxy:<internal port>` (for release `docs`: `http://docs-media-proxy:8081`). An explicit value in that
  component's `envVars` wins. Nothing changes for the operator but this default: it should not set the variable itself.
- **Not touched:** the public URL stays in `COLLABORATION_SERVER_ORIGIN`; `ALLOWED_HOSTS` needs no change; no CA is trusted.

**Checks:** `tests/openshift.sh` has 50 checks, all ok (12 new: proxy without `ingressMedia`, the Service port, no `/media/` block when media is
off, the Host, the defaults and the explicit override, no Route to the door, opt-in with `openshift: false`, opt-out with `true`, both server
blocks together). `openshift: false` renders byte-identical to the baseline. On kind (`helmfile diff` of the `docs` release against the local
chart): only the `helm.sh/chart` label differs (`docs-6.1.1-startx.3` against `docs-6.1.1`), no other line. On the SNO: release upgraded
(revision 8), the test bed workaround `docs-internal` deleted and its file removed, yhub and y-provider now at
`http://docs-media-proxy:8081`: the WebSocket upgrade answers **101 Switching Protocols**, yhub's calls to the backend are 200 in the nginx log,
`/`, `/api/v1.0/config/`, `/admin/login/` answer 200, and the media checks still give 200 with a session, 403 without, 403 for an unknown key.
The browser editing check is the user's.

## Browser check on the SNO (2026-12-08)

**Done by the user on 2026-12-08**, on https://docs-test.apps.lsnsno.startx.fr with the chart `6.1.1-startx.3` plus the internal door
(`f1f6696a`), the pods under `restricted-v2`: **login (Keycloak), editing a document and media work**, as reported to lsn-main, who relayed
it. lsn-assist did not see the session. Whether two browsers were used at the same time and which attachment was uploaded is not stated:
the done criterion "two browsers" stays to confirm by the user if it matters (two sessions use the same WebSocket path, nothing
specific to the second one was tested here). The first attempt failed on the editing step (finding D10), fixed by the internal door.

**yhub and Valkey, what the session leaves behind** (read-only commands in the test namespace, after the user's session): `valkey-yhub`
has `appendonly yes`, `maxmemory-policy noeviction`, AOF enabled with a last write status `ok`, and holds the `yhub*` keys of the edited
documents (3 keys); `valkey-backend` holds the cache and Celery keys of the backend in database 1 (20 keys), and nothing in database 0.
So yhub works on its own durable instance and the backend and Celery on a second one, with the AOF and `noeviction` settings of
lsn-operator ADR-0005. **Limit:** these are hand-written test instances with those settings, not the ones lsn-operator deploys; the
operator's own deployment is tested with lsn-operator.

**Kind with `startx.4`** (digest `sha256:9a3f7ebe…`, published by the push of the door): `make up` from the existing cluster, `docs` at
revision 6 from `oci://quay.io/startx_lsn/charts/docs@sha256:9a3f7ebe…`, pods and ingress-nginx Ready. Media checks through ingress-nginx:
**200 with a session, 403 without, 403 for an unknown key** on the second run. The first run, started a few seconds after `make up` while
the migrate job was starting, gave 200 then **500 twice** (`connect() failed (111: Connection refused)` to the backend in the auth
subrequest); it did not come back. Probably the backend refusing for a moment during the rollout: unexplained, to watch.

## Finding D11: Job pods carry the Service selector (2026-12-08)

**Symptom.** The transient 500 of the kind media check right after `make up` (`connect() failed (111: Connection refused)` to the backend, see above).
Not an auth-subrequest retry problem and not a backend readiness probe problem.

**Cause.** The pod template of the migrate, createsuperuser and generic Jobs and of the yhub init-db Job uses
`impress.common.selectorLabels` with the component of the application (`backend`, `yhub`): the same labels as the Service selector. While such a Job
pod runs it is Ready (no probe), so it becomes an **endpoint of the Service**, and the connections sent to it are refused (nothing listens
on 8000). Measured on kind, polling the endpoints of `docs-backend` during a `helmfile sync` that re-ran the jobs: the endpoints
were the backend pod alone, then the backend pod plus `docs-backend-migrate-…` and `docs-backend-createsuperuser-…` (two thirds of the
connections lost) for as long as the jobs ran (15 of the 44 one-second samples listed the two job pods next to the backend pod, the 29 others the backend pod alone).
The same labels also made the pods count in the PodDisruptionBudgets and the PodMonitors (job pods scraped as targets). The same chart is
concerned upstream on every `helm upgrade`: visitors get 502 during the migration. The backend CronJobs are **not** concerned: upstream
already labels their pods `backend-cronjob` (`43cc70b6`, for the same reason), and the jwt-keys Job has its own component (`jwt-keys`).

### D11 resolved (2026-12-08, `lsn-docs` `017e84ba`, local)

The pod templates of the migrate, createsuperuser and generic Jobs now carry the component `backend-job`, and the init-db Job `yhub-init-db`,
in the spirit of `backend-cronjob`. The Job metadata labels and the Deployment selectors (immutable) are unchanged. This is **the one
change of the default render of this series** (three pod label values, no other line), the exception to the byte-identical rule: it fixes a
defect of the released chart, and the new component is what any selector or NetworkPolicy aimed at those pods needs.
- **Test:** `tests/openshift.sh` renders every Job, CronJob, Service, PodDisruptionBudget, PodMonitor and ServiceMonitor with the optional parts
  on, and checks that no Job or CronJob pod label set matches any of the 18 selectors; it fails on the previous templates (it reports the
  migrate Job matching the Service, the PodDisruptionBudget, the PodMonitor and the ServiceMonitor). 51 checks, all ok.
- **Kind:** the same endpoint poll, about one sample per second, from before a `helmfile sync` of the local chart to 40 seconds after the
  jobs ended (21:35:53 to 21:36:59, local time): the jobs ran from 21:35:56 to 21:36:16, and **none of the 60 samples** lists a job pod:
  the endpoints stay the backend pod alone. The job pods carry `app.kubernetes.io/component=backend-job`.
- The published chart `6.1.1-startx.4` does not have the fix yet: it is published with the next push of `lsn-docs` `devel`, and the kind pin is
  then moved again.
- It is an OpenShift-independent bug fix and the natural first upstream PR ([WP-0011](WP-0011-upstream-contributions.md)): small, with a clear
  failure case and its test.

## Both environments on the published chart (2026-12-08, `startx.5`)

Chart `oci://quay.io/startx_lsn/charts/docs` `6.1.1-startx.5`, digest `sha256:af39abd974ddf61b4492ad0a12c321f817a01c483dd15ae0a25c771a29bfa593`
(anonymous pull checked, `backend-job` in the migrate template), pushed with the fix of D11. **No environment runs a local chart path any more.**
- **Kind:** pin moved in `environments/kind/versions.yaml`; `make up` from the existing cluster, `docs` at revision 9 from the chart by digest, pods and
  ingress-nginx Ready. Endpoint poll of `docs-backend` around the `make up` (21:38:55 to 21:40:12, 69 samples, the jobs ran about 21:39:16 to 21:39:40):
  **none lists a job pod**. Media checks through ingress-nginx: 200 with a session, 403 without, 403 for an unknown key.
- **SNO test namespace:** `helm upgrade --install docs oci://…@sha256:af39abd9…` with the same overlay (revision 9): yhub and y-provider at
  `http://docs-media-proxy:8081`; the WebSocket upgrade answers **101**; `/`, `/api/v1.0/config/`, `/admin/login/` answer 200; media 200 with a session,
  403 without, 403 for an unknown key. The test bed README now installs the published chart.
