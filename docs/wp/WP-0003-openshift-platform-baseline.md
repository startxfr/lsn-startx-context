# WP-0003: OpenShift platform baseline (wave 0)

- Status: ready
- Owner: –
- Created: 2026-12-07 · Updated: 2026-12-07
- Related: [ADR-0009](../adr/ADR-0009-openshift-target-platforms.md), [ADR-0010](../adr/ADR-0010-infrastructure-providers.md),
  [platform building blocks](../analysis/openshift-readiness/platform-building-blocks.md)

## Objective

A documented, repeatable baseline of the infrastructure operators that the suite needs, installed and
tested on an OCP 4.22 SNO cluster and on a compact 3-node cluster, with the OKD differences noted.

## Scope

- **In:**
  - CloudNativePG, Valkey, the RHBK operator, S3 (an ODF OBC on the compact cluster, an external S3 on SNO),
    the OpenSearch operator, cert-manager, MetalLB L2 and user workload monitoring.
  - Node Tuning for `vm.max_map_count`.
  - Assets in `environments/openshift/` (same pattern as `environments/kind/`).
- **Out:** the apps (WP-0004 to WP-0008), production hardening (backups, HA sizing), GPU, OpenShift AI.

## Tasks

- [ ] Provision or obtain a SNO 4.22 lab and a compact 3-node 4.22 lab. Record their access in the team vault, not here.
- [ ] Install the operators from OperatorHub (Subscriptions as YAML) and pin their channels and versions.
- [ ] Find the S3 for SNO: a customer-like external S3 reachable from browsers, with its Route, TLS and CORS.
- [ ] Set up a MetalLB `IPAddressPool` and an `L2Advertisement`. Test a TCP LoadBalancer Service on port 25 with `externalTrafficPolicy: Local`.
- [ ] Run OpenSearch with `setVMMaxMapCount: false` plus a Tuned profile.
- [ ] Enable user workload monitoring and check that a ServiceMonitor is scraped.
- [ ] List the community equivalents on OKD 4.22 and test at least Keycloak and cert-manager there.
- [ ] Verify the open router points:
  - ExternalName backends;
  - Ingress-to-Route without a TLS secret;
  - `timeout-tunnel` on WebSockets.

## Done criteria

- One command (or a documented sequence) installs the baseline on an empty SNO and on a compact cluster.
- Each building block has a smoke test.

## Upstream contribution

None.

## Notes

ODF is not available on SNO; LVM Storage provides block volumes there.
