# WP-0003: OpenShift platform baseline on SNO (wave 0)

- Status: done (2026-12-09). The SNO baseline was applied and verified on 2026-12-08, the router points are answered by the WP-0004 findings; the compact cluster, MetalLB L2 and OKD moved to [WP-0012](WP-0012-openshift-baseline-compact-okd.md)
- Owner: lsn-assist (Claude session, coordinated by lsn-main)
- Created: 2026-12-07 · Updated: 2026-12-09
- Related: [ADR-0009](../adr/ADR-0009-openshift-target-platforms.md), [ADR-0010](../adr/ADR-0010-infrastructure-providers.md),
  [WP-0012](WP-0012-openshift-baseline-compact-okd.md) (compact cluster and OKD, split from this WP),
  [WP-0004](WP-0004-docs-chart-openshift.md) (router findings), [WP-0010](WP-0010-release-roadmap.md),
  [platform building blocks](../analysis/openshift-readiness/platform-building-blocks.md)
- Lab naming: on 2026-12-09 the SNO lab moved to `lasuite-dev` and `lasuite-dev-<app>` ([ADR-0021](../adr/ADR-0021-dev-environment-naming.md), current state in
  [environments/openshift/lasuite-dev/](../../environments/openshift/lasuite-dev/README.md)). The install log below keeps the namespaces of its date: `lasuite-prod` stays
  until lsn-operator deletes the `SuitePlatform` `prod`, and the smoke-test namespaces (`lsn-nlb-test`, `lsn-uwm-test`, `lsn-opensearch-test`) were
  throwaway.

## Objective

A documented, repeatable baseline of the infrastructure operators that the suite needs, installed and
tested on an OCP 4.22 SNO cluster. The compact 3-node cluster and OKD are in
[WP-0012](WP-0012-openshift-baseline-compact-okd.md) (split on 2026-12-09, so that this WP can be closed on what was proven).

## Scope

- **In:**
  - CloudNativePG, Valkey, the RHBK operator, S3 (an external S3 on SNO), the OpenSearch operator, cert-manager,
    the inbound TCP path (AWS NLB on SNO) and user workload monitoring.
  - Node Tuning for `vm.max_map_count`.
  - Assets in `environments/openshift/` (same pattern as `environments/kind/`).
- **Out:** the apps (WP-0004 to WP-0008), production hardening (backups, HA sizing), GPU, OpenShift AI; the compact cluster, MetalLB L2, OKD and the multi-environment cluster ([WP-0012](WP-0012-openshift-baseline-compact-okd.md)).

## Tasks

- [x] Provision a SNO 4.22 lab. Done 2026-12-08 (AWS, OpenShift 4.22.24). Access to the labs is kept by the user outside any repository, in local files (mode 600, in a directory such as `~/.config/lsn/secrets/` with mode 700); no shared vault yet: to decide when more people join; never in this repository, never in a chat.
- [x] Compact 3-node lab: moved to [WP-0012](WP-0012-openshift-baseline-compact-okd.md) (2026-12-09).
- [x] Install the operators from OperatorHub (Subscriptions as YAML) and pin their channels and versions.
      Record the tested RHBK version (the CSV) here: lsn-operator WP-0004 pins against it.
      Tested RHBK CSV: `rhbk-operator.v26.6.9-opr.2` (channel `stable-v26.6`, 4.22.24 catalog), installed and `Succeeded`
      on the SNO on 2026-12-08 (see the install log). Only the operator is tested, no `Keycloak` CR yet.
      Done on the SNO on 2026-12-08: cert-manager, CloudNativePG and RHBK, from OperatorHub, pinned. OpenSearch is installed with Helm
      (opensearch-k8s-operator) and Valkey by the suite operator, both outside OLM: each is tracked by its own task, not by this one.
