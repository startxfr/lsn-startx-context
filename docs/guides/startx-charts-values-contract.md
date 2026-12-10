# Values contract of the STARTX charts

The STARTX charts of Docs, Drive and Messages share one set of values, so that a person or lsn-operator
can install any of them the same way on OpenShift and on Kubernetes. The contract is decided in
[ADR-0012](../adr/ADR-0012-openshift-support-in-upstream-charts.md). This page says how each chart
implements it today, and where the charts differ.

The executable definition is each chart's `tests/openshift.sh`, which runs `helm template` only, with no
cluster. When this page and a test disagree, the test is right. This page was read on the `devel` branch
of the forks: `lsn-docs` `f5980b67` (chart `src/helm/impress`), `lsn-drive` `a0c2a2e0` (`src/helm/drive`)
and `lsn-messages` `f56c07e5` (`src/helm/messages`). The section on single sign-on and global logout was read
later, at `lsn-docs` `5b80d4067`, `lsn-drive` `6cf29b45` and `lsn-messages` `d91796e3`.

The page is for people who write values for these charts, for lsn-operator developers, and for anyone who
changes one of the charts.

## Summary

| Key | Docs | Drive | Messages |
|---|---|---|---|
| `openshift: auto\|true\|false` | yes | yes | yes |
| `route.*` next to `ingress.*` | yes, one Route per Ingress | yes, one Route per Ingress | yes, one Route to the frontend |
| `oidc.preset`, `issuer`, `internalIssuer`, `existingSecret` | yes | yes | yes, plus `oidc.createUser` |
| `oidc.silentLogin`, `oidc.sessionEngine`, `OIDC_OP_URL`, `backend.clearSessions.*` (single sign-on and global logout) | yes | yes, with the STARTX backend image | yes, with the STARTX backend image |
| `mediaProxy.*` | yes, `/media/` and an internal door to the backend | yes, `/media/` and `/media/preview/` | not needed |
| Placement keys on every pod spec | yes | yes | yes |
| `existingSecret` for connection details | OIDC; the rest through `envVars` `valueFrom` | OIDC; the rest through `envVars` `valueFrom` | every block: `secrets`, `database`, `redis`, `celery.broker`, `opensearch`, `s3`, `oidc`, `smtp`, `pymta.tls` |
| `extraVolumes` with any volume source | yes | yes | yes |
| Job pods with a component label of their own | yes | yes | yes |
| Where shared environment goes | `backend.envVars` | `backend.envVars` | top-level `envVars` |

## `openshift`

`openshift` takes `auto`, `true` or `false`. `auto` is on when the cluster serves `route.openshift.io/v1`.

**When it is on**, every chart:

- renders Routes in place of Ingresses;
- renders no `runAsUser`, `runAsGroup` or `fsGroup`, so the SCC assigns the IDs. A fixed UID given in a
  `securityContext` is dropped, and the other settings of that `securityContext` are kept;
- keeps or adds a restricted security context: non-root, no privilege escalation, every capability
  dropped, seccomp `RuntimeDefault`. Drive and Messages add it when none is given;
- renders no TLS Secret for the Routes, because edge termination needs none.

Each chart also has its own changes when `openshift` is on:

| Chart | Changes |
|---|---|
| Docs | No redirects or PostHog Ingress. The superuser Job is rendered only when its credentials are set. A tunnel timeout of one day on the WebSocket Route. The internal door to the backend is on, and so is the media proxy when `ingressMedia` is enabled. |
| Drive | No PostHog Ingress. The superuser Job is rendered only when its credentials are set. `HOME=/tmp` on the backend. The media proxy is on when `ingressMedia` is enabled. |
| Messages | `HOME=/tmp` on every pod of the backend image. Caddy trusts the private ranges (`frontend.trustedProxies` overrides this). |

**When it is off**, a chart renders what upstream renders. The Docs and Drive tests check that `auto` on
a cluster without the Route API renders exactly the same manifests as `false`.

## `route.*`

`route.*` sits next to `ingress.*`. A Route is rendered for each Ingress that is enabled, with its host, so
`ingress.enabled` and the host values still decide what is exposed.

