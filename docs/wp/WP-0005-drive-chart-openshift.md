# WP-0005: Drive chart on OpenShift

- Status: done (2026-12-09; needed by `v0.6`, 2027-01-15, WP-0010). What is left is listed under "What is left" at the end; the upstream contribution is tracked in [WP-0011](WP-0011-upstream-contributions.md)
- Owner: Christophe Larue; work done by lsn-assist (Claude session, coordinated by lsn-main)
- Created: 2026-12-07 · Updated: 2026-12-09
- Related: [ADR-0012](../adr/ADR-0012-openshift-support-in-upstream-charts.md), [ADR-0013](../adr/ADR-0013-media-auth-proxy.md),
  [drive.md](../analysis/openshift-readiness/drive.md), [WP-0004](WP-0004-docs-chart-openshift.md), fork `lsn-drive`
- Lab naming: on 2026-12-09 the SNO lab moved to `lasuite-dev*` ([ADR-0021](../adr/ADR-0021-dev-environment-naming.md)). The `lsn-drive-test` test bed of the notes below is retired
  and kept as a record; Drive now runs in `lasuite-dev-allinone`, deployed by lsn-operator on the Secrets of its `Suite` ([lasuite-dev/allinone/](../../environments/openshift/lasuite-dev/allinone/README.md); the per-app `lasuite-dev-drive` was retired on 2026-12-10).

## Objective

The `drive` chart from `lsn-drive` `devel` installs Drive on OCP 4.22 under `restricted-v2`.
Upload, sharing, download and preview work. The same chart still installs on kind.

## Scope

- In: the `openshift` flag and Routes, the media proxy for `/media/` and `/media/preview/`,
  a restricted default securityContext, `serviceAccountName`, `envFrom`, the `oidc` preset,
  and the S3 browser access setup.
- Out: WOPI editors (wave 3), find, DeployCenter entitlements.

## Tasks

- [x] Reuse the Docs helper and the media proxy design from WP-0004, with Drive's extra headers
      (CSP, nosniff, `Content-Disposition`).
      Done 2026-12-09 (`lsn-drive` `6692baf8`, `db2b1f18`).
- [x] Route templates for main, admin and metrics.
      Done 2026-12-09 (`db2b1f18`, and the media Routes in `6692baf8`).
- [x] Add `serviceAccountName` and `envFrom` support, and a restricted default `securityContext`.
      Done 2026-12-09 (`6f3ba195`, `db2b1f18`).
- [x] Use the `Recreate` strategy for celery beat.
      Done 2026-12-09 (`5f6ea5e7`, by default: a bug fix).
- [x] Complete placement per component ([ADR-0012](../adr/ADR-0012-openshift-support-in-upstream-charts.md)):
      add `topologySpreadConstraints` and `priorityClassName` next to the existing
      `nodeSelector`, `tolerations` and `affinity`, on every Deployment and Job.
      Done 2026-12-09 (`6f3ba195`), CronJobs included.
- [x] `oidc.preset` with Drive's variable names (`OIDC_USER_INFO`, `OIDC_STORE_CLAIMS`).
      Done 2026-12-09 (`8ac03995`): the preset sets the `OIDC_USERINFO_*` names Drive reads; `OIDC_USER_INFO` and `OIDC_STORE_CLAIMS` stay in the values.
