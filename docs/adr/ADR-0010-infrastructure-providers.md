# ADR-0010: Infrastructure providers on OpenShift

- Status: accepted
- Date: 2026-12-07
- Deciders: STARTX La Suite numérique team
- Related: [platform building blocks](../analysis/openshift-readiness/platform-building-blocks.md),
  [ADR-0009](ADR-0009-openshift-target-platforms.md), [WP-0003](../wp/WP-0003-openshift-platform-baseline.md)

## Context and problem

Every product of the suite needs PostgreSQL, Redis, S3 and an OIDC provider. Some also need
OpenSearch, TLS, a LoadBalancer and monitoring. On OpenShift, each of these can come from a
Red Hat operator, a certified partner operator, a community operator, or from the customer.
Support level, licensing and availability on OKD and SNO all differ.

## Considered options

1. Red Hat first, then certified, then community, with "bring your own" always available.
2. Red Hat-supported only.
3. Bring your own only: the suite deploys apps and nothing else.

## Decision

Chosen option 1. Every component can be **managed** (deployed through the listed provider) or
**external** (the customer gives connection details in a Secret).

| Need | Managed provider (OCP) | OKD | External |
|---|---|---|---|
| PostgreSQL | CloudNativePG (community, certified EDB build) | same | any PostgreSQL ≥ 15 |
| Redis / Valkey | Valkey deployed by the suite (no Red Hat operator exists) | same | any Redis 7 / Valkey |
| OIDC | Red Hat build of Keycloak operator, standard image ([ADR-0011](ADR-0011-identity-federation-keycloak-broker.md)); its database is a CNPG cluster made by the operator, an existing CNPG cluster, or an external PostgreSQL | Keycloak community operator, same database modes | a customer Keycloak, administered by the operator (Admin API) or connection only (realm and clients made by the customer); any other OIDC provider, with reduced features |
| S3 | ODF `ObjectBucketClaim`, when the API exists | Rook/Ceph OBC | **any S3. This is the default on SNO and without ODF** |
| OpenSearch | opensearch-k8s-operator (community) | same | any OpenSearch 2.x |
| TLS | cert-manager Operator for Red Hat OpenShift, or the router certificate | community cert-manager | – |
| LoadBalancer | MetalLB (Red Hat) on bare metal, vSphere and other on-premises installs. The cloud provider's LB (AWS NLB, …) on cloud installs, where MetalLB L2 cannot work | community MetalLB | external TCP/UDP LB |
| Monitoring | user workload monitoring (`ServiceMonitor`) | same | – |
| Secrets | External Secrets Operator for Red Hat OpenShift (optional) | community ESO | – |

- **Identity cases** (decided 2026-12-08, lsn-operator ADR-0014): three database modes for the managed Keycloak and
  two levels for an external Keycloak. Each case is documented in the lsn-operator identity guide.
- **No embedded S3 engine in production.** MinIO community was archived in April 2026; Garage and
  RustFS stay development tools.
- The operator design decides how these providers are detected and wired (a "managed component"
  model in the style of Quay is the suggested input). It does **not** declare OLM dependencies,
  because OLM v1 refuses them. That design belongs in `lsn-operator`.

## Consequences

- Good: supported building blocks when the customer has them, and a fallback everywhere else.
- Bad: Redis/Valkey and OpenSearch have no Red Hat support; STARTX carries that support.
- Bad: SNO and clusters without ODF need an external S3 reachable from browsers.
- Follow-up: [WP-0003](../wp/WP-0003-openshift-platform-baseline.md); operator design in `lsn-operator`.
