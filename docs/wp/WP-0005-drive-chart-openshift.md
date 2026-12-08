# WP-0005: Drive chart on OpenShift

- Status: in progress (started 2026-12-08, needed by `v0.6`, 2027-01-15, WP-0010)
- Owner: Christophe Larue; work done by lsn-assist (Claude session, coordinated by lsn-main)
- Created: 2026-12-07 · Updated: 2026-12-08
- Related: [ADR-0012](../adr/ADR-0012-openshift-support-in-upstream-charts.md), [ADR-0013](../adr/ADR-0013-media-auth-proxy.md),
  [drive.md](../analysis/openshift-readiness/drive.md), [WP-0004](WP-0004-docs-chart-openshift.md), fork `lsn-drive`

## Objective

The `drive` chart from `lsn-drive` `devel` installs Drive on OCP 4.22 under `restricted-v2`.
Upload, sharing, download and preview work. The same chart still installs on kind.

## Scope

- In: the `openshift` flag and Routes, the media proxy for `/media/` and `/media/preview/`,
  a restricted default securityContext, `serviceAccountName`, `envFrom`, the `oidc` preset,
  and the S3 browser access setup.
- Out: WOPI editors (wave 3), find, DeployCenter entitlements.

## Tasks

- [ ] Reuse the Docs helper and the media proxy design from WP-0004, with Drive's extra headers
      (CSP, nosniff, `Content-Disposition`).
- [ ] Route templates for main, admin and metrics.
- [ ] Add `serviceAccountName` and `envFrom` support, and a restricted default `securityContext`.
- [ ] Use the `Recreate` strategy for celery beat.
- [ ] Complete placement per component ([ADR-0012](../adr/ADR-0012-openshift-support-in-upstream-charts.md)):
      add `topologySpreadConstraints` and `priorityClassName` next to the existing
      `nodeSelector`, `tolerations` and `affinity`, on every Deployment and Job.
- [ ] `oidc.preset` with Drive's variable names (`OIDC_USER_INFO`, `OIDC_STORE_CLAIMS`).
- [ ] Document the S3 requirements: a public endpoint, `AWS_S3_DOMAIN_REPLACE`, CORS on the bucket.
- [ ] Fix the environment variable names in the example values (`OIDC_USERINFO_*`).
- [ ] Wire malware detection to file-scanner (django-lasuite backend).

## Done criteria

- On SNO: a browser can upload a file, share it, download it and preview it. The upload is scanned
  by file-scanner.
- On kind: the same scenario works with `openshift: false`.

## Upstream contribution

Target: suitenumerique/drive. Proposed after the Docs media-proxy PR, so that the two charts
share one design. Decision to be recorded here.
