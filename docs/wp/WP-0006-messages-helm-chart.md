# WP-0006: Messages Helm chart

- Status: draft
- Owner: Christophe Larue
- Created: 2026-12-07 · Updated: 2026-12-07
- Related: [ADR-0012](../adr/ADR-0012-openshift-support-in-upstream-charts.md), [ADR-0014](../adr/ADR-0014-deployment-waves-and-mvp.md),
  [messages.md](../analysis/openshift-readiness/messages.md), fork `lsn-messages`, upstream issue
  [#630](https://github.com/suiteterritoriale/messages/issues/630)

## Objective

`lsn-messages` provides a `src/helm/messages` chart (MIT, La Suite conventions) that installs Messages on
OCP 4.22 SNO and on kind. Users can log in, receive mail on port 25 and send mail through a relay.

## Scope

- **In:**
  - Workloads: frontend, backend, a `worker-beat` (one replica) and the workers list.
  - Inbound mail: pymta with a LoadBalancer Service (port 25 → 2525) and a cert-manager certificate.
  - Bootstrap jobs (migrate, search index, buckets/CORS).
  - Exposure and platform objects: Route or Ingress, NetworkPolicies, ServiceMonitors.
  - Placement per component (`nodeSelector`, `tolerations`, `affinity`,
    `topologySpreadConstraints`, `priorityClassName`), as in the common values contract of
    [ADR-0012](../adr/ADR-0012-openshift-support-in-upstream-charts.md).
  - The OpenSearch index prefix from [WP-0009](WP-0009-messages-configurable-search-index.md), so
    that several tenants can share one OpenSearch cluster.
  - An optional `mpa` subchart: stock rspamd, Valkey and unbound, without antivirus.
  - Relay mode for outbound mail.
  - Settings for Keycloak `identity_sync`, using the standard RHBK image. `FEATURE_MAILDOMAIN_MANAGE_TOTP` stays off ([ADR-0011](../adr/ADR-0011-identity-federation-keycloak-broker.md)).
- **Out:**
  - Direct outbound delivery and the socks-proxy.
  - ClamAV/exav (wave 3).
  - Mobile push, imports beyond a smoke test.
  - DNS automation, which belongs to the operator.

## Tasks

- [ ] Use the `suiteterritoriale/ansible` `messages` role and `compose.yaml` as the functional specification. Study the MijnBureau design without copying it (EUPL).
- [ ] Write the core chart: frontend (Caddy XDG settings in `/tmp`), backend (HPA, probes), `worker-beat` with `Recreate`, and workers with `--disable-scheduler`.
- [ ] pymta:
  - LoadBalancer Service with `externalTrafficPolicy: Local` and the MetalLB pool annotation.
  - Metrics Service, kept off the LoadBalancer.
  - PDB and anti-affinity.
  - Certificate, plus a rollout when the certificate is renewed.
- [ ] Jobs: `migrate`, `search_index_create`, bucket and CORS creation, and an optional superuser.
- [ ] `mpa` subchart: rspamd, Valkey and unbound, wired through `SPAM_CONFIG`.
- [ ] Expose the OpenSearch index setting of [WP-0009](WP-0009-messages-configurable-search-index.md)
      as a value, defaulting to today's index name.
- [ ] `openshift` flag, Routes and `oidc.preset`, following the common contract.
- [ ] Workaround for the hard-coded `SECURE_SSL_REDIRECT`: in-cluster callers go through the frontend Service.
- [ ] CI: lint and template both profiles.
- [ ] End-to-end test on kind and on SNO.

## Done criteria

- On SNO, under `restricted-v2`:
  1. Log in through Keycloak.
  2. An external server delivers a mail through MetalLB on port 25, and it appears in the inbox.
  3. A reply leaves through the relay and is DKIM-signed.
  4. rspamd scores the inbound mail.

## Upstream contribution

- **Target:** `suiteterritoriale/messages`.
- **First step:** a person opens an issue offering the chart, citing the demand from MijnBureau and Wqrld. The decision is recorded here.
- **Small PRs:**
  - An SSL-redirect setting (#630).
  - An `MTA_OUT_EHLO_HOSTNAME` setting.
  - A non-root `USER` in the backend image.

## Notes

The effort is estimated at about 10–14 person-days for this scope.