| Key | Charts | Role |
|---|---|---|
| `route.tls.termination` | all | `edge` (default), `reencrypt` or `passthrough`. |
| `route.tls.insecureEdgeTerminationPolicy` | all | `Redirect` (default), `Allow` or `None`. |
| `route.timeout` | all | `haproxy.router.openshift.io/timeout` on every Route; empty keeps the router default. |
| `route.annotations` | all | Annotations added to every Route. |
| `route.timeoutTunnel` | Docs | Tunnel timeout of the WebSocket Route of the collaboration server (the router default is 1h). |
| `route.metricsIpWhitelist` | Docs, Drive | Source addresses allowed on the metrics Route. Scraping in the cluster with a ServiceMonitor is preferred. |

Messages renders one Route to the frontend. Caddy, in the frontend pod, forwards `/api` to the backend.

## `oidc.*`

| Key | Role |
|---|---|
| `oidc.preset` | `keycloak`, `proconnect` or `none` (default). A preset sets the OIDC endpoints, scopes and user fields of the backend. Any other value fails the render. |
| `oidc.issuer` | The realm URL (`keycloak`) or the provider URL (`proconnect`), as the browser reaches it. A preset without an issuer fails the render. |
| `oidc.internalIssuer` | The same URL as the pods reach it. The backend uses it for the token, userinfo and JWKS calls, while the browser still uses `oidc.issuer`. It defaults to `oidc.issuer`. |
| `oidc.existingSecret`, `oidc.secretKeys.clientId`, `oidc.secretKeys.clientSecret` | The client ID and secret, from a Secret (default keys `clientId` and `clientSecret`). `oidc.clientId` can give the ID as a value. |
| `oidc.createUser` | Messages only, `true` by default. The application default is `false`, which rejects a first login. |

What the tests guarantee:

- The preset values are defaults. A variable set in the backend environment wins over them.
- The client credentials reach the pods of the backend image, not only the backend: the Celery worker in
  Docs, the workers, beat, Jobs and CronJobs in Drive, and every pod of the backend image in Messages.
- `proconnect` asks for `acr_values=eidas1`.

## Single sign-on and global logout

[ADR-0022](../adr/ADR-0022-single-sign-on-and-global-logout.md) and [WP-0013](../wp/WP-0013-single-sign-on-and-global-logout.md):
inside one realm, a user signed in to one app gets into the others without a click, and signing out of one app
signs the user out of all of them. The three charts carry the same values for it. They apply **only with the
`keycloak` preset**, and a variable set in the backend environment (`envVars`) wins over them.

| Value | Default | What it sets |
|---|---|---|
| `oidc.silentLogin` | `true` | `FRONTEND_SILENT_LOGIN_ENABLED=True`: the frontend tries a `prompt=none` login, so a user already signed in to the realm gets in without a click. `false` leaves the backend default, which is off. |
| `oidc.sessionEngine` | `django.contrib.sessions.backends.cached_db` | `SESSION_ENGINE`. The sessions are kept in the database, which the OIDC back-channel logout needs to find and end a session. Use the engine of the application (`…backends.cache` in Docs and Messages, `core.authentication.sessions` in Drive) to go back to the Redis sessions: then there is no back-channel logout. Changing the engine signs the current users out once. |
| (derived from `oidc.issuer`) | | `OIDC_OP_URL`, the public URL of the realm without a trailing slash. django-lasuite compares it, as a string, with the `iss` of every back-channel logout token, so it is **never** `oidc.internalIssuer`. Without it the logout endpoint answers 400. |
| `backend.clearSessions.enabled`, `backend.clearSessions.schedule` | `true`, `17 3 * * *` | A `CronJob` that runs `python manage.py clearsessions` when `SESSION_ENGINE` is `db` or `cached_db`. Without it the session table only grows. It is not rendered with a cache engine. |

What the tests guarantee: the three values reach the backend pods with the `keycloak` preset, turning
`silentLogin` off removes the variable, an `envVars` entry wins, and the `CronJob` appears and disappears with
the engine.

**The backend image must read the engine.** Docs, Drive and Messages upstream hard-code `SESSION_ENGINE`, so
their images ignore the variable and the back-channel logout answers 400 ("requires database-backed sessions").
The charts need the STARTX backend images, which read it from the environment (WP-0013 C1 to C3):

