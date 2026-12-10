# ADR-0024: `lsn-socle`, the infrastructure layer under the suite

- Status: accepted
- Date: 2026-12-10
- Amended: 2026-12-10, the list of targets follows the [`lsn-socle` README](https://github.com/startxfr/lsn-socle#targets), which keeps the decisions of its own scope (lsn-main)
- Deciders: STARTX La Suite numérique team (user decisions of 2026-12-10)
- Related: [ADR-0007](ADR-0007-lsn-operator.md), [ADR-0009](ADR-0009-openshift-target-platforms.md),
  [ADR-0010](ADR-0010-infrastructure-providers.md), [ADR-0016](ADR-0016-devel-branch-in-startx-repositories.md),
  [WP-0003](../wp/WP-0003-openshift-platform-baseline.md), [WP-0012](../wp/WP-0012-openshift-baseline-compact-okd.md),
  [`startxfr/lsn-socle`](https://github.com/startxfr/lsn-socle)

## Context and problem

`lsn-operator` deploys La Suite numérique on a cluster that already exists and already has its
prerequisites: cert-manager, CloudNativePG, the OpenSearch operator, the SCC `lsn-opensearch`, a
Keycloak operator and a default StorageClass. Today these clusters are built by hand, and the
prerequisites are scripts and runbooks in this repository (`environments/openshift`, WP-0003, WP-0012).
Nothing provisions the cluster itself, and every customer target (a cloud, a managed service, bare
metal) is a new manual procedure.

## Decision

STARTX creates [`startxfr/lsn-socle`](https://github.com/startxfr/lsn-socle) ("socle" is French for
base): a STARTX repository, not a fork, that provisions the infrastructure layer of the suite.

- **Scope:** a cluster ready for `lsn-operator`, meaning the cluster and the suite prerequisites. The
  suite itself stays the job of `lsn-operator`.
- **Targets:**
  - OpenShift managed by a cloud provider: ROSA (AWS), ARO (Azure);
  - Kubernetes managed by a cloud provider: EKS, AKS, GKE, Scaleway Kapsule, OVHcloud Managed
    Kubernetes, and Hetzner only if a managed offer exists (to check);
  - OpenShift on bare metal instances of a cloud (AWS, Azure, GCP, Scaleway Elastic Metal, OVHcloud bare metal,
    Hetzner dedicated servers);
  - OpenShift on premises, through the OpenShift installers: Agent-based Installer (ABI), IPI on
    bare metal, and UPI when needed.
  - **No self-managed Kubernetes on premises:** Kubernetes only as a managed service of a cloud
    provider. On premises it is OpenShift (or OKD).
- **Tools:** OpenTofu for the cloud resources and the managed services, Ansible for the OpenShift
  installers and the post-install steps. The modules stay compatible with Terraform where it costs
  nothing, but OpenTofu is the reference (its MPL licence suits a community project).
- **Order:** AWS first: OpenShift IPI (the SNO of the lab), ROSA, then the OKD single node and the
  compact cluster of WP-0012 (`v0.12`), then EKS, then the other clouds.
- **Governance:** like `lsn-operator` ([ADR-0016](ADR-0016-devel-branch-in-startx-repositories.md)):
  - listed in `repos.tsv`, with `main` and `devel`, direct commits on `devel` (ADR-0019);
  - its own ADRs and WPs ([rule R7](../rules.md#r7-adrs-and-work-packages-live-here-by-default)); this
    ADR only records that the project exists and where its decisions are;
  - Conventional Commits, English, MIT licence, community project.

## Consequences

- Good: a customer cluster becomes a reviewed, repeatable step, tested like the operator.
- Good: the OpenShift baseline of this repository (`environments/openshift`, WP-0003, WP-0012) gets a
  long-term home; it moves to `lsn-socle` step by step, by a decision recorded there.
- Bad: one more repository to keep in step with the operator's prerequisites; the operator's
  `compatibility.md` stays the reference of what a cluster must provide.
- Follow-up: `lsn-socle` writes its first ADRs (layout, state backend, secret handling) and WP-0001;
  its README states the scope above. Done 2026-12-10: lsn-socle [ADR-0001 to ADR-0005](https://github.com/startxfr/lsn-socle/blob/main/docs/adr) (the
  repository is the Ansible collection `startx.lasuite_socle`, OpenTofu state on S3, secrets in local
  files and a person runs every cloud call, the baseline moves block by block) and WP-0001, WP-0002. The review of its documentation, with the fixes and additions that followed,
  is [lsn-socle-docs-audit](../analysis/lsn-socle-docs-audit.md).
