# ADR-0020: OpenSearch runs on OpenShift with a dedicated SCC pinned to UID 1000

- Status: accepted
- Date: 2026-12-08
- Deciders: STARTX La Suite numérique team (user decision of 2026-12-08)
- Related: [ADR-0010](ADR-0010-infrastructure-providers.md),
  [WP-0003](../wp/WP-0003-openshift-platform-baseline.md), lsn-operator (OpenSearch provider)

## Context and problem

Messages needs OpenSearch. ADR-0010 chose the community opensearch-k8s-operator with the official image
`opensearchproject/opensearch`. On the SNO baseline (OpenShift 4.22.24) that image cannot run under the
default `restricted-v2` SCC:

- `/usr/share/opensearch` is `drwx------`, owned by `1000:1000`. Only UID 1000 can enter it.
- `restricted-v2` assigns a random UID from the namespace range, so the entrypoint fails with
  `Permission denied`.

The operator's `chown` init container runs as root, and `restricted-v2` refuses it too. The baseline already
removes that init container with `SKIP_INIT_CONTAINER=true` on the operator.

## Considered options

1. A dedicated SCC, bound only to the ServiceAccount of each OpenSearch cluster, that pins UID and fsGroup
   to 1000.
2. A STARTX image rebuilt with group-0 permissions (`g=u`), published on `quay.io/startx_lsn`, which runs
   under `restricted-v2`.
3. The built-in `nonroot-v2` SCC on a dedicated ServiceAccount.
4. `anyuid`. Rejected: it allows root.

## Decision

Chosen option 1.

- **The SCC.** `lsn-opensearch` grants nothing else:
  - `runAsUser` and `fsGroup` are `MustRunAs` 1000, and `runAsNonRoot` is set.
  - No privilege and no privilege escalation.
  - No host network, host ports, host PID, host IPC or host paths.
  - All capabilities are dropped.
  - seccomp is `RuntimeDefault`.
  - The volumes are limited to what the pods use (`configMap`, `secret`, `emptyDir`, `projected`,
    `persistentVolumeClaim`, `downwardAPI`).
- **The cluster spec.** The pods set `runAsUser`, `runAsGroup` and `fsGroup` to 1000 in their pod security
  context (`general.podSecurityContext`).
- **Ownership.** The SCC is cluster-scoped. It is part of the OpenSearch baseline, like the operator, not of
  a platform.
- **Binding.** The baseline grants the SCC, per platform namespace, like the per-namespace RHBK
  Subscription. It pre-creates:
  - a ServiceAccount with a fixed name, `opensearch`;
  - a Role with `use` on `securitycontextconstraints/lsn-opensearch`;
  - a RoleBinding of that Role to that ServiceAccount only, never to a group or a whole namespace.

  The OpenSearch clusters that lsn-operator creates use that ServiceAccount (`general.serviceAccount`).
- **lsn-operator** creates no SCC, Role or RoleBinding, and holds no `use` right on SCCs. Where an
  OpenSearch cluster is needed and the SCC or the ServiceAccount binding is missing, it reports
  `ProviderMissing`.

## Consequences

- Good: the official image works unchanged, and STARTX maintains no image.
- Good: the SCC is narrower than `nonroot-v2` (one UID) and far narrower than `anyuid`.
- Bad: customers must accept a custom cluster-scoped SCC. It goes into the installation documentation and
  the security review material.
- Bad: if upstream changes the image's UID, the SCC must follow.
- Follow-up: revisit option 2 before `v1.0.0` (ADR-0017) if customers refuse custom SCCs.