| App | STARTX backend image that reads `SESSION_ENGINE` | Chart that sets the values |
|---|---|---|
| Docs | `docs-backend:6.1.1-startx.1` | the suite release `2027.1.0-alpha.4` pins it, with its chart |
| Drive | `drive-backend:1.2.0-startx.1` | `1.2.0-startx.5` |
| Messages | `messages-backend:0.10.0-startx.4` | `0.1.0-startx.10` |

Known limits, kept on purpose (details in ADR-0022):

- **`sid`.** django-lasuite stores the `sid` of the token endpoint response, which has none, so every session
  has `oidc_sid` empty and one back-channel logout ends **all** the sessions of the user in that app, not only
  the one that signed out (WP-0013 C5). The fix is ready in the fork of the library and is in no image.
- **`RefreshOIDCAccessToken` must stay off (WP-0013 C6).** After a refresh, that middleware of django-lasuite
  stores `id_token = None`, which erases the stored ID token and turns the next logout into a local-only
  one (WP-0013 C6): it ends the session of that app and does not go through the realm. The apps use it
  through a decorator on a few views (the search through Drive in Messages, the search through Find in Drive,
  and Docs only when `OIDC_STORE_REFRESH_TOKEN` is true). No STARTX chart sets `OIDC_STORE_REFRESH_TOKEN`, and its
  default is `false` in the three apps. Do not set it to `true`, and do not add the middleware to `MIDDLEWARE`,
  in a `Suite` that wants the global logout. This is read from the code, not tried on the lab.
- A logout started at ProConnect does not reach Keycloak ([WP-0007](../wp/WP-0007-identity-keycloak-realm.md),
  `v0.11`), and there is no single sign-on between two `Suite`s: one realm per `Suite`.

## `mediaProxy.*`

ADR-0013 replaces the ingress-nginx media annotations (auth-url, upstream-vhost, regex paths,
ExternalName) with a small nginx in the chart. The nginx asks the backend whether the user may read the
file, then reads the object from S3 with the signature the backend returns.

- `mediaProxy.enabled`: `null` (the default) follows `openshift`. It can be turned on without OpenShift, in
  which case the Ingresses use `Prefix` paths to the proxy and drop the nginx-only annotations.
- `mediaProxy.s3.*`: `scheme`, `host` (the host the backend signs for), `address` (where to connect, when it
  differs; a Service must be fully qualified, because nginx ignores the `search` domains), `port`, and
  `bucket`, which is required. Addressing is path-style only.
- Placement keys, `resources`, `securityContext` and `podAnnotations`, as on the other components.

| Chart | What the proxy serves |
|---|---|
| Docs | `/media/`, plus `mediaProxy.internal`: an internal door to the backend for yhub and y-provider. The door adds `X-Forwarded-Proto: https` and the public Host, as the router does. On by default when `openshift` is on. It is never exposed by a Route. |
| Drive | `/media/` and `/media/preview/`, with `Content-Disposition` relayed. |
| Messages | Nothing. The application serves nothing from S3: imports go from the browser to S3 with presigned URLs, and exports are presigned links. |

On both proxies, the storage's own `Content-Security-Policy` and `X-Content-Type-Options` headers are
hidden, and the chart sends its own once.

## Placement keys

Every component takes `nodeSelector`, `tolerations`, `affinity`, `topologySpreadConstraints` and
`priorityClassName`. lsn-operator uses these keys to place a dev and a prod environment on one cluster
(lsn-operator ADR-0010).

The tests check that these keys reach **every pod spec** of a chart, including Jobs and CronJobs, not only
the main Deployments:

- Docs checks `priorityClassName` on every pod spec, and `topologySpreadConstraints` on the backend pod
  specs.
- Drive also checks `serviceAccountName` and `envFrom` on every pod spec, and
  `topologySpreadConstraints` on every backend pod spec.
- Messages checks `priorityClassName` on its nine pod specs.

All three charts also take `serviceAccountName` and `podAnnotations` per component.

## Connection details and `existingSecret`

The connection details are keys the operator owns. The charts take them from plain values or from existing
Secrets, with no default that would conflict with what the operator sets. If a user's `spec.values` sets
one of these keys, the operator reports `Supported=False` with the reason `ValuesConflict`.

- **Docs and Drive** take OIDC from `oidc.existingSecret`. The database, Redis and S3 keep the upstream
  variable names, set through `backend.envVars` with `valueFrom.secretKeyRef`.
