# WP-0012: OpenShift baseline on the compact cluster and OKD

- Status: in progress (target `v0.12`, 2027-03-05; user decision of 2026-12-09, moved from `v0.9` by the replan of 2026-12-10)
- Owner: lsn-socle (Claude session); the work is tracked in lsn-socle [WP-0002](https://github.com/startxfr/lsn-socle/blob/main/docs/wp/WP-0002-okd-sno-and-compact-cluster.md) since 2026-12-10
- Created: 2026-12-09 · Updated: 2026-12-17
- Related: [WP-0003](WP-0003-openshift-platform-baseline.md) (the SNO baseline, from which this WP was split), [WP-0010](WP-0010-release-roadmap.md),
  [ADR-0009](../adr/ADR-0009-openshift-target-platforms.md), [ADR-0010](../adr/ADR-0010-infrastructure-providers.md),
  lsn-socle [WP-0002](https://github.com/startxfr/lsn-socle/blob/main/docs/wp/WP-0002-okd-sno-and-compact-cluster.md),
  lsn-socle [ADR-0010](https://github.com/startxfr/lsn-socle/blob/main/docs/adr/ADR-0010-compact-cluster-and-okd-on-aws.md) (the design of the compact cluster and OKD on AWS)

## Objective

The infrastructure baseline of [WP-0003](WP-0003-openshift-platform-baseline.md) is installed and tested on a compact 3-node OCP 4.22 cluster on AWS (with the AWS NLB and the inbound
port 25 test), and the OKD 4.22 equivalents are listed and tested, so that `v0.12` of [WP-0010](WP-0010-release-roadmap.md) (2027-03-05) and then the bench gate of `v1.0.0-rc.1` (compact and OKD) can pass. Decisions of 2026-12-09 and 2026-12-10: OKD is a single node on AWS; the compact 3-node cluster is AWS IPI too (3 schedulable control plane nodes), the AWS NLB replaces MetalLB L2 for the inbound port 25 test, and there is no ODF for `v0.12`. MetalLB L2 stays out of this WP: it needs a bare-metal or vSphere network, a separate target if the user wants it.

## Scope

- **In:**
  - A compact 3-node OpenShift 4.22 cluster on AWS IPI, and the baseline of WP-0003 on it: CloudNativePG, the RHBK operator, cert-manager, the OpenSearch operator, user workload monitoring, and S3 (the external one, as on the SNO; no ODF for `v0.12`).
  - The inbound TCP test on port 25 through an AWS NLB with `externalTrafficPolicy: Local` (MetalLB L2 cannot work in a VPC).
  - The OKD 4.22 community equivalents of the Red Hat building blocks; day 2 on OKD waits for the catalog listing of the first OKD run and the OKD variants of the helm-repository charts (lsn-socle ADR-0010).
  - The multi-environment cluster options (dev and prod on one cluster, on tainted pools, lsn-operator ADR-0010).
- **Out:** the apps (WP-0004 to WP-0008), production hardening (backups, HA sizing), GPU, OpenShift AI. What the SNO already proved (WP-0003 install log) is not redone unless the
  compact cluster differs.

## Tasks

- [ ] Compact 3-node OpenShift 4.22 on AWS IPI: the sizing is `3 x m6i.2xlarge`, 150 GiB gp3, an estimate until the first run (lsn-socle ADR-0010: measure the allocated requests, fall back to `m6i.4xlarge` if CPU requests pass 85%). Run by the user from lsn-socle `aws_ipi.yml`, `check`, teardown. Needs the user's checks of the vCPU quota (32 vCPU at the peak, estimate) and of the instance offer per zone. Measured 2026-12-13 ([lsn-socle report](https://github.com/startxfr/lsn-socle/blob/main/docs/reports/2026-12-13-compact-run-c3.md)): `m6i.2xlarge` is confirmed, with the GitOps Suite requesting 47.3% of the CPU (the rule is 85%) and 40.4% of the memory. The full lab measure with the `allinone` Suite is still to do, so the box stays open. The second run verifies on a real cluster what the lsn-socle review rounds 6 and 7 changed (run path through a checked JSON file, guard, frozen values, Argo CD chart 21.3.477); it starts only after the lsn-security OK and the push of lsn-socle `devel`. An AWS quota increase is pending.
- [x] OKD 4.22 (`4.22.0-okd-scos.9`) single node on AWS, from lsn-socle: install, `check-cluster`, then the read-only listing `oc get packagemanifest -n openshift-marketplace`, recorded in lsn-socle ADR-0010. No day 2 in this run. Done 2026-12-12 (lsn-socle WP-0002, T4): install and `check-cluster` passed; the listing was read on that run (T3); its own box, T3b, is still open in lsn-socle. Teardown proof closed 2026-12-13: the Route 53 and IAM reads for that cluster are empty.
- [ ] OKD day 2: the community equivalents (GitOps, cert-manager, CloudNativePG, Keycloak), once the listing says which packages exist; the helm-repository variants by helm-hachley; then a distribution-aware pass 1 in lsn-socle `gitops` (it refuses `apply` on OKD until then). Test at least Keycloak and cert-manager. Partly done 2026-12-12 by hand (lsn-socle WP-0002, T4): CloudNativePG, Keycloak and the Argo CD operator were trialled; cert-manager was refused by the supported path (community 1.16.5). Open, and blocked on the OKD variants of the charts (T3, helm-hachley) and on a distribution-aware pass 1 in `gitops`.
- [ ] Inbound port 25 through the NLB on the compact cluster (lsn-socle `lb_test`, steps `port25-*`; the client network is given on the command line, a /24 to /32 only). Not run on 2026-12-13: the client address was not supplied in time; open for the second compact run.
- [ ] Baseline on the compact cluster: the operators come through Argo CD (lsn-socle ADR-0007), not by hand; user workload monitoring and the OpenSearch SCC and Tuned profile come with the charts; note what differs from the SNO. Partly done 2026-12-13: 16 Argo CD Applications Healthy and Synced with default-rights Argo CD, and the SCC `lsn-opensearch` is present; `check` had one WARN, user workload monitoring is not enabled. Open: that monitoring, the Tuned profile, the note of differences from the SNO, and the full lab measure with the `allinone` Suite (the 47.3% figure does not include it).
- [ ] After `v1.0`, with lsn-operator [WP-0009](https://github.com/startxfr/lsn-operator/blob/main/docs/wp/WP-0009-managed-object-storage.md): managed S3 through an ODF `ObjectBucketClaim` (lsn-operator ADR-0010 and ADR-0015) follows the compact cluster, once it runs ODF (user decision of 2026-12-13: it moves to `v1.1`, WP-0010; the `v0.12` lab has no ODF).

### Optional: multi-environment cluster

lsn-operator ADR-0010 runs dev and prod on one cluster, on tainted node pools. This only
applies to multi-node clusters (compact or production), not to SNO, and is not a done
criterion of this WP.

- [ ] OLM Subscriptions: set `spec.config` (`nodeSelector`, `tolerations`) so the operators
      run on the intended pool.
- [ ] Node Tuning: apply the `vm.max_map_count` Tuned profile to the tainted pools too, if
      OpenSearch runs there.

## Done criteria

- The baseline installs on a compact cluster with a documented sequence, and each building block has a smoke test there.
- Inbound TCP on port 25 through the NLB reaches a pod with the client address preserved, or the reason it cannot be shown is recorded (outbound port 25 is blocked from the lab workstation, as on the SNO).
- The list of OKD equivalents exists, with Keycloak and cert-manager tested.

## Upstream contribution

None.

## Open question: where does the compact lab run?

Answered on 2026-12-10 (user): AWS IPI, 3 nodes. MetalLB L2 is not tested on any current lab; the NLB is. See lsn-socle WP-0002 and ADR-0010.

## Notes

- Taken over by lsn-socle on 2026-12-10 (lsn-socle [ADR-0005](https://github.com/startxfr/lsn-socle/blob/main/docs/adr/ADR-0005-openshift-baseline-from-lsn-startx-context.md), [ADR-0024](../adr/ADR-0024-lsn-socle.md)). This WP stays as the pointer of the WP-0010 rows `v0.12` and `v1.0.0-rc.1`; the tasks are done in lsn-socle WP-0002.
- Moved here from WP-0003 on 2026-12-09 (user decision), so that WP-0003 can be closed on the SNO baseline that was proven. The `v0.12` and `v1.0.0-rc.1` rows of WP-0010 link this WP (`v0.9` until the replan of 2026-12-10) (the `v0.8` row did until 2026-12-09, when the user created `v0.9` for it).
- ODF is not available on SNO (LVM Storage provides block volumes there). ODF is not part of the v0.12 compact lab (decision of 2026-12-10), so the OBC option of ADR-0010 is not tested there.
- The sizing, the cost estimate ($1.5 to 1.7 per hour for the compact cluster, estimate) and what is not known about OKD are in lsn-socle ADR-0010; its figures are replaced by measures at the first runs.
- Result of the SNO test of inbound TCP through the AWS NLB, which replaced MetalLB L2 there: inbound TCP proven on port 8025; port 25 itself not proven from this workstation (outbound 25 is blocked). Install log: [WP-0003](WP-0003-openshift-platform-baseline.md#nlb-test-for-inbound-port-25-instead-of-metallb-l2-1255-to-1300-utc); proposal and decision in [environments/openshift/README.md](../../environments/openshift/README.md#3-decisions-of-2026-12-08-lsn-main-and-open-points).
- Settled on 2026-12-13 by the user: OBC/ODF managed object storage moves after `v1.0` (to `v1.1`, WP-0010); the `v0.12` compact lab has no ODF. The compact run took place on 2026-12-13 (lsn-socle report [2026-12-13 compact run](https://github.com/startxfr/lsn-socle/blob/main/docs/reports/2026-12-13-compact-run-c3.md)): the cluster was installed, checked, given day 2 through Argo CD, measured for ADR-0010, destroyed, and its teardown check passed 6 of 6. The port 25 test and the CloudNativePG RBAC read did not run. OKD is done as recorded in the OKD task of the list above.
