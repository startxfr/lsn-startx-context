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

- [ ] Write a values-only overlay that works today: set the yhub and jwt-keys UIDs to `null`, use `className: ""` with the edge annotation, and set `timeout-tunnel`. Test it on SNO.
- [ ] `openshift: auto|true|false` helper that strips the UIDs and renders a Route per enabled ingress, with timeouts and the metrics `ip_whitelist`.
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