- **Messages** has a structured block with an `existingSecret` for each connection:
  - `secrets` holds `DJANGO_SECRET_KEY`, `MDA_API_SECRET` and `SALT_KEY`;
  - `database`, `redis`, `celery.broker`, `opensearch` (plus `caSecret`, of which only `ca.crt` is mounted),
    `s3`, `oidc`, `smtp.relay` and `pymta.tls`.

  No chart generates a secret. In Messages this matters most for `SALT_KEY`: a `helm upgrade` must never
  change it.

## `envVars` and where a value goes

A pod reads only its own environment. The charts differ on which list reaches which pod:

| Chart | List | Pods it reaches |
|---|---|---|
| Docs | `backend.envVars` | the backend, the Celery worker and the migrate Job |
| Drive | `backend.envVars` | the backend, the Celery beat and workers, and the migrate and WOPI Jobs |
| Messages | top-level `envVars` | the backend, the beat, every worker pool, and the migrate, search-index and superuser Jobs |
| Messages | `backend.envVars` | the backend Deployment **only** |

In every chart, the frontend and the other components (yhub, y-provider, pymta, rspamd) have their own
`envVars`. Layers apply in this order, and the last one wins: what the chart derives from the structured
values, then the shared list, then the component's own list.

> **The one known difference:** in Messages, a secret that the workers also need (the database password,
> `DJANGO_SECRET_KEY`, the S3 keys) goes in the **top-level `envVars`**. Put in `backend.envVars`, as in
> Docs and Drive, it never reaches the workers, and the failure only shows in their logs. Messages also has
> a broker setting of its own, `celery.broker`, for a durable Valkey that is separate from the cache.

## `extraVolumes` and `extraVolumeMounts`

Each component takes `extraVolumes`, with **any** Kubernetes volume source rendered as given, and
`extraVolumeMounts`. The volumes of the backend also go to the pods that run the backend image: workers,
Jobs and CronJobs.

The tests render a `secret` volume and check that it stays a `secret` in every pod spec. In Docs and
Drive, a `secret` source used to fall into a final `emptyDir: {}`, until fixes `f5980b67` and `a0c2a2e0`.
Messages checks four sources (`secret`, `configMap`, `emptyDir` and `persistentVolumeClaim`) on the
backend, frontend, pymta and rspamd pods.

## Job pods carry a component label of their own

A running Job pod is Ready. If its labels match a Service selector, it becomes an endpoint of that Service
and refuses its connections (finding D11 of [WP-0004](../wp/WP-0004-docs-chart-openshift.md)). In the three
charts, Job and CronJob pods carry a component label of their own, such as `backend-job-migrate` in
Messages.

The tests render every Service, PodDisruptionBudget, PodMonitor and ServiceMonitor, and check that no Job
or CronJob pod matches one of their selectors. Drive also checks that every Job pod has labels.

## Job ordering

The charts carry no ordering annotations of their own. lsn-operator orders the chart Jobs (`pre` or `post`
phase) from its suite release (lsn-operator ADR-0006). The Helm and Argo CD hooks that upstream ships are
kept as they are.

A Job's pod template cannot change, so a `helm upgrade` that changes a Job fails. Delete the previous Jobs
of the release first, or let the operator or Argo CD replace them.

## Check a chart against the contract

From the fork, with `helm` 3 and Python with PyYAML:

```bash
src/helm/impress/tests/openshift.sh     # lsn-docs
src/helm/drive/tests/openshift.sh       # lsn-drive
src/helm/messages/tests/openshift.sh    # lsn-messages
```

Each line prints `ok` or `FAIL`, and the script exits non-zero on any failure. A change to the contract
starts with a test in all three scripts, then this page and, if the decision changes, ADR-0012.

## References

- [ADR-0012](../adr/ADR-0012-openshift-support-in-upstream-charts.md): the contract.
- [ADR-0013](../adr/ADR-0013-media-auth-proxy.md): the media proxy.
- [WP-0004](../wp/WP-0004-docs-chart-openshift.md), [WP-0005](../wp/WP-0005-drive-chart-openshift.md),
  [WP-0006](../wp/WP-0006-messages-helm-chart.md): the work on each chart.
- The chart READMEs: `src/helm/impress/README.md` (lsn-docs), `src/helm/drive/README.md` (lsn-drive) and
  `src/helm/messages/README.md` (lsn-messages).
- [Install Messages on OpenShift](messages-on-openshift.md).
