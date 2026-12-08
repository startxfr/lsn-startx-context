# OpenShift building blocks for the suite

This page lists the infrastructure the suite's apps need on OpenShift and which operator provides each piece.

- Date: 2026-12-07. Sources: web research (official documentation first).
- Targets: OCP/OKD 4.22 in three topologies: single-node (SNO), compact 3-node, and production with infra nodes
  ([ADR-0009](../../adr/ADR-0009-openshift-target-platforms.md)).
- Provider policy: Red Hat first, then certified, then community, with "bring your own" always possible
  ([ADR-0010](../../adr/ADR-0010-infrastructure-providers.md)).

Support levels used in the tables:

- **RH**: supported with the OpenShift subscription.
- **Cert**: certified partner operator, supported by its vendor.
- **Comm**: community operator.

On **OKD**, the Red Hat operators are not in the catalog; use the community build listed in the OKD column.

## Data and identity

| Need | Default provider | Support | OKD | SNO notes | Key CRDs and notes |
|---|---|---|---|---|---|
| PostgreSQL | **CloudNativePG** | Comm (a certified EDB build exists) | same | 1 instance | `postgresql.cnpg.io/v1` `Cluster`, `Database`, `Pooler`, `ScheduledBackup`. Alternative: Crunchy PGO v5 (Cert; production needs a subscription) |
| Redis / Valkey | **Valkey** managed by the suite operator, or external | Comm | same | 1 instance | Red Hat ships no Redis operator. Other choices: OT-Container-Kit redis-operator (Comm), Redis Enterprise (Cert, licensed, at least 3 nodes). The Docs yhub stream needs AOF and no eviction |
| Keycloak | **Red Hat build of Keycloak (RHBK) operator** | RH | Keycloak community operator (same `k8s.keycloak.org` CRDs) | OK | `Keycloak`, `KeycloakRealmImport`. **The import only creates; it never updates.** Clients and mappers after day 1 need the Admin API or keycloak-config-cli. We use the **standard image** (ADR-0011), so Messages loses its optional providers |
| S3 | **ODF ObjectBucketClaim** if ODF is present, otherwise **external S3** | RH (ODF subscription) | Rook/Ceph RGW OBC, or external | ODF is not on SNO, so use external S3 | `objectbucket.io/v1alpha1` `ObjectBucketClaim` gives a ConfigMap (`BUCKET_HOST/PORT/NAME`) and a Secret. `BUCKET_HOST` is cluster-internal, so presigned browser uploads (Drive, Messages, Conversations) need an S3 Route. **MinIO community was archived in April 2026: do not use it** |
| OpenSearch (Messages, find) | opensearch-k8s-operator, or external | Comm (installed with Helm, not in OperatorHub) | same | 1 node | `OpenSearchCluster`. Set `setVMMaxMapCount: false` and handle the sysctl with the Node Tuning Operator. Stackable's operator is certified |

## Network, security and operations

| Need | Provider | Support | Notes |
|---|---|---|---|
| HTTP ingress | **OpenShift Router (Routes)** | built in | Ingress objects are translated into Routes, but only `route.openshift.io/*` and `haproxy.router.openshift.io/*` annotations are honoured. WebSockets use `timeout-tunnel` (default 1 h). SSE needs `timeout`. **Gateway API** is GA since 4.19 |
| TLS | cert-manager Operator for Red Hat OpenShift | RH (channel `stable-v1`) | Community cert-manager on OKD. Default: the router's wildcard certificate |
| LoadBalancer (SMTP 25, LiveKit UDP) | **MetalLB** | RH | `IPAddressPool`, `L2Advertisement`. L2 on bare metal and vSphere (SNO, compact, production); on a public cloud, the provider's load balancer (AWS NLB), because a cloud network does not forward ARP |
| Monitoring | User workload monitoring | RH | `ServiceMonitor`, `PodMonitor`, `PrometheusRule`. Drive, Docs, Meet and Messages expose metrics |
| Logging | Logging 6 + Loki | RH | `ClusterLogForwarder`, `LokiStack` |
| Secrets | External Secrets Operator for Red Hat OpenShift | RH (GA 1.0 with 4.20) | `ExternalSecret`, `ClusterSecretStore` |
| GPU (WhisperX) | NVIDIA GPU Operator + Node Feature Discovery | Cert + RH | Wave 3 |
| LLM (Conversations, AI features) | OpenShift AI (KServe + vLLM) or external endpoint | RH (separate subscription) | The suite only consumes an OpenAI-compatible endpoint and its Secret |
| Antivirus | file-scanner chart | – | Best chart of the suite. freshclam needs egress or a mirror |

