# WP-0012: OpenShift baseline on the compact cluster and OKD

- Status: draft (target `v0.12`, 2027-03-05; user decision of 2026-12-09, moved from `v0.9` by the replan of 2026-12-10)
- Owner: lsn-socle (Claude session); the work is tracked in lsn-socle [WP-0002](https://github.com/startxfr/lsn-socle/blob/main/docs/wp/WP-0002-okd-sno-and-compact-cluster.md) since 2026-12-10
- Created: 2026-12-09 · Updated: 2026-12-10
- Related: [WP-0003](WP-0003-openshift-platform-baseline.md) (the SNO baseline, from which this WP was split), [WP-0010](WP-0010-release-roadmap.md),
  [ADR-0009](../adr/ADR-0009-openshift-target-platforms.md), [ADR-0010](../adr/ADR-0010-infrastructure-providers.md)

## Objective

The infrastructure baseline of [WP-0003](WP-0003-openshift-platform-baseline.md) is installed and tested on a compact 3-node OCP 4.22 cluster (with MetalLB L2 and the inbound
port 25 test), and the OKD 4.22 equivalents are listed and tested, so that `v0.12` of [WP-0010](WP-0010-release-roadmap.md) (2027-03-05) and then the bench gate of `v1.0.0-rc.1` (compact and OKD) can pass. Decision of 2026-12-09: OKD is a single node on AWS, like the SNO; the compact 3-node cluster is set up in January 2027, without urgency.

## Scope

- **In:**
  - A compact 3-node 4.22 lab, and the baseline of WP-0003 on it: CloudNativePG, the RHBK operator, cert-manager, the OpenSearch operator, user workload monitoring,
    and S3 (an ODF OBC on the compact cluster, the external S3 as on the SNO if ODF is not there).
  - MetalLB L2 with an `IPAddressPool` and an `L2Advertisement`, and the port 25 test.
  - The OKD 4.22 community equivalents of the Red Hat building blocks.
  - The multi-environment cluster options (dev and prod on one cluster, on tainted pools, lsn-operator ADR-0010).
- **Out:** the apps (WP-0004 to WP-0008), production hardening (backups, HA sizing), GPU, OpenShift AI. What the SNO already proved (WP-0003 install log) is not redone unless the
  compact cluster differs.

## Tasks

- [ ] Provision or obtain a compact 3-node 4.22 lab (location undecided, see the open question below; set up in January 2027, ready for `v0.12` in [WP-0010](WP-0010-release-roadmap.md)).
- [ ] Provision OKD 4.22 as a single node on AWS, like the SNO, and run the OKD checks of the last task on it.
- [ ] Install the baseline on it (operators from OperatorHub with the same pinned Subscriptions, OpenSearch with Helm and its SCC and Tuned profile, user workload monitoring) and note
      what differs from the SNO.
- [ ] Set up a MetalLB `IPAddressPool` and an `L2Advertisement` **on the compact cluster**. Test a TCP LoadBalancer Service on port 25 with `externalTrafficPolicy: Local`.
      MetalLB L2 cannot work on AWS, so its test needs the 3-node cluster or another network (a bare-metal or vSphere lab), not the single-node OKD on AWS, as [WP-0010](WP-0010-release-roadmap.md) says.
      On the SNO the AWS NLB replaced it: inbound TCP proven on port 8025, port 25 itself not proven from this workstation (outbound 25 is blocked);
      proposal and decision in [environments/openshift/README.md](../../environments/openshift/README.md#3-decisions-of-2026-12-08-lsn-main-and-open-points).
      Result of the SNO test: [WP-0003 install log](WP-0003-openshift-platform-baseline.md#nlb-test-for-inbound-port-25-instead-of-metallb-l2-1255-to-1300-utc).
- [ ] List the community equivalents on OKD 4.22 and test at least Keycloak and cert-manager there.
- [ ] Managed S3 through an ODF `ObjectBucketClaim` (lsn-operator ADR-0010 and ADR-0015) follows the compact cluster, once it runs ODF, and lands before `v1.0` (WP-0010 places it in `v0.12`; the operator side is lsn-operator [WP-0009](https://github.com/startxfr/lsn-operator/blob/main/docs/wp/WP-0009-managed-object-storage.md)).

### Optional: multi-environment cluster

lsn-operator ADR-0010 runs dev and prod on one cluster, on tainted node pools. This only
applies to multi-node clusters (compact or production), not to SNO, and is not a done
criterion of this WP.

- [ ] OLM Subscriptions: set `spec.config` (`nodeSelector`, `tolerations`) so the operators
      run on the intended pool.
- [ ] MetalLB: add speaker tolerations for the tainted pools.
- [ ] Node Tuning: apply the `vm.max_map_count` Tuned profile to the tainted pools too, if
      OpenSearch runs there.

## Done criteria

- The baseline installs on a compact cluster with a documented sequence, and each building block has a smoke test there.
- MetalLB L2 serves a TCP Service on port 25 with the client address preserved (`externalTrafficPolicy: Local`), or the reason it cannot be shown is recorded.
- The list of OKD equivalents exists, with Keycloak and cert-manager tested.

## Upstream contribution

None.

## Open question: where does the compact lab run?

Answered in part by the user on 2026-12-09: **OKD is a single node on AWS, like the SNO.** The **compact 3-node
cluster comes in January 2027, with its location still to be decided**, before `v0.12` ([WP-0010](WP-0010-release-roadmap.md),
2027-03-05). MetalLB L2 needs a bare-metal or vSphere lab: a public cloud, AWS included, cannot provide one (no ARP,
no spare IPs in the node subnet), so its test needs the 3-node cluster or another network. If the compact lab runs on AWS,
MetalLB is not tested on any current lab and the cloud load balancer (AWS NLB) is tested instead.

## Notes

- Taken over by lsn-socle on 2026-12-10 (lsn-socle [ADR-0005](https://github.com/startxfr/lsn-socle/blob/main/docs/adr/ADR-0005-openshift-baseline-from-lsn-startx-context.md), [ADR-0024](../adr/ADR-0024-lsn-socle.md)). This WP stays as the pointer of the WP-0010 rows `v0.12` and `v1.0.0-rc.1`; the tasks are done in lsn-socle WP-0002.
- Moved here from WP-0003 on 2026-12-09 (user decision), so that WP-0003 can be closed on the SNO baseline that was proven. The `v0.12` and `v1.0.0-rc.1` rows of WP-0010 link this WP (`v0.9` until the replan of 2026-12-10) (the `v0.8` row did until 2026-12-09, when the user created `v0.9` for it).
- ODF is not available on SNO (LVM Storage provides block volumes there); a compact cluster can run ODF, which is where the OBC option of ADR-0010 is tested.