- [x] Document the S3 requirements: a public endpoint, `AWS_S3_DOMAIN_REPLACE`, CORS on the bucket.
      Done 2026-12-09, see [S3 on the real bucket](#s3-on-the-real-aws-bucket-2026-12-09).
- [x] Fix the environment variable names in the example values (`OIDC_USERINFO_*`).
      Done 2026-12-09 (`aa491ab1`, `e747a0c2`: three files used the wrong names).
- ~~Wire malware detection to file-scanner (django-lasuite backend).~~ Moved to [WP-0008](WP-0008-mvp-integration-openshift.md), after the upstream webhook is released
      (see the [assessment](#malware-scanning-through-file-scanner-assessment-2026-12-09)).

## Done criteria

- On SNO: a browser can upload a file, share it, download it and preview it. (The scan of the upload by file-scanner is checked in
  [WP-0008](WP-0008-mvp-integration-openshift.md), once the upstream webhook is released.)
- On kind: the same scenario works with `openshift: false`.

**Status (2026-12-09):** the user did the Drive tests on the SNO in a browser and reported that they work ("ça marche", 2026-12-09; the report does not detail which steps). Upload, download and preview are also proven on the SNO and on kind **through the API** with a throwaway user (see below). Kind: the user also tested Drive in a browser and reported that it works too ("ça marche dans kind aussi pour drive", 2026-12-09; steps not detailed).

## Upstream contribution

The decision and the work are in [WP-0011](WP-0011-upstream-contributions.md) (after `v1.0.0`). Candidates from this WP, to analyse there as was done for Docs: the `oidc.preset`, the theme ConfigMap name, the placement
(CronJobs included), `serviceAccountName` and `envFrom`, the Job and CronJob pod labels with the beat `Recreate` strategy (both genuine bug fixes, the best first PRs), the media proxy with Drive's two locations and
the relayed `Content-Disposition`, the `openshift` flag with the Routes, the `HOME` of gunicorn, and the wrong OIDC variable names in the example values, the guide and the dev values (a documentation fix).
Not for upstream: the STARTX workflow, the kind and OpenShift test beds.

## Audit against the Docs lessons (2026-12-08)

Read-only audit of `lsn-drive` `devel` (= `main`, no STARTX commit yet), chart `src/helm/drive` 1.2.0, against the findings of [WP-0004](WP-0004-docs-chart-openshift.md).
Drive is simpler than Docs (no collaboration server, no WebSocket) and weaker in a few places.

| Docs finding | Drive | What to do |
|---|---|---|
| **D1, D2** fixed UIDs | **None** in the chart: `backend.securityContext` and `frontend.securityContext` default to `null`, `restricted-v2` fills the user itself. No job image forces a user. | Nothing to strip. The restricted defaults of the WP (non-root, drop ALL, `allowPrivilegeEscalation: false`, seccomp `RuntimeDefault`, **no UID**) are a change of the default render: apply them when `securityContext` is null **and** `openshift` is on, so that `openshift: false` stays byte-identical (to confirm) |
| **D3** media annotations | Two Ingresses, `/media/(.*)` and `/media/preview/(.*)`, with `auth-url` to `/api/v1.0/items/media-auth/`, `auth-response-headers`, `upstream-vhost`, regex paths, an ExternalName Service and a `configuration-snippet` built by `drive.mediaSecurityHeadersSnippet`: CSP `default-src 'none'; sandbox`, `nosniff`, and **`Content-Disposition` relayed from the auth response** (the backend sets `attachment` for every download and for active content such as SVG). The backend reads the header `X-Original-URL` (`HTTP_X_ORIGINAL_URL`, hard-coded). Both paths map to the **same S3 key** (`item/<uuid>/…`); the pattern only differs by `preview/` | One `mediaProxy`, same design as Docs, with **both locations** (`/media/` and `/media/preview/`), the Content-Disposition relay (`auth_request_set` then `proxy_hide_header` and `add_header`), and the CSP and `nosniff` headers of the chart values (`securityHeaders`). `generate_s3_authorization_headers` signs the URL that `AWS_S3_ENDPOINT_URL` produces: **path-style or virtual-host style depends on the endpoint** (the Docs proxy only does path-style): to check on AWS in step 2, and add `mediaProxy.s3.addressing` if needed |
| **D4, D5, D7** Routes, timeouts, metrics | 7 Ingresses: main (`/`, `/api`, `/external_api`, `customBackends`), admin, media, media-preview, metrics, posthog, posthog-assets. **No WebSocket**: no `timeout-tunnel` | Routes for main, admin, media, media-preview and metrics (`ip_whitelist`); `route.*` as in Docs minus `timeoutTunnel` |
| **D6, D8** redirects, PostHog | No redirects Ingress. PostHog Ingresses with ExternalName Services, off by default | not rendered with `openshift` |
| **D9** `latest` tags | every default image tag is `latest`, `appVersion: latest` | pin in the test overlay |
| **D10** server calls through the public host | **Does not apply.** Drive has no yhub or y-provider. The backend reaches S3 through `AWS_S3_ENDPOINT_URL` (internal or AWS), the browser through the presigned policy (`AWS_S3_DOMAIN_REPLACE` only when the two differ), OIDC through the provider's own endpoints, plus the search indexer, DeployCenter, WOPI and file-scanner (all external or optional). No component calls the backend by its public URL | no internal door now. **Watch for wave 3**: Collabora calls Drive back on `WOPI_SRC_BASE_URL`, a hairpin through the router that may meet the same self-signed certificate |
| **D11** Job pods matching a Service selector | **Mostly fine already**: migrate, createsuperuser, configure-wopi, celery beat and workers each have their own component. **One case**: the generic Job (`backend_job.yml`, rendered when `backend.job.command` is set) uses the component `backend` of the backend Service. The CronJobs have **no pod labels at all** (Docs got `backend-cronjob` upstream in `43cc70b6`) | give the generic Job its own component (as Docs, `backend-job`) and label the CronJob pods (`backend-cronjob`); a test as in Docs |
| theme ConfigMap | name hard-coded `drive-theme-customization` | release-scoped name (`<fullname>-theme-customization`) |
| placement | `nodeSelector`, `tolerations`, `affinity` on 8 templates; **no** `topologySpreadConstraints` or `priorityClassName`; the **CronJobs have no placement at all** | as Docs, on every Deployment, Job and CronJob |
| createsuperuser | the Job is **always rendered** (no `enabled`), its command needs `$DJANGO_SUPERUSER_EMAIL` and `$DJANGO_SUPERUSER_PASSWORD`: it fails on every OIDC-only install | as Docs with `openshift`: only when both variables are in `backend.envVars` |
| celery beat | `replicas: 1` with the default `RollingUpdate`: two beats run during an upgrade; its probe is `celery inspect ping` (the workers, not beat) | `strategy: Recreate` |
| `serviceAccountName`, `envFrom` | absent everywhere (only `secretKeyRef` per variable) | add both, per component, empty by default |
| example values | `docs/examples/helm/drive.values.yaml` uses `OIDC_USER_FIELD_TO_SHORTNAME` and `OIDC_USER_FIELDS_TO_FULLNAME`, which no setting reads (the settings read `OIDC_USERINFO_*`) | fix the names |
| OIDC | `OIDC_USER_INFO` (essential claims), `OIDC_STORE_CLAIMS`, `OIDC_USERINFO_FULLNAME_FIELDS`, `OIDC_USERINFO_SHORTNAME_FIELD` | `oidc.preset` with these names |
| S3 | `AWS_S3_UPLOAD_ACL` defaults to `private`, signed into the upload policy: **an AWS bucket with ACLs disabled may refuse it**, the value `default` skips the ACL; `AWS_S3_DOMAIN_REPLACE` is only for an internal endpoint that differs from the browser's | step 2 on the real bucket answers both |
| not in the chart | no tests, no schema, no STARTX chart workflow, `src/helm/drive` has no `README` generator run recorded; the helmfile pins chart `0.25.0` while the chart is `1.2.0` | the workflow and tests are step 3 and 4 |

## Malware scanning through file-scanner: assessment (2026-12-09)

Assessment only, as asked; nothing was built or tested.

**What exists**
- **The backend**: `django-lasuite` 1.0.0 (the version Drive pins) has four malware detection backends: `dummy` (Drive's default), `filescanner`, `icap` and `jcop`. The
  `filescanner` one submits files to a [suitenumerique/file-scanner](https://github.com/suitenumerique/file-scanner) instance with Ed25519-signed JWTs (the scanner downloads the
  file **itself, from a storage URL**), and the verdict comes back on a **webhook** that the application mounts (`lasuite.malware_detection.urls`) and the scanner calls.
- **Drive's side**: `MALWARE_DETECTION_BACKEND` and `MALWARE_DETECTION_PARAMETERS` (a JSON dict) select and configure it; the callback `core.malware_detection.malware_detection_callback`
  marks the item. The chart already has the two reconciliation CronJobs (`check-pending-malware-analysis-tasks`, `reschedule-processing-malware-analysis`) and metrics of the queue.
- **The file-scanner chart** is published upstream as OCI (`oci://ghcr.io/suitenumerique/charts/file-scanner`, see the map); lsn-operator has a `FileScanner` kind in wave 1.

**What is missing**
- **The webhook route is not in Drive `devel`** (= upstream `main` today, `v1.2.0`): the commit `d2e18579` "add file-scanner malware webhook endpoint" (2026-09-03) is only on the upstream branch
  `feat/filescanner-webhook`, which also has a published image tag `feat-filescanner-webhook`. Until it is merged and released, only `icap`, `jcop` or `dummy` work with Drive.
- **Parameters the chart should carry**: the scanner URL, the private key (a Secret), the issuer and audience, the callback and `webhook_base_url`, which is the URL **the scanner uses to call Drive**.
- **The same server-to-server question as D10**: the scanner calls Drive back, so `webhook_base_url` is either the public host (a hairpin through the router, with the lab's self-signed certificate that
  the scanner would have to trust) or the backend Service (Django then answers `301` to HTTPS: no `X-Forwarded-Proto`, and `400` for an unknown Host). It needs the **internal door** of the Docs chart
  (`mediaProxy.internal`) or an equivalent. The scanner also must reach the object storage to download the file (egress to AWS S3 from the scanner pods, a presigned URL).

**Decision (lsn-main, 2026-12-09)**: out of this WP. The task and the done criterion moved to [WP-0008](WP-0008-mvp-integration-openshift.md), to do after the upstream release of the webhook, with the
file-scanner chart, the `FileScanner` resource of the operator and the internal door. The chart keeps `dummy` and all the other backends configurable through `backend.envVars`.

## Wave 3 warning: WOPI editors call Drive back

Collabora (and OnlyOffice) call Drive on `WOPI_SRC_BASE_URL`, a server-to-server call from the editor to Drive. Through the public host this is the hairpin of finding D10
(the router's certificate may be self-signed in a lab or private in a customer cluster, which the editor would refuse), through the Service it is the `301` and `400` of D10.
Plan for the internal door of the Docs chart (or an equivalent) in the WOPI work, before wave 3.

## S3 on the real AWS bucket (2026-12-09)

First end-to-end proof of the S3 baseline of [WP-0003](WP-0003-openshift-platform-baseline.md) with an application: namespace `lsn-drive-test`, the real bucket `<lab-dev-drive-bucket>`
(in the lab region, ACLs disabled, Block Public Access on, CORS PUT), credentials of the IAM user `<lab-app-iam-user>` in a Secret `lasuite-s3` that **the user created** from their local files
(I read only its key names). Run from the backend pod; every object created was deleted, the bucket is empty afterwards.

| Check | Result |
|---|---|
| How Drive addresses the bucket when it signs (`AWS_S3_ENDPOINT_URL=https://s3.eu-north-1.amazonaws.com`) | **path-style**: `s3.eu-north-1.amazonaws.com/<bucket>/<key>`. So `mediaProxy.s3.addressing: path` (the default) is right; `virtual` is only for a signer configured for virtual-host style |
| Presigned PUT with the default `AWS_S3_UPLOAD_ACL=private` (header `X-amz-acl: private`, as the browser sends) | **HTTP 200**. The bucket with ACLs disabled accepts `private` |
| Presigned PUT without ACL (`AWS_S3_UPLOAD_ACL=default`) | HTTP 200 |
| Read with the headers of `media-auth` on the signed URL, as the proxy does | HTTP 200, same bytes |
| Anonymous read of the same object | **403** (the bucket is private) |
| CORS preflight (`OPTIONS`, `Access-Control-Request-Method: PUT`, headers `x-amz-acl,content-type,content-length`) from `https://drive-test.apps.lsnsno.startx.fr` | 200, `Access-Control-Allow-Origin` = that origin, `Allow-Methods: PUT`, `Expose-Headers: ETag`. From `https://evil.example.com`: **403 AccessForbidden** |

**Answers.** `AWS_S3_UPLOAD_ACL=default` is **not needed** on this bucket (the earlier assumption of WP-0003 is withdrawn; the Drive default `private` works and stays the safer value). `AWS_S3_DOMAIN_REPLACE`
is **not needed** (the endpoint is public and the same for the backend and the browser). A real browser upload (the XHR with the CORS preflight) is the user's check.

**Whole flow through the API and the media proxy** (a throwaway user, `openshift: true`, chart from the local path, release revision 2): `POST /api/v1.0/items/` (with `size`), the presigned PUT to S3
(200), `upload-ended` (state `ready`, the mimetype detected), then through the proxy with the session cookie:

| File | `/media/` (download) | `/media/preview/` | Without a session |
|---|---|---|---|
| `hello world (1).png` (the key is sanitised by Drive to `hello_world_1.png`) | 200, same bytes, `Content-Disposition: attachment`, CSP `default-src 'none'; sandbox`, `nosniff` | 200, same bytes, **inline** (no Content-Disposition), same security headers | 403 |
| `note.txt` | 200, `attachment` | **403**: a text file is not previewable, the backend refuses | 403 |
| `vector.svg` (active content) | 200, `attachment` | 200, `attachment` (forced download of active content) | 403 |

So the proxy keeps exactly what the Ingress snippets did: the headers and the `Content-Disposition` of the backend. The pods run under `restricted-v2` with an assigned UID (`openshift: true` rendered the restricted
security context without UID), 7 Routes exist (five for the app, two for the media), `/` `/api/v1.0/config/` `/admin/login/` answer 200, and `/api/v1.0/authenticate/` redirects to the lab realm's
authorization endpoint (Keycloak answers 200). The `createsuperuser` Job is not rendered (no superuser credentials with `openshift`, here they were given and it ran), no Job pod is a Service endpoint.

**Findings.**
1. **gunicorn writes to `/.gunicorn` under an arbitrary UID** ("Control server error: Permission denied: '/.gunicorn'", `HOME` is `/` and not writable): a warning only, the server serves and the probes pass.
   **Fixed in the chart** (`lsn-drive`, "give gunicorn a writable HOME under OpenShift"): with `openshift` the backend gets `HOME=/tmp` unless `backend.envVars` sets `HOME`; checked on the SNO (new pod,
   `HOME=/tmp`, no more warning). The Celery workers and beat are not concerned. Open for the upstream image: a `HOME` that works for any UID (`/tmp` in the Dockerfile).
2. **The `drive-media-proxy` image is the one pinned for Docs** (`nginxinc/nginx-unprivileged:1.29.8-alpine@sha256:0c79d56a…`).
3. The first `helm upgrade` had waited 10 minutes for the Secret: the pods that read `lasuite-s3` through `secretKeyRef` stay in `CreateContainerConfigError` and recover by themselves once it exists.
Not done: the user's browser upload and download, kind, the first publication of the chart (waiting for the user's go).

## The published chart on the SNO (2026-12-09)

First publication of the STARTX Drive chart: `oci://quay.io/startx_lsn/charts/drive` `1.2.0-startx.1`, digest `sha256:03aa5f5dead3dbf01855ca45db9da673bf877f6c5add92e693cecf8debfaacd1`
(workflow run 48184488985, anonymous pull checked; the chart has the media proxy and the `HOME` fix, no `addressing` option). **The SNO test release no longer runs a local path**: `helm upgrade --install drive oci://…@sha256:03aa5f5d…`
(revision 4, `drive-1.2.0-startx.1`). The same checks as with the local chart, on the real bucket and with a throwaway user (deleted afterwards, bucket empty): path-style signing, presigned PUT 200 with
`private` and without ACL, read with the `media-auth` headers 200 and anonymous 403, and the whole flow through the media proxy: png download `attachment` and inline preview, text preview 403 (not previewable), svg
`attachment` for both, 403 without a session everywhere; `HOME=/tmp` and no `/.gunicorn` warning; `/`, `/api/v1.0/config/` and `/admin/login/` answer 200. The browser upload and download stay the user's check.

## Drive on kind (2026-12-09)

`make up` now installs Drive on the kind environment, from the published chart by digest (`environments/kind`, `drive.startx` in `versions.yaml`, release `drive` in the namespace `drive`):
- **Prerequisites by hook**: three Jobs ([drive-prereqs.yaml](../../environments/kind/manifests/drive-prereqs.yaml)) create the database `drive` in the dev-backend PostgreSQL, the bucket `drive-media-storage` in its MinIO and the client
  `drive` in the Keycloak realm `docs` (Keycloak 20, `kcadm`); dev credentials only. Redis database 3. The `certifi` ConfigMap (mkcert root CA) is now made for both namespaces and mounted at `/cert/cacert.pem`
  (`REQUESTS_CA_BUNDLE`), so the backend reaches the public Keycloak over HTTPS without turning verification off.
- **Kubernetes mode** (`openshift` not set): `mediaProxy.enabled: true` explicitly, the media Ingresses go to the proxy, the browser uploads to MinIO at `https://docs-minio.127.0.0.1.nip.io` (`AWS_S3_DOMAIN_REPLACE`).
- **Proof** (throwaway user, deleted afterwards, bucket empty): the same flow as on the SNO, through ingress-nginx and MinIO: png download `attachment` and inline preview, text preview 403, svg `attachment`
  both ways, 403 without a session; `/` and `/api/v1.0/config/` 200, the login redirect reaches the Keycloak page (200). **A finding**: MinIO sends its own `X-Content-Type-Options: nosniff` and the proxy sent a second
  one (`nosniff, nosniff`): fixed in the Docs and Drive charts (hide the storage's copy of the two headers the proxy sets), a republication is needed before kind picks it up. The user reported that the browser test on kind works (2026-12-09).

## What is left (2026-12-09)

The done criteria are met as follows: on the SNO the user did the browser tests and reported that they work (the steps were not detailed: sharing in particular is not checked by me), and the whole upload, download
and preview flow is proven through the API on the real bucket and with the published chart; on kind the same flow is proven through the API with the published chart (`openshift` not set), and the user reported that the browser test on kind works too (steps not detailed). Remaining, none blocking:
- **Publication of the `nosniff` fix (2026-12-09, after the user's push go):** Docs `6.1.1-startx.6` (`sha256:b9099fc9c99d5a503ebe2ab5b7f4a3887fb5f098a61cc869f19e67b422c277c1`) and Drive `1.2.0-startx.2`
  (`sha256:aea9232e8c1047d2c44ed311dc26e789a1145fc9fed774991b1156d7a4258596`). Both kind pins moved in one commit; `make up` pulled both by digest, all Deployments rolled out, Docs and Drive answer 200 on `/` and
  `/api/v1.0/config/`, and the Drive API flow on kind (create, S3 PUT, upload-ended, download and preview with a session 200, without 403) shows a single `X-Content-Type-Options: nosniff`.
  The SNO test releases moved to the same two charts by digest the same day (lsn-main's approval): Docs `lsn-docs-test` revision 11, Drive `lsn-drive-test` revision 5, all Deployments rolled out. Media checks on the SNO: Drive (real bucket, throwaway user, cleaned) download and preview 200 with a session, 403 without, one `nosniff`; Docs (attachment upload then `/media/<key>` through `docs-media-proxy`, throwaway user and document, removed) 200 with a session, 403 without, one `nosniff`. The upstream `Release Chart` workflow (chart-releaser, needs a `gh-pages` branch) fails on the fork: it is not ours and does not publish anything we use.
  **Next publication (2026-12-09, after the user's push of the secret extra volume fixes):** Docs `6.1.1-startx.7` (`sha256:aeb5941c…`) and Drive `1.2.0-startx.3` (`sha256:fdd9a7c7…`). The kind pins and the SNO test releases of both moved to them; media checks 200 with a session, 403 without, one `nosniff`, on the SNO (Docs and Drive) and on kind (Drive).
- **File-scanner** moved to [WP-0008](WP-0008-mvp-integration-openshift.md); the **wave 3 WOPI hairpin** is noted above and in the WP index.
- **A real WOPI editor, DeployCenter entitlements and Find** are out of scope of this WP.
