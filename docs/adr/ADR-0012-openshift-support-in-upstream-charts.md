# ADR-0012: OpenShift support lives in the upstream charts, through the forks

- Status: accepted
- Date: 2026-12-07
- Deciders: STARTX La Suite numérique team
- Related: [OpenShift readiness analysis](../analysis/openshift-readiness/README.md),
  [ADR-0008](ADR-0008-devel-integration-branch.md), [ADR-0013](ADR-0013-media-auth-proxy.md),
  [WP-0004](../wp/WP-0004-docs-chart-openshift.md), [WP-0005](../wp/WP-0005-drive-chart-openshift.md),
  [WP-0006](../wp/WP-0006-messages-helm-chart.md)

## Context and problem

The upstream charts nearly run on OpenShift. They need:

- pinned UIDs removed;
- Routes and router timeouts;
- a replacement for the ingress-nginx media annotations.

Messages has no chart at all. These changes have to live somewhere: in the upstream charts,
in a STARTX overlay repository, or inside the operator.

## Considered options

1. Patch `src/helm/*` in the `lsn-*` forks behind a flag that is neutral for Kubernetes, and
   propose the changes upstream.
2. A STARTX charts repository that wraps or overlays the upstream charts.
3. The operator renders its own manifests and does not use the charts.

## Decision

Chosen option 1.

- **Where the work happens**: chart changes are made on `devel` of the `lsn-*` forks
  ([ADR-0008](ADR-0008-devel-integration-branch.md), [ADR-0019](ADR-0019-devel-single-working-branch.md)).
  - Missing charts are written in the fork too, at the usual path. Messages goes in
    `src/helm/messages`, under the MIT licence.
- **Common values contract** across the charts:
  - `openshift: auto|true|false`. `auto` means `.Capabilities.APIVersions.Has "route.openshift.io/v1"`.
    When on, the chart strips `runAsUser`, `runAsGroup` and `fsGroup`, renders Routes (edge TLS,
    timeouts) instead of Ingresses, and disables features that have no router equivalent.
  - `route.*` next to `ingress.*`.
  - `oidc.preset: keycloak|proconnect|none`, plus `oidc.issuer` and `oidc.existingSecret`.
    It sets defaults below the user's `envVars`.
  - `mediaProxy.*` ([ADR-0013](ADR-0013-media-auth-proxy.md)).
  - **Placement per component**: `nodeSelector`, `tolerations`, `affinity`,
    `topologySpreadConstraints` and `priorityClassName`. The operator places dev and prod
    environments on one cluster this way (lsn-operator ADR-0010). Docs and Drive already
    expose most of these; the other charts must add the missing ones.
  - **Keys the operator owns**: connection Secrets, hostnames, `openshift` and placement.
    Charts take connection details from plain values or existing Secrets
    (`existingSecret`-style keys), with no hard-coded default that would conflict with what
    the operator sets. If a user's `spec.values` sets one of these keys, the operator reports
    `Supported=False` with reason `ValuesConflict` (lsn-operator ADR-0006).
  - **Job ordering**: the operator orders chart Jobs (`pre` or `post` phase) from its suite
    release (lsn-operator ADR-0006). Charts need no ordering annotations; existing Helm hooks
    and Argo CD hooks or sync-waves are kept as upstream ships them.
- **Defaults**: with `openshift: false`, a chart renders exactly what upstream renders today,
  except for the media proxy.
- **Upstream**: each change becomes an upstream PR once its WP records the decision (rule R6).
  A person first opens an issue upstream to check interest. For Messages, the issue comes before
  the chart PR.
- **Publication of fork charts**: as OCI artifacts at `oci://quay.io/startx_lsn/charts/<name>`
  ([ADR-0015](ADR-0015-startx-artifact-registry.md)), built from the fork's `devel` branch.
  The operator's suite release artifacts reference them by digest.
- **If upstream refuses**, the chart stays published from our fork, and the operator consumes it
  unchanged.
- **The operator consumes these charts.** How it does so (Helm SDK, rendering, or its own
  reconcilers) is decided in `lsn-operator`.

## Consequences

- Good: no long-lived STARTX delta if upstream accepts. Kubernetes users benefit too, since
  ingress-nginx is retired.
- Good: one values contract across products, which makes the operator simpler.
- Bad: we have to rebase on fast-moving upstream charts. Docs ships 2–3 releases a month.
- Bad: until merged upstream, the charts are published from our forks, which means a chart
  release pipeline on startxfr.
- Follow-up: WP-0004 (Docs), WP-0005 (Drive), WP-0006 (Messages). Waves 2 and 3 add one WP per chart.