- [x] Find the S3 for SNO: a customer-like external S3 reachable from browsers, with its Route, TLS and CORS.
      Amazon S3, one bucket per app (docs, drive, messages) with CORS where browsers upload: TLS is native and no Route is needed.
      Package in [environments/openshift/s3/](../../environments/openshift/s3/README.md); the Secret `lasuite-s3` was created in `lasuite-prod`
      (see the install log), and since 2026-12-09 is copied into the three `lasuite-dev-<app>` namespaces ([ADR-0021](../adr/ADR-0021-dev-environment-naming.md)). The user created the buckets and the IAM user `<lab-app-iam-user>` on 2026-12-08 in the lab region, with the `aws` CLI
      loop of the package, and pasted the output to lsn-main, who checked it: buckets `<lab-dev-docs-bucket>`, `<lab-dev-drive-bucket>` and
      `<lab-dev-messages-bucket>`, CORS on drive and messages only; lsn-main never saw the key. lsn-assist has no AWS access and did not check
      them itself. The first end-to-end proof is an upload from a browser in Drive and Messages
      ([WP-0005](WP-0005-drive-chart-openshift.md), [WP-0006](WP-0006-messages-helm-chart.md)), and `AWS_S3_UPLOAD_ACL=default` for Drive
      was to be confirmed there.
      **First proof done 2026-12-09 with Drive on the real bucket** ([WP-0005](WP-0005-drive-chart-openshift.md#s3-on-the-real-aws-bucket-2026-12-09)): presigned PUT 200 with the default
      ACL `private` (so `AWS_S3_UPLOAD_ACL=default` is **not** needed on this bucket), reads signed path-style on `https://s3.eu-north-1.amazonaws.com` 200, anonymous read 403, CORS preflight
      allowed from the app origin and refused from another; no `AWS_S3_DOMAIN_REPLACE` needed. The user reported on 2026-12-09 that the Drive browser tests on the SNO work (steps not detailed).
- [x] MetalLB L2 and the port 25 test: moved to [WP-0012](WP-0012-openshift-baseline-compact-okd.md) (MetalLB L2 cannot work on AWS). On the SNO the AWS NLB replaced it: inbound
      TCP proven on port 8025 with the client address preserved, port 25 itself not proven from this workstation (outbound 25 is blocked), see the
      [NLB test](#nlb-test-for-inbound-port-25-instead-of-metallb-l2-1255-to-1300-utc) and
      [environments/openshift/README.md](../../environments/openshift/README.md#3-decisions-of-2026-12-08-lsn-main-and-open-points).
- [x] Run OpenSearch with `setVMMaxMapCount: false` plus a Tuned profile (done 2026-12-08, see the install log; SCC per [ADR-0020](../adr/ADR-0020-opensearch-dedicated-scc.md)).
- [x] Enable user workload monitoring and check that a ServiceMonitor is scraped (done 2026-12-08, see the install log).
- [x] OKD 4.22 community equivalents (Keycloak and cert-manager at least): moved to [WP-0012](WP-0012-openshift-baseline-compact-okd.md) (2026-12-09).
- [x] Verify the open router points, answered on the SNO by the Docs chart work ([WP-0004](WP-0004-docs-chart-openshift.md), 2026-12-08):
  - ExternalName backends: **not converted** by the Ingress-to-Route controller (finding D3, `No valid target port for backend service`, the router answers 404 on `/media/`,
    [overlay results](WP-0004-docs-chart-openshift.md#overlay-results-2026-12-08)). Resolved by the in-chart media proxy, whose Route points to a real Service
    ([media proxy results](WP-0004-docs-chart-openshift.md#media-proxy-results-2026-12-08)); media 200 with a session, 403 without, on the SNO.
  - Ingress-to-Route without a TLS secret: works **only if** `className: ""`, `tls.enabled: false` on every Ingress (otherwise `Invalid or missing TLS secret` and no Route) and the
    annotation `route.openshift.io/termination: edge` (finding D4, same section). The chart's own Routes (`openshift` flag) no longer depend on the controller.
  - `timeout-tunnel` on WebSockets: kept on the WebSocket Route (finding D5, same section). The WebSocket upgrade answers 101 through the Route and the user edited a document in a browser
    on the SNO ([D10 resolved](WP-0004-docs-chart-openshift.md#d10-resolved-by-option-1-user-decision-2026-12-08), [browser check](WP-0004-docs-chart-openshift.md#browser-check-on-the-sno-2026-12-08));
    the value of the tunnel timeout itself (an idle connection cut after it) was not measured.

### Moved to WP-0012 (2026-12-09)

The compact cluster, MetalLB L2 with the port 25 test, the OKD equivalents and the "multi-environment cluster" tasks (OLM `spec.config`, MetalLB speaker tolerations, Tuned on
tainted pools) are in [WP-0012](WP-0012-openshift-baseline-compact-okd.md), with the open question on the location of the compact lab.

## Done criteria

- A documented sequence installs the baseline on an empty SNO: the Subscriptions, the install log, the test beds and `environments/openshift/` (the compact cluster is WP-0012).
- Each building block of the SNO has a smoke test or a result in the install log: cert-manager, CloudNativePG, RHBK (also with a running Keycloak, [WP-0007](WP-0007-identity-keycloak-realm.md)),
  OpenSearch, user workload monitoring, the NLB, S3 (Drive on the real bucket, [WP-0005](WP-0005-drive-chart-openshift.md)).

## Upstream contribution

None.

## First lab: SNO on AWS

Decided on 2026-12-07: this lab is approved as described below. The target is the first half of
December, so that minors from v0.4 can pass their SNO gate (WP-0010). A person provisions the
AWS account and the cluster. lsn-assist writes the baseline assets, and lsn-operator reviews
them, since its infrastructure components (lsn-operator ADR-0005) build on this baseline.

Sizing for wave 0 plus the wave 1 MVP (Docs, Drive, Messages, file-scanner), with headroom for
one wave 2 product. Estimated on 2026-12-07 from the charts' components; to be checked against
real usage.

| Consumer | vCPU (requests) | RAM |
|---|---:|---:|
| OpenShift SNO itself (control plane, router, monitoring, OLM, console) | ~6 | ~16 GiB |
| User workload monitoring, cert-manager, operators (CNPG, RHBK, OpenSearch) | ~1 | ~3 GiB |
| PostgreSQL (CNPG, 1 instance: docs, yhub, drive, messages, keycloak) | 1 | 2 GiB |
| Valkey ×2 (durable for yhub, plus a shared one) | 0.5 | 1 GiB |
| RHBK | 1 | 1.5 GiB |
| OpenSearch (1 node, 1 GiB heap) | 1 | 2 GiB |
| Docs (backend, celery, frontend, yhub, y-provider, media proxy) | 1.5 | 3 GiB |
| Drive (backend, workers, beat, frontend, media proxy) | 1.2 | 2.5 GiB |
| Messages (backend, 3 workers, beat, frontend, pymta, rspamd + Valkey + unbound) | 2.5 | 5 GiB |
| file-scanner (app + clamd; clamd briefly doubles its memory while reloading signatures) | 0.5 | 3 GiB |
| **Total** | **~16** | **~39 GiB** |

**Instance**

- Type: **`m6i.4xlarge`** (16 vCPU, 64 GiB). `m7i.4xlarge` also works.
- `m6i.2xlarge` (8 vCPU, 32 GiB) meets the SNO minimum but cannot hold the MVP.
- Use `m6i.8xlarge` once Meet or find is added.

**Storage (gp3)**

- Root volume: 250 GiB, 6000 IOPS, 250 MiB/s (etcd latency).
- Persistent volumes, about 110 GiB, on the default `gp3-csi` StorageClass:

  | Volume | Size |
  |---|---:|
  | PostgreSQL | 30 GiB |
  | OpenSearch | 20 GiB |
  | Valkey | 2 × 5 GiB |
  | ClamAV database | 5 GiB |
  | Prometheus (user workload monitoring) | 20 GiB |
  | Spare | 25 GiB |

**Install** (IPI, single AZ)

- `controlPlane.replicas: 1`, `compute.replicas: 0`, `platform.aws.type: m6i.4xlarge`.
- `rootVolume: {size: 250, type: gp3, iops: 6000}`.
- A base domain in a Route 53 public hosted zone.
- Region: `eu-west-3` (Paris).

**AWS services**

| Need | AWS service |
|---|---|
| S3 | **Amazon S3**: one bucket per app, an IAM user per app, CORS for browser uploads (Drive, Messages). This is the "external S3" of ADR-0010 |
| SMTP inbound | **AWS NLB**: a `LoadBalancer` Service with `service.beta.kubernetes.io/aws-load-balancer-type: nlb` and `externalTrafficPolicy: Local`. MetalLB L2 cannot work in a VPC |
| SMTP outbound | **Relay on 587**, e.g. Amazon SES SMTP. EC2 blocks outbound port 25 by default |
| Created by the installer | API and ingress load balancers, one NAT gateway, Route 53 records |

**Rough cost** (on-demand, eu-west-3, 24/7, to confirm with the AWS calculator)

| Item | Per month |
|---|---:|
| Instance | ~$650–700 |
| EBS | ~$60–70 |
| Load balancers and NAT gateway | ~$100–130 |
| **Total** | **≈ $850–950** |

Stop the instance outside working hours to cut the bill, but not during the first 24 hours after
install: the first certificate rotation happens then.

## Open question: where does the compact lab run?

Moved to [WP-0012](WP-0012-openshift-baseline-compact-okd.md#open-question-where-does-the-compact-lab-run) (2026-12-09).

## Notes

ODF is not available on SNO; LVM Storage provides block volumes there. On AWS, the `gp3-csi`
StorageClass is enough.

## Batch 1 (drafts, 2026-12-08)

In [environments/openshift/](../../environments/openshift/README.md): `scripts/preflight.sh`, read-only checks to
run first on the SNO (version, node and capacity, StorageClass, catalogs and package channels, router and
ingress domain, proxy, network and MetalLB feasibility, monitoring, OLM, tuning), and drafts of the
Subscriptions (cert-manager, CloudNativePG, RHBK; MetalLB and External Secrets optional) pinned by
`installPlanApproval: Manual` + `startingCSV`. Tested against a fake `oc` only. Nothing is applied before
`lsn-main` has validated the batch. Access to the lab: kept by the user outside any repository, in local files (mode 600, in a directory such as `~/.config/lsn/secrets/` with mode 700); no shared vault yet: to decide when more people join; never in this repository.

## Lab notes (SNO on AWS, 2026-12-08)

- Cluster `lsnsno` in `eu-north-1` (not `eu-west-3`), one `m6i.4xlarge` node; 15.5 vCPU and 60 GiB allocatable.
- **Deviation:** the root volume is `io1` with 5000 IOPS, not `gp3` with 6000 IOPS as planned above. Accepted
  by `lsn-main`: etcd is fine on `io1`.
- **Upgrade in place:** the cluster was created on OpenShift 4.20.42 (channel `stable-4.20`), so the user upgrades it
  to 4.22 in two hops, through channel `candidate-4.22` which offers both: 4.20.42 to 4.21.44 (started
  2026-12-08 11:00Z, by the user), then 4.21.44 to 4.22.24 (a `stable-4.22` version), after which the channel
  is set back to `stable-4.22`. Admin acknowledgement gates are read and reported, never acked by lsn-assist.
  Times (UTC):
  - 4.20.42 installed 2026-12-08 10:04, completed 10:45.
  - Hop 1, 4.20.42 to 4.21.44: started 11:00, completed 11:48 (49 min). Seen by lsn-assist: a few `Failing=True`
    phases ("Unable to apply 4.21.44", transient, while the apiserver, network and machine-config operators
    restarted), the API unreachable twice, and no admin acknowledgement gate. At the end `Available=True`,
    `Progressing=False`, no ClusterOperator unavailable or degraded, node Ready on Kubernetes v1.34.11.
  - Channel set to `stable-4.22` by the user; `oc adm upgrade` recommends 4.22.24. Right after hop 1,
    `Upgradeable=False` (reason `UpdateInProgress`) was still shown: to re-read before hop 2.
  - Hop 2, 4.21.44 to 4.22.24: started 11:54 (by the user), completed 12:49 (55 min). Same pattern as hop 1: API
    unreachable during the control plane restarts, a few `Failing=True` phases under two minutes, no admin
    acknowledgement gate. At the end `Available=True`, `Progressing=False`, no ClusterOperator unavailable or
    degraded, node Ready on Kubernetes v1.35.10. `Upgradeable=False` (`UpdateInProgress`) was still shown after
    completion. Total from 4.20.42 to 4.22.24: about 1 h 45 min of upgrade time.
  - First preflight on 4.22.24: 0 failure, 1 warning (cluster age). Pins read from the catalog: cert-manager
    `cert-manager-operator.v1.21.0` (`stable-v1`), CloudNativePG `cloudnative-pg.v1.30.2` (certified-operators,
    `stable-v1`), RHBK `rhbk-operator.v26.6.9-opr.2` (`stable-v26.6`, install modes OwnNamespace and SingleNamespace
    only). MetalLB and External Secrets support AllNamespaces only. An OpenShift GitOps Subscription already
    exists on the cluster (not ours).
- **Decisions of 2026-12-08 (lsn-main):** CloudNativePG from `certified-operators`, channel `stable-v1`; RHBK on the
  default stable channel of the 4.22 catalog; cert-manager on the default channel `stable-v1`. Package names and
  install modes are re-read on 4.22 before `startingCSV` is filled.

## Install log (SNO, 2026-12-08)

Applied one operator at a time with `oc apply` on the reviewed Subscriptions, `installPlanApproval: Manual`. Only
the InstallPlan whose `clusterServiceVersionNames` is exactly the pinned `startingCSV` is approved; later plans
stay unapproved, which is the pin. Times are UTC.

### cert-manager

- Applied `subscriptions/cert-manager.yaml` (Namespace `cert-manager-operator`, OwnNamespace OperatorGroup, Subscription).
- InstallPlan `install-zrl68` (created 12:51:56) contained only `cert-manager-operator.v1.21.0`: approved by hand.
- CSV `cert-manager-operator.v1.21.0` `Succeeded` at 12:52:24 (28 s after the plan was created).
- Operator pod `Running`; CRDs present (`certificates`, `issuers`, `clusterissuers.cert-manager.io`, `certmanagers.operator.openshift.io`, ...).
  The operator then started its operands in namespace `cert-manager`: `cert-manager`, `cainjector` and `webhook`, all `1/1 Running`
  about 30 s later. No other InstallPlan exists.

### CloudNativePG

- Applied `subscriptions/cloudnative-pg.yaml` (Subscription in `openshift-operators`, source `certified-operators`, channel `stable-v1`).
  `openshift-operators` had no InstallPlan before: the Manual approval there now applies to every future Subscription in that namespace.
- InstallPlan `install-fzmc2` (created 12:53:19) contained only `cloudnative-pg.v1.30.2`: approved by hand.
- CSV `cloudnative-pg.v1.30.2` `Succeeded` at 12:53:42 (23 s after the plan). Subscription `AtLatestKnown`.
- Deployment `cnpg-controller-manager` `1/1`; the `postgresql.cnpg.io` CRDs are present (`clusters`, `databases`, `poolers`,
  `scheduledbackups`, `backups`, `imagecatalogs`, `clusterimagecatalogs`, `databaseroles`, `failoverquorums`, `publications`, `subscriptions`).
  Nothing deployed with it.

### Red Hat build of Keycloak

- Applied `subscriptions/rhbk.yaml`: Namespace `lasuite-prod` (created by the baseline, no `lasuite.startx.fr/*` label, as lsn-operator
  requires), OwnNamespace OperatorGroup `rhbk-operator`, Subscription (channel `stable-v26.6`, `redhat-operators`).
- InstallPlan `install-wbwl9` (created 12:54:36) contained only `rhbk-operator.v26.6.9-opr.2`: approved by hand.
- CSV `rhbk-operator.v26.6.9-opr.2` `Succeeded` at 12:55:02 (26 s after the plan). Deployment `rhbk-operator` `1/1`.
- CRDs present: `keycloaks.k8s.keycloak.org` and `keycloakrealmimports.k8s.keycloak.org`. No `Keycloak` CR created: the operator is tested,
  not a running Keycloak. The tested version, for lsn-operator WP-0004: `rhbk-operator.v26.6.9-opr.2`.
- The three operators were installed in about 4 minutes in all (12:51 to 12:55), and no InstallPlan beyond the pinned ones exists.

### NLB test for inbound port 25 (instead of MetalLB L2), 12:55 to 13:00 UTC

Manifest: [environments/openshift/tests/port25-nlb.yaml](../../environments/openshift/tests/port25-nlb.yaml). Namespace
`lsn-nlb-test`, a TCP server (UBI 9 Python, non-root, `restricted` SCC) on 2525 that answers with the address it sees, behind a
Service of type `LoadBalancer`: annotation `aws-load-balancer-type: nlb`, `externalTrafficPolicy: Local`, port 25 to 2525, plus
port 8025 to 2525 to tell an NLB problem from a filtered outbound port 25. `loadBalancerSourceRanges` set to the workstation's
public address as a /32 (substituted at apply time, never committed).

| Check | Result |
|---|---|
| NLB created by the Service, hostname in `status.loadBalancer` | yes, events `EnsuringLoadBalancer` then `EnsuredLoadBalancer` within seconds; usable about 3 minutes after the apply |
| External TCP from the workstation through the NLB, port 8025 | **works**: banner `220 lsn-nlb-test ready` |
| Source IP preserved with `externalTrafficPolicy: Local` | **yes**: the pod saw `peer=` the workstation's public address, not a node or NAT address |
| External TCP through the NLB, port 25 | **not demonstrated**: times out, but outbound TCP 25 from this workstation is blocked (a TCP connection to `portquiz.net:25` also fails), so the client side is filtered |
| Port 25 to targetPort 2525 mapping | **yes**, checked from inside the pod through the ClusterIP `echo:25` |
| NLB listener on port 25 | not observed directly (no AWS API access here); the listener is created by the same Service mechanism as 8025, which works |
| Hairpin from a pod through the NLB hostname | not run: the source range allows only the workstation, and it was not widened |
| Cleanup | Service deleted first: events `DeletingLoadBalancer` then `DeletedLoadBalancer`; then the namespace (0 pods left); `router-default` is the only `LoadBalancer` Service left |

Conclusion: the AWS NLB path works for inbound TCP on the SNO with the client address preserved, which is what the Messages
inbound SMTP service needs. A real SMTP connection on port 25 from the Internet still has to be shown from a network that
allows outbound 25 (or from a pod, with a temporary wider range, if lsn-main allows it). Other limits: EC2 blocks *outbound*
port 25 by default (the relay on 587, e.g. SES, is a separate test), and the NLB takes about 3 minutes to become reachable.
The MetalLB task stays open: it can only be done on a bare-metal or vSphere lab.

### User workload monitoring, 13:02 to 13:10 UTC

- `openshift-monitoring/cluster-monitoring-config` did not exist: created (`oc create`, so nothing could be overwritten) with the single key
  `enableUserWorkload: true`. If it exists elsewhere, the key must be merged into its `config.yaml`, never replaced.
- Within about 3 minutes the `openshift-user-workload-monitoring` pods were Ready: `prometheus-operator` 2/2, `prometheus-user-workload-0` 6/6,
  `thanos-ruler-user-workload-0` 4/4. The `monitoring` ClusterOperator stayed Available, not Progressing, not Degraded.
- Scrape proof with [tests/uwm-scrape.yaml](../../environments/openshift/tests/uwm-scrape.yaml): namespace `lsn-uwm-test`, the Prometheus example
  app, a Service and a `ServiceMonitor`. About a minute after the pod was Ready, the target `example-app` was `health=up` with no error in the
  user-workload Prometheus, and the Thanos querier (through its Route, verified with the router CA, token read from a temporary file) returned
  `up{namespace="lsn-uwm-test"} = 1`. The application counter `http_requests_total` had no series yet: the example app only creates it on the first
  request, so only `up` proves the scrape. Namespace deleted afterwards.

### OpenSearch, step 1: Tuned (13:14 UTC)

Plan: [environments/openshift/opensearch/](../../environments/openshift/opensearch/README.md), reviewed by lsn-main (chart 3.0.14, security plugin on).

- Node labelled `lsn.startx.fr/opensearch=""`, `Tuned` object `lsn-opensearch` applied.
- `Profile` of the node switched within seconds from `openshift-control-plane` to `lsn-opensearch-control-plane`: `Applied=True`, `Degraded=False`
  ("TuneD profile applied"). No MachineConfig, no reboot, no node drain: the node stayed `Ready` throughout.
- Value read with one `oc debug node` pod (`chroot /host sysctl vm.max_map_count`): `vm.max_map_count = 262144`. The debug pod is gone afterwards.
- The profile merge (`include=openshift-control-plane` plus the sysctl) works on this build.

### OpenSearch, step 2: the operator by Helm (13:15 UTC)

- `helm upgrade --install opensearch-operator opensearch-operator --repo https://opensearch-project.github.io/opensearch-k8s-operator/ --version 3.0.14`
  in namespace `opensearch-operator`, with the reviewed values (no repository added to the user's Helm configuration). Release `deployed`, revision 1.
- The pod runs under **`restricted-v2`** with an assigned UID (1000810000), `runAsNonRoot`. No SCC was granted. Image `opensearchproject/opensearch-operator:3.0.0`,
  Ready within the install `--wait`.
- Only the `opensearch.org` CRDs exist (10 of them, among them `opensearchclusters`): the legacy `opensearch.opster.io` API is off. For lsn-operator, provider
  detection keys on `opensearchclusters.opensearch.org`, version `v1`.
- The webhook certificate comes from cert-manager: the self-signed `Issuer` and the serving `Certificate` are Ready, and the `ValidatingWebhookConfiguration` exists.
  This also proves cert-manager on the SNO.

### OpenSearch, step 3: smoke test stopped at the first pod (13:17 UTC)

- Created in `lsn-opensearch-test`: the admin Secret (random password, never printed), the NetworkPolicy
  [network-policy.yaml](../../environments/openshift/opensearch/network-policy.yaml), and the `OpenSearchCluster` (2.19.2, `setVMMaxMapCount: false`).
  The operator ran its security-config job (image pulled from Docker Hub in 11 s, no rate limit) and created the StatefulSet.
- **Failure:** the StatefulSet cannot create its pod. `restricted-v2` refuses the init container `init` (`docker.io/busybox:latest`, `runAsUser: 0`,
  `chown -R 1000:1000 /usr/share/opensearch/data`) that the operator adds: "initContainers[0].runAsUser: Invalid value: 0". The main container has
  no fixed UID, so the cluster draft itself is fine. The two volumes stay `Pending` (`WaitForFirstConsumer`) and the cluster phase is `RUNNING`, health unknown.
- Cause, read in the operator source (3.0.14): the chown init container is added unless the operator process has the environment variable
  `SKIP_INIT_CONTAINER=true` (`helpers.SkipInitContainer()`), for the data pods and for the bootstrap pod. It is an operator setting, not a field of the cluster.
- Proposed fix, **not applied**: `manager.extraEnv: [{name: SKIP_INIT_CONTAINER, value: "true"}]` in the Helm values and a `helm upgrade`. On OpenShift
  `restricted-v2` assigns the `fsGroup`, so the CSI volume is writable without the chown. No SCC is granted (neither `anyuid` nor `nonroot-v2`).
  The step is stopped until lsn-main agrees.

### OpenSearch, step 3 resumed: second failure, the image needs UID 1000 (13:19 to 13:27 UTC)

- `SKIP_INIT_CONTAINER=true` set on the operator (`manager.extraEnv`, `helm upgrade`, revision 2, same chart 3.0.14): the new `StatefulSet` has no init container.
  The operator did **not** update the existing `StatefulSet` and, after I deleted it, it did not recreate it either (it waits on its own `securityconfig-update`
  job, which waits for a cluster that does not exist). Allowed in the test namespace, so I deleted the `OpenSearchCluster` and its Pending volume and applied
  the same draft again: the pods were created.
- **The pods now pass `restricted-v2`**: `runAsUser` and `fsGroup` are the UID assigned by the SCC (1000820000), `runAsNonRoot`, capabilities dropped, no privilege.
- **Second failure, at start:** the containers crash with `./opensearch-docker-entrypoint.sh: Permission denied` (data pod and bootstrap pod,
  `CrashLoopBackOff`). Cause, read in the image `docker.io/opensearchproject/opensearch:2.19.2` (inspected locally with podman): `/usr/share/opensearch` is
  `drwx------ 1000:1000`, so only UID 1000 can enter the working directory; the files inside are `rwxr-xr-x` but unreachable. The image is not usable with an
  arbitrary UID, so `restricted-v2` cannot run it, with or without the init container.
- Options, **none applied**, for lsn-main: (1) the draft sets `general.podSecurityContext` to `runAsUser: 1000, runAsGroup: 1000, fsGroup: 1000,
  runAsNonRoot: true` and the cluster's ServiceAccount is allowed a SCC that accepts UID 1000: the built-in `nonroot-v2` (any non-root UID) or a dedicated
  SCC that only allows `MustRunAs` UID 1000 and fsGroup 1000, with no other privilege (narrower, preferred over `nonroot-v2`, never `anyuid`); (2) an image rebuilt
  with group-writable and group-executable permissions (`g=u`), which we do not have; (3) another distribution of the image, not found.

### S3 credentials Secret (2026-12-08)

- The Secret `lasuite-s3` exists in `lasuite-prod`, created by the user on 2026-12-08, as reported and checked by lsn-main: both keys, `AWS_ACCESS_KEY_ID`
  and `AWS_SECRET_ACCESS_KEY`, are present, with 20 and 40 characters. The values were not read (lsn-assist never reads Secrets).

### OpenSearch, step 3 passed with the dedicated SCC (13:28 to 13:31 UTC)

Decision: [ADR-0020](../adr/ADR-0020-opensearch-dedicated-scc.md), dedicated SCC pinned to UID 1000. Files in
[environments/openshift/opensearch/](../../environments/openshift/opensearch/README.md): `scc.yaml` (the cluster-scoped SCC `lsn-opensearch`),
`rbac-per-namespace.yaml` (ServiceAccount `opensearch`, Role with `use` on that SCC only, RoleBinding to that ServiceAccount only, namespace as a placeholder),
`opensearch-cluster.yaml` (`general.serviceAccount: opensearch`, pod security context 1000), `smoke-client.yaml`, `network-policy.yaml`.

- The SCC was applied with users and groups empty. `oc auth can-i use securitycontextconstraints/lsn-opensearch -n <ns> --as=system:serviceaccount:<ns>:opensearch` is `yes` for the ServiceAccount `opensearch` and `no` for `default`.
  (Corrected 2026-12-09: the short form `oc auth can-i use scc/lsn-opensearch` always answers `no`; use the full resource name with `-n` and `--as`.)
- The `OpenSearchCluster` of the previous attempt was deleted and created again (the operator does not update an existing StatefulSet). The data pod and the bootstrap
  pod were **admitted under `openshift.io/scc=lsn-opensearch`**, UID 1000, fsGroup 1000, ServiceAccount `opensearch`, not privileged: not `restricted-v2`, nothing broader.
- The cluster reached **green** within about two minutes (OpenSearch 2.19.2, 1 node, 5 active shards).
- From a client pod in the same namespace, over TLS with the operator's CA and the admin credentials read from the Secret into environment variables (never printed):
  a request without credentials gets `401`; an index was created, a document stored, found by a search (1 hit), and the index deleted. `vm.max_map_count` is 262144 (step 1).
- NetworkPolicy: a pod in another namespace times out (`curl` exit 28) on the OpenSearch service; the cluster is reachable only from its own namespace and the operator namespace.
- Note for the clients (Messages): the Secret `opensearch-ca` holds the CA **private key** (`ca.key`) next to `ca.crt`. A client must mount `ca.crt` only
  (`smoke-client.yaml` does, with `items`).
- Cleanup: the namespace `lsn-opensearch-test` was deleted (volumes released). **Kept**: the SCC, the Tuned object and the node label, the operator in `opensearch-operator`.
- The ServiceAccount `opensearch`, Role and RoleBinding `use-scc-lsn-opensearch` of `rbac-per-namespace.yaml` were **applied to `lasuite-prod` by the user on 2026-12-08**
  (the command was refused by the permission check of lsn-assist's session; the namespace is now adopted by lsn-operator's `SuitePlatform`). Checked read-only afterwards:
  `use` on the SCC is `yes` for `lasuite-prod:opensearch` and `no` for `lasuite-prod:default`. No OpenSearch cluster exists in `lasuite-prod` yet.
- Finding to carry to lsn-operator and to the Messages chart: the operator's Secret `<cluster>-ca` holds the CA **private key** (`ca.key`) next to `ca.crt`; clients
  mount `ca.crt` only. lsn-main told lsn-operator.

