# OpenShift baseline (WP-0003)

Assets to install and test the infrastructure operators of the suite on OpenShift 4.22
([ADR-0009](../../docs/adr/ADR-0009-openshift-target-platforms.md),
[ADR-0010](../../docs/adr/ADR-0010-infrastructure-providers.md),
[WP-0003](../../docs/wp/WP-0003-openshift-platform-baseline.md)). First lab: SNO on AWS.

**This baseline is being moved to [`lsn-socle`](https://github.com/startxfr/lsn-socle)**, the infrastructure layer of the suite, block by block ([lsn-socle ADR-0005](https://github.com/startxfr/lsn-socle/blob/main/docs/adr/ADR-0005-openshift-baseline-from-lsn-startx-context.md), [ADR-0024](../../docs/adr/ADR-0024-lsn-socle.md)). The hand-built baseline here, the lab and the operator gates stay current until a block has its role there and lsn-main has validated the move; nothing is removed before that.

**Status: drafts.** Nothing here has been applied to a cluster. The first actions on a cluster are
read-only, and `lsn-main` validates the batch before anything is installed.

## Rules

- The kubeconfig stays **outside every repository**. Pass it for one command only:
  `KUBECONFIG=<path> scripts/preflight.sh`. Its path is never written in a committed file, and the
  script refuses a kubeconfig that sits inside a Git repository.
- No credentials in this directory or in the WP: the access to the lab is kept by the user outside any repository, in local files (mode 600, in a directory such as `~/.config/lsn/secrets/` with mode 700); no shared vault yet: to decide when more people join.
- `.gitignore` here is a safety net (kubeconfig, pull secret, installer directory), not a permission.

## 1. Read-only checks: `scripts/preflight.sh`

```bash
KUBECONFIG=<path> environments/openshift/scripts/preflight.sh               # expects 4.22
KUBECONFIG=<path> environments/openshift/scripts/preflight.sh --expect 4.22 --arch-size 15:55
```

It only runs `get`, `describe`, `api-resources`, `version`, `whoami` and `auth can-i` (every call goes
through a guard that refuses anything else, any call naming Secrets, and `--raw`), refuses a cluster that is not OpenShift (for example kind),
and masks credentials of proxy URLs. It reports:

| Check | What it tells |
|---|---|
| Cluster version | is it 4.22, are `Available`, `Progressing`, `Failing` as expected, degraded cluster operators, cluster age (first certificate rotation in the first 24 h), cluster-admin |
| Node and capacity | topology (SNO), instance type, Ready, allocatable vCPU and memory against the WP-0003 sizing, root volume |
| Storage | default StorageClass, provisioner, volume expansion |
| Catalogs | `redhat-operators`, `community-operators`, `certified-operators` READY, OperatorHub sources enabled |
| Packages | channels and current versions of the ADR-0010 packages: this is what the Subscriptions pin |
| Router and ingress | apps domain, IngressController state, publishing strategy and AWS load balancer type, default certificate, wildcard DNS |
| Proxy | cluster-wide proxy and trust bundle |
| Network and MetalLB | network type, CIDRs, platform, and whether MetalLB L2 is possible at all |
| Monitoring, OLM, tuning | user workload monitoring, installed Subscriptions, OLM v1 API, Tuned objects |

At the end it lists what **cannot** be tested read-only: `vm.max_map_count` on the node, outbound and
inbound port 25, the external S3 and CORS, a test image pull. Those go in the install batch, after review.

Exit status: 0 when there is no FAIL (warnings allowed).

## 2. Subscriptions (drafts): `subscriptions/`

| File | Operator | Catalog | Channel (to verify) | Install mode |
|---|---|---|---|---|
| `cert-manager.yaml` | cert-manager Operator for Red Hat OpenShift | redhat-operators | `stable-v1` | OwnNamespace, `cert-manager-operator` |
| `cloudnative-pg.yaml` | CloudNativePG (certified EDB build; OKD uses community-operators) | certified-operators | `stable-v1` | AllNamespaces, `openshift-operators` |
| `rhbk.yaml` | Red Hat build of Keycloak | redhat-operators | default stable channel of the 4.22 catalog (`stable-v26.6`) | OwnNamespace in the platform namespace (`lasuite-dev` on the SNO), unless the preflight shows AllNamespaces |
| `optional/metallb.yaml` | MetalLB | redhat-operators | `stable` | OwnNamespace; **not for AWS** |
| `optional/external-secrets.yaml` | External Secrets Operator | redhat-operators | to verify | optional, wave 0 does not need it |

- Valkey has no Subscription: the suite operator deploys it. OpenSearch has none either: the
  opensearch-k8s-operator is installed with Helm, and its chart version is pinned in the install batch.
- **How the versions are pinned:** `installPlanApproval: Manual` plus `startingCSV`. The preflight
  prints each channel and its current CSV; the CSV goes into `startingCSV`; the InstallPlan is then
  approved by hand, so nothing upgrades by itself. Package names, channels and install modes are
  taken from the documentation and are marked `VERIFY`, because they could not be read from a catalog yet.
- `kustomization.yaml` lists the three required ones. **Not applied before the review.**

## Tests

- `tests/port25-nlb.yaml`: throwaway test of the AWS NLB for inbound port 25 (see the WP-0003 install log for the result). It is a
  write: apply it only after review, with the client address substituted, and delete the Service before the namespace.

## 3. Decisions of 2026-12-08 (lsn-main) and open points

1. **MetalLB L2 cannot work on AWS.** A VPC does not forward ARP and gives no spare IPs in the node
   subnet, and the preflight says so on any cloud platform. Decided: the port 25 test on the SNO (WP-0003) uses the
   **AWS NLB**; the MetalLB L2 test is in [WP-0012](../../docs/wp/WP-0012-openshift-baseline-compact-okd.md). The NLB test is a write, applied only after `lsn-main` has validated the preflight output:
   - a `Service` of type `LoadBalancer` with `service.beta.kubernetes.io/aws-load-balancer-type: nlb` and
     `externalTrafficPolicy: Local`, `port: 25`, `targetPort: 2525` (a non-root pod cannot bind 25), in front of
     a throwaway TCP echo pod in its own namespace;
   - success: the NLB gets a hostname, a TCP connection to port 25 from outside reaches the pod, and the pod
     sees the client address; then the namespace is deleted;
   - outbound port 25 is blocked by default on EC2: the SMTP relay on 587 (SES) is a separate test.
2. **Where does the compact lab run?** Not decided by the user: the compact 3-node cluster comes in January 2027 (OKD is a single node on AWS, decision of 2026-12-09). To settle before `v0.12`
   (2027-03-05). MetalLB L2 needs a bare-metal or vSphere lab; AWS cannot provide one. Recorded in [WP-0012](../../docs/wp/WP-0012-openshift-baseline-compact-okd.md).
3. **The default router** on an IPI install on AWS publishes through a Classic ELB unless the IngressController
   asks for an NLB: the preflight shows `awsLB`. No change, to be aware of.
4. **RHBK placement** (answer of lsn-operator, its ADR-0005, ADR-0007, ADR-0010): the Keycloak CR lives in the
   SuitePlatform namespace and there may be several platforms (dev, prod). Preferred: one Subscription in
   `openshift-operators` if the package supports AllNamespaces; otherwise one Subscription per platform
   namespace with an OwnNamespace OperatorGroup, `lasuite-dev` for the SNO baseline. The preflight prints the
   install modes of the pinned channel (RHBK is expected to offer OwnNamespace and SingleNamespace only).
   CloudNativePG stays in `openshift-operators`: lsn-operator creates one CNPG Cluster per Suite namespace and a
   Keycloak database Cluster per platform namespace. lsn-operator never installs these operators (it reports
   `ProviderMissing` when their CRDs are absent), so this baseline does.
   **Namespace ownership:** the baseline creates `lasuite-dev` before any SuitePlatform exists. When
   lsn-operator later reconciles a SuitePlatform there, it must **adopt** that existing namespace and never
   delete or prune it, because the RHBK operator lives in it. Confirmed by lsn-operator (2026-12-08): it adopts a
   pre-existing namespace, only adds the label `lasuite.startx.fr/platform=<name>` (it sets
   `app.kubernetes.io/managed-by` only on a namespace it creates), sets no ownerReference, never deletes it, and never reads or
   changes OperatorGroups and Subscriptions; its prune only touches its own inventory. Covered by an envtest case.
   The baseline therefore sets **no** `lasuite.startx.fr/*` label on `lasuite-dev`: a value other than the
   SuitePlatform name would make the platform report `NamespaceConflict`.
5. **Subscriptions**: `installPlanApproval: Manual`; `startingCSV` is filled from the preflight output and
   `lsn-main` reviews the filled files before anything is applied.