## Topology notes

- **SNO**: MetalLB L2 works on bare metal and vSphere, not on a public cloud (use the provider's load balancer, AWS NLB); ODF does not (LVM Storage for block volumes, external S3), and every
  data service runs as a single instance. Good for demos and CI, not for HA.
- **Compact 3-node**: ODF is possible (3 nodes with disks); CNPG and Valkey can run with replicas.
- **Production with infra nodes**: router, monitoring, logging and ODF go on infra nodes; apps
  and data services go on workers. Dedicated nodes with public IPs are an option for SMTP and LiveKit.

## Helm charts for Kubernetes and OpenShift

The usual patterns:

- **Auto-detect OpenShift, with an override.** Detect with `.Capabilities.APIVersions.Has "route.openshift.io/v1"`,
  but always keep an explicit override: `helm template` and GitOps renderers cannot see the cluster.
- **Bitnami's switch.** `global.compatibility.openshift.adaptSecurityContext: auto|force|disabled` strips
  `runAsUser`, `runAsGroup` and `fsGroup`.
- **A restricted securityContext that passes both PSS "restricted" and `restricted-v2`:** no fixed UID or
  fsGroup, `runAsNonRoot`, `allowPrivilegeEscalation: false`, drop ALL capabilities, `seccompProfile: RuntimeDefault`.
- **A `route.enabled` block** next to `ingress`, as Red Hat Developer Hub does.
- **Red Hat certification of a chart** goes through chart-verifier and Partner Connect. It needs
  `values.schema.json`, helm tests and certified images. Not a goal for now.

## Operator packaging (input for lsn-operator)

These facts constrain the operator design, which is decided in `lsn-operator`.

- **OLM v1 is GA since OCP 4.18, but it rejects bundles that declare dependencies**
  (`olm.package.required`, `olm.gvk.required`, constraints) and never installs missing operators.
  Single/OwnNamespace install modes are Tech Preview, and webhooks are supported from 4.21.
  - A `registry+v1` bundle with **no OLM dependency** and the AllNamespaces install mode works with both
    OLM Classic and OLM v1, and on OperatorHub.io.
- **Existing operators handle optional data services themselves, none through OLM dependencies:**
  Quay (`components: [{kind, managed}]`), AWX (`managed`/`unmanaged` Postgres), Red Hat Developer Hub
  (`enableLocalDb`), GitLab (prerequisites installed beforehand).
  - The **Quay managed-component pattern** fits the suite: detect each provider's CRDs at reconcile time,
    and report a missing one through a status condition.
- **Publication path:** OperatorHub.io and `community-operators-prod` first, at capability level II.
  Red Hat certification would mean UBI-based images and Preflight for every operand image, i.e.
  rebuilding the upstream images, so only on customer demand.
- **Operator flavour:** a Helm-based operator is capped at capability level II. A Go operator, as chosen in
  lsn-operator ADR-0002, can reach levels III to V.

## Sources

- OCP routes: <https://docs.redhat.com/en/documentation/openshift_container_platform/4.19/html/ingress_and_load_balancing/routes>
- OLM v1 (4.22): <https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/extensions/index>
- RHBK operator: <https://docs.redhat.com/en/documentation/red_hat_build_of_keycloak/26.4/html-single/operator_guide/index>
- ODF OBC: <https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.9/html/managing_hybrid_and_multicloud_resources/object-bucket-claim>
- MetalLB: <https://docs.redhat.com/en/documentation/openshift_container_platform/4.20/html/ingress_and_load_balancing/load-balancing-with-metallb>
- cert-manager: <https://docs.redhat.com/en/documentation/openshift_container_platform/4.20/html/security_and_compliance/cert-manager-operator-for-red-hat-openshift>
- ESO: <https://docs.redhat.com/en/documentation/openshift_container_platform/4.20/html/security_and_compliance/external-secrets-operator-for-red-hat-openshift>
- CloudNativePG: <https://cloudnative-pg.io/docs/1.29/installation_upgrade/>
- Quay components: <https://docs.redhat.com/en/documentation/red_hat_quay/3.14/html/deploying_the_red_hat_quay_operator_on_openshift_container_platform/operator-concepts>
- ingress-nginx retirement: <https://www.kubernetes.io/blog/2025/11/11/ingress-nginx-retirement/>
- Chart verifier: <https://github.com/redhat-certification/chart-verifier>
