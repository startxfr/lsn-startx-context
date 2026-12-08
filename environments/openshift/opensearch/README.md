# OpenSearch on the SNO: plan (WP-0003)

**Status (2026-12-08): the plan was run on the SNO and the smoke test passed** (see the install log of WP-0003). Applied and kept: `tuned.yaml`,
`operator-values.yaml` (with `SKIP_INIT_CONTAINER`), `scc.yaml` (ADR-0020). Per cluster namespace: `rbac-per-namespace.yaml`. Smoke test only: `opensearch-cluster.yaml`,
`network-policy.yaml`, `smoke-client.yaml`.

OpenSearch is used by Messages (search) and later by find. There is **no OLM package** for it (the catalogs of the SNO only list unrelated
`ack-opensearchserverless-controller` and Keycloak/Redis packages), so the opensearch-k8s-operator is installed with **Helm**, outside OLM, as
ADR-0010 says. This baseline proves the building block on a throwaway cluster; the permanent OpenSearch of a platform is created later by
lsn-operator.

## What was read on the SNO (read-only, 2026-12-08)

- Node: `m6i.4xlarge`, 15.5 vCPU and 60 GiB allocatable, roles `control-plane,master,worker`; Node Tuning Operator is the built-in one and applies the
  Tuned profile `openshift-control-plane` to the node today (`oc get profile`), from the default `Tuned` object (priority 30 for
  `node-role.kubernetes.io/control-plane`, 40 for the rest).
