# ADR-0009: OpenShift target platforms

- Status: accepted
- Date: 2026-12-07
- Deciders: STARTX La Suite numérique team
- Related: [OpenShift readiness analysis](../analysis/openshift-readiness/README.md),
  [ADR-0006](ADR-0006-local-kind-test-environment.md), [ADR-0007](ADR-0007-lsn-operator.md),
  [WP-0003](../wp/WP-0003-openshift-platform-baseline.md)

## Context and problem

We want to deploy the suite on OpenShift through an operator published in an OLM catalog.
The charts, the infrastructure choices and the tests all depend on which OpenShift
versions and topologies we support. Upstream targets plain Kubernetes with ingress-nginx,
and ANCT deploys with Ansible and Podman.

## Considered options

1. OCP 4.18+ on any infrastructure.
2. OCP 4.16+ on premises with ODF.
3. **OCP and OKD 4.22, in three topologies: SNO, compact 3-node, and production with infra nodes.**

## Decision

Chosen option 3.

- **Versions**: OpenShift Container Platform 4.22 and OKD 4.22. Older versions are not tested.
- **Topologies**:
  - **SNO**: demos, CI, small tenants. No HA. No ODF, so S3 is external.
  - **Compact 3-node**: control plane and workers on the same three nodes. ODF is optional.
  - **Production**: dedicated infra nodes (router, monitoring, logging, ODF) and worker nodes.
    Nodes with public IPs are optional (SMTP, LiveKit).
- **Security baseline**:
  - Wave 1 workloads run under the default `restricted-v2` SCC, with **no custom SCC**.
  - Any exception (WOPI editors, LiveKit host network, ClamAV) needs its own ADR.
- **Kubernetes**: kind ([ADR-0006](ADR-0006-local-kind-test-environment.md)) stays supported and
  is the reference for upstream contributions. OpenShift support must never break plain
  Kubernetes.

## Consequences

- Good: one recent baseline, with Gateway API, OLM v1 and the Red Hat ESO operator available.
- Good: SNO keeps the test cluster cheap.
- Bad: OKD has no Red Hat operators, so every Red Hat building block needs a community equivalent
  ([ADR-0010](ADR-0010-infrastructure-providers.md)).
- Follow-up: [WP-0003](../wp/WP-0003-openshift-platform-baseline.md) builds the SNO baseline, [WP-0012](../wp/WP-0012-openshift-baseline-compact-okd.md) the compact and OKD ones.
