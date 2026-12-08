# ADR-0013: In-chart media auth proxy instead of ingress-nginx annotations

- Status: accepted
- Date: 2026-12-07
- Deciders: STARTX La Suite numérique team
- Related: [docs.md](../analysis/openshift-readiness/docs.md), [drive.md](../analysis/openshift-readiness/drive.md),
  [ADR-0012](ADR-0012-openshift-support-in-upstream-charts.md), [WP-0004](../wp/WP-0004-docs-chart-openshift.md),
  [WP-0005](../wp/WP-0005-drive-chart-openshift.md)

## Context and problem

Docs, Drive, Meet, Conversations and Dictaphone serve user files under `/media/` straight from S3.
An nginx sub-request checks access first: `auth-url` asks the backend's `media-auth` endpoint,
which returns the signed S3 headers.

In the charts, this check relies on ingress-nginx-only features: `auth-url`,
`auth-response-headers`, `upstream-vhost`, `configuration-snippet`, regex paths and
ExternalName backends. The OpenShift router ignores all of them, so media breaks or ends up
unprotected.

ingress-nginx itself was retired by the Kubernetes project in March 2026. The Compose files of
each product already contain the equivalent nginx `auth_request` configuration.

## Considered options

1. An in-chart `mediaProxy` component: nginx-unprivileged with `auth_request`, exposed by the
   chart's Route or Ingress.
2. Gateway API with external authorization (OpenShift Service Mesh 3).
3. Run ingress-nginx, or another nginx-based controller, next to the OpenShift router.

## Decision

Chosen option 1.

- **What it is:** a small Deployment and Service per chart, using `nginxinc/nginx-unprivileged`
  on `:8080`, with its configuration in a ConfigMap.
  1. It sends an `auth_request` to `<backend>/api/v1.0/<items|documents>/media-auth/`, passing
     `X-Original-URL`.
  2. It proxies to S3 using the returned `Authorization`, `X-Amz-Date` and
     `X-Amz-Content-SHA256` headers.
  3. It adds the security headers that the snippets add today: CSP `default-src 'none'; sandbox`,
     `nosniff`, and `Content-Disposition` relay.
- **Routing:** `/media/` (plus `/media/preview/` for Drive) goes to the proxy through a plain
  prefix path on any ingress or Route. No controller-specific annotation remains.
- **On every platform:** the proxy is enabled on Kubernetes too. The legacy annotation mode
  stays available (`mediaProxy.enabled: false`) for backward compatibility upstream.
  Clarified 2026-12-08: the chart default (`mediaProxy.enabled` unset) follows the `openshift` flag, so an
  existing upstream install renders unchanged; STARTX deployments (kind environment, lsn-operator) set
  `mediaProxy.enabled: true` on every platform.
- **Implementation:** done first in Docs, then reused in Drive, then in Meet and Conversations
  (wave 2 and wave 3).

## Consequences

- Good: works on OpenShift, kind and any ingress controller (Traefik, HAProxy, Gateway API).
  It is a strong upstream contribution candidate.
- Good: no service mesh and no extra controller to support.
- Bad: one extra hop and Deployment per product. The S3 endpoint must be reachable from the proxy.
- Follow-up: [WP-0004](../wp/WP-0004-docs-chart-openshift.md) (reference implementation) and
  [WP-0005](../wp/WP-0005-drive-chart-openshift.md).