- StorageClass `gp3-csi` (default, `WaitForFirstConsumer`, reclaim `Delete`, expansion allowed). cert-manager is installed (needed by the operator's webhook).
- SCCs: the pods run under `restricted-v2` unless a ServiceAccount is granted another one (`nonroot-v2`, `anyuid` exist).
- The Messages compose stack runs `opensearchproject/opensearch:2.19.2` with the security plugin **disabled**, single node, 512 MiB heap; the backend reads
  `OPENSEARCH_URL` (credentials in the URL) and an optional `OPENSEARCH_CA_CERTS`.

## 1. Tuned: `vm.max_map_count` (`tuned.yaml`)

OpenSearch needs `vm.max_map_count >= 262144` on the node.

- A `Tuned` custom resource of the Node Tuning Operator sets it. The tuned daemon of the node writes the sysctl **at runtime**: **no MachineConfig, no
  kernel argument, no reboot, no node drain.** (A MachineConfig is only needed for kernel arguments or files; it would reboot the single node.)
- The profile only applies to nodes labelled `lsn.startx.fr/opensearch`, so the SNO node is labelled **before** the cluster is created and the first
  start already sees the right value. On the SNO the match is control-plane AND label: the profile `lsn-opensearch-control-plane` includes
  `openshift-control-plane`, i.e. what the node runs today, and adds the sysctl. A second profile covers worker nodes of a compact or production cluster.
- Steps (writes, after review): `oc label node <node> lsn.startx.fr/opensearch=""`, `oc apply -f tuned.yaml`, then check that `oc get profile` shows
  `lsn-opensearch-control-plane` applied (`Applied=True`, no degradation), and read the real value: `oc debug node/<node> -- chroot /host sysctl vm.max_map_count`
  (a short-lived debug pod, so a write: to approve).
- Rollback: remove the label (the node returns to `openshift-control-plane`) or delete the `Tuned` object.
- Not verified yet: the exact merge of `include=openshift-control-plane` with the profile priorities on this build. The check above settles it.

## 2. The operator (Helm, `operator-values.yaml`)

- Repository: `opensearch-k8s-operator`, <https://opensearch-project.github.io/opensearch-k8s-operator/>, chart `opensearch-operator`. Use `--repo` on the
  `helm` command so that nothing is added to the user's Helm configuration.
- **Version to pin** (index read on 2026-12-08):

| Chart | appVersion | Date | API group | Remarks |
|---|---|---|---|---|
| **3.0.14** (proposal) | 3.0.0 | 2026-09-25 | `opensearch.org/v1` (the legacy `opensearch.opster.io` is optional and off in the values) | follows the beta 3.0.12; no external `kube-rbac-proxy` image; webhook certificate through cert-manager (installed); 2.5 months old |
| 2.8.2 (fallback) | 2.8.0 | 2026-02-25 | `opensearch.opster.io/v1` | older and proven with 2.x clusters |

  Proposal: **3.0.14**, with the smoke test below as proof that it runs OpenSearch 2.19.2; fall back to 2.8.2 if it does not. Supported OpenSearch versions are **not
  stated in the chart README**: to verify at the first run.
- Install (write, after review), from a workstation with `KUBECONFIG` set for the command only:

```bash
helm upgrade --install opensearch-operator opensearch-operator \
  --repo https://opensearch-project.github.io/opensearch-k8s-operator/ --version 3.0.14 \
  --namespace opensearch-operator --create-namespace -f operator-values.yaml --wait --timeout 5m
```

- **`SKIP_INIT_CONTAINER=true` on the operator is required on OpenShift** (`manager.extraEnv` in the values). Without it the operator adds a root init
  container (`busybox:latest`, `chown -R 1000:1000` on the data volume) to every pod, and `restricted-v2` refuses it (found in the first smoke test, 2026-12-08;
  read in the operator source, `helpers.SkipInitContainer()`). With it, `restricted-v2` assigns the `fsGroup` and the volume is writable.
- Pods run as non-root (`restricted-v2` assigns the UID). The webhook gets its certificate from a cert-manager self-signed `Issuer` and `Certificate` created
  by the chart: the install also proves cert-manager. Image `opensearchproject/opensearch-operator` comes from Docker Hub: anonymous pulls are rate limited
  per source address and the SNO leaves through one NAT gateway (to watch; a mirror would be the fix).
- Resources: 200m / 350 Mi requested, 500 Mi limit.

## 3. Smoke-test cluster (`opensearch-cluster.yaml`)

A minimal single-node `OpenSearchCluster` in the throwaway namespace `lsn-opensearch-test`: version `2.19.2`, `setVMMaxMapCount: false`, one node with
roles `cluster_manager, data, ingest`, **requests 1 CPU / 2 GiB, limit 2 GiB, heap 1 GiB**, a 20 GiB `gp3-csi` volume, no dashboards.

- `setVMMaxMapCount: false` removes the privileged init container that would otherwise run `sysctl` (refused by `restricted-v2`); step 1 provides the value.
- **Security, a decision for lsn-main.** The draft uses TLS (generated by the operator) and an admin Secret `opensearch-admin` (`username`, `password`) created
  by hand with a random password, never committed and never printed. The alternative is the Messages compose setting (security plugin disabled), reachable only
  inside the cluster behind a NetworkPolicy. TLS needs `OPENSEARCH_CA_CERTS` on the Messages side.
- **Risk, not verified: the UID.** If the operator sets a fixed `runAsUser`/`fsGroup` (1000), `restricted-v2` refuses the pods. The draft leaves both unset. If they
  are refused: grant `nonroot-v2` to the cluster's ServiceAccount (a write, to approve) rather than `anyuid`.
- Success: the operator pod Ready; the cluster `green`; an index created, a document stored and found by a search through the in-cluster service; the node value
  `vm.max_map_count=262144`; the pod is not privileged; the volume is bound. Then the namespace is deleted (the volume has reclaim policy `Delete`) and the result is
  recorded in WP-0003.
- Budget: well inside the 60 GiB of the node (about 2.4 GiB with the operator).

## 4. Order and gates

1. lsn-main reviews this plan, and decides: chart version, security mode.
2. Label the node and apply the `Tuned` object, read the profile and the sysctl.
3. Install the operator with Helm, check its pod and the webhook.
4. Create the admin Secret, apply the smoke-test cluster, run the checks, delete the namespace.
5. Record everything in WP-0003 (one local commit per step), then tick the OpenSearch task.

What stays out of scope: the permanent OpenSearch of a platform (lsn-operator), index templates and the Messages index name (WP-0009), backups and sizing for production.
