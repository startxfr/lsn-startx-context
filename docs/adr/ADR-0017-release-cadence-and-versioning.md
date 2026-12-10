# ADR-0017: Release cadence, versioning and test gates

- Status: accepted; cadence and gates superseded by [ADR-0023](ADR-0023-release-cadence-from-v0-7.md) (2026-12-10)
- Date: 2026-12-07
- Deciders: STARTX La Suite numérique team
- Related: [WP-0010](../wp/WP-0010-release-roadmap.md), [ADR-0014](ADR-0014-deployment-waves-and-mvp.md),
  [ADR-0009](ADR-0009-openshift-target-platforms.md), [ADR-0015](ADR-0015-startx-artifact-registry.md),
  lsn-operator [ADR-0006](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0006-charts-suite-releases-render-and-apply.md)
  and [ADR-0009](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0009-olm-distribution-and-capability-roadmap.md)

## Context and problem

Three things ship from this project: the operator, the suite releases it deploys, and the
charts of the `lsn-*` forks. We have waves ([ADR-0014](ADR-0014-deployment-waves-and-mvp.md))
but no release rhythm, no statement of what each version number means, and no rule on which
test bench a release must pass. The first weeks need fast iteration, and the team wants a
`v1.0` in early March 2027.

## Considered options

1. Calendar-based releases of the operator; waves are roadmap milestones; independent
   version schemes per artifact; test gates that grow with the release type.
2. One minor per wave, patches in between.
3. One lockstep version for operator, suite release and charts.

## Decision

Chosen option 1. Option 2 gives almost no minor in the first month, and option 3 forces an
operator release for every chart fix.

> Superseded on 2026-12-10 by [ADR-0023](ADR-0023-release-cadence-from-v0-7.md): the cadence below
> (and the major every 6 months) no longer applies. Kept as the history of the decision.

**Cadence of the operator** (releases are cut on Fridays unless the roadmap says otherwise):

| Period | Patches | Minors |
|---|---|---|
| 2026-12-07 to 2027-01-15 | 2 per week | 1 per week (`v0.1` to `v0.6`) |
| 2027-01-18 to 2027-03-05 | 1 per week | 1 every 2 weeks, then `v1.0.0-rc.1` and `v1.0.0` |
| From 2027-03-08 | 1 per week | 1 per month |
| Majors | | every 6 months: `v1.0.0` on 2027-03-05, `v2.0.0` on 2027-09-03 |

A release is cut only if its gates pass. A missed gate moves the release, not the gate.

**Versioning.** Each artifact keeps its own scheme, and a compatibility matrix links them:

- Operator: SemVer. OLM channel `candidate-v0` for `0.x`, then `stable-v1` from `v1.0.0` (opm semver template)
  (lsn-operator ADR-0009). It is not redefined here.
- Suite release: calendar versioning such as `2027.1.0`, an OCI manifest that names the
  minimum operator version and the releases it upgrades from (lsn-operator ADR-0006).
- Fork charts: SemVer, published from the `devel` branch of each fork
  ([ADR-0015](ADR-0015-startx-artifact-registry.md)). The version is the upstream chart
  version with a `-startx.N` pre-release suffix (e.g. `4.2.0-startx.3`), so that a fork
  chart is never mistaken for the upstream release with the same number. The suite release
  pins each chart by exact version and digest, so the pre-release ordering does not affect
  the operator. When upstream ships a pre-release, the suffix is appended with a dot
  (`4.2.0-rc.1.startx.1`). `4.2.0-startx.N` sorts before upstream `4.2.0`, which is harmless
  because fork charts live in their own repository (`oci://quay.io/startx_lsn/charts`) and
  must never be mixed with upstream charts in one Helm repository.
- Compatibility matrix: which operator minor supports which suite release and chart
  versions. It is updated at every operator minor and published with the release notes.

**Waves are milestones, not channels.** W0 to W3 ([ADR-0014](ADR-0014-deployment-waves-and-mvp.md))
are GitHub milestones and sections of the release notes. A wave closes when its WPs are done;
it can span several minors. They are not OLM channels: a channel per wave would force every
customer to change its Subscription at each wave.

> Superseded on 2026-12-10 by [ADR-0023](ADR-0023-release-cadence-from-v0-7.md): the gates below
> are replaced by the table of that ADR. The benches stay.

**Test gates.** Benches: kind (WP-0001), OCP 4.22 SNO (WP-0003), OCP 4.22 compact 3-node,
OKD 4.22.

| Release | Must pass |
|---|---|
| Patch | CI (lint, unit tests, build) and the e2e test on kind |
| Minor `v0.1` to `v0.3` | CI and kind only: the SNO lab does not exist yet |
| Minor from `v0.4` (2026-12-30) | CI, kind, install from the STARTX catalog on OCP 4.22 SNO, and upgrade from the previous minor |
| `v1.0.0-rc.1`, `v1.0.0`, majors | all of the above, plus the compact cluster and OKD 4.22 |

**Meaning of `v1.0`.** The platform (W0) and the MVP (W1: Docs, Drive, Messages, file-scanner)
install and run on OCP SNO and on a compact cluster, are tested on OKD, and the operator is
published in the STARTX catalog (`quay.io/startx_lsn/lsn-operator-catalog`, channel `stable-v1`)
at capability level II (lsn-operator ADR-0009). The listing in the community catalogs is not a
`v1.0` criterion: its review is external and starts only after `v1.0.0`. The OLM bundle and
catalog are released with every minor from `v0.2`. The API moves from `v1alpha1` to `v1beta1`.
`v1` of the API is planned for the next major, after field feedback.

**Charts and upstream.** Until `v1.0`, the operator consumes charts from the `devel` branch
of the forks ([ADR-0012](ADR-0012-openshift-support-in-upstream-charts.md)). Pull requests
towards upstream are decided one topic at a time (rule R6) and opened by hand, after `v1.0`.
The `community-operators-prod` pull request is opened by the user, not by automation (same
principle as rule R5).

## Consequences

- Good: a fixed rhythm for the team and for customers, and a clear promise per release type.
- Good: customers keep one OLM Subscription across waves.
- Bad: weekly minors in `0.x` mean frequent, possibly breaking changes. `candidate-v0` says so.
- Bad: the plan has little margin. The December holidays and the delivery date of the SNO lab
  can move releases; this is accepted and tracked in [WP-0010](../wp/WP-0010-release-roadmap.md).
- Bad: breaking API changes must land during `0.x`. `v1beta1` keeps the `v1alpha1` schema, so
  the move needs no conversion webhook (the bundle has none, lsn-operator ADR-0009); a webhook
  is only considered for API `v1`. To be recorded in lsn-operator ADR-0011 before `v1.0.0-rc.1`.
- Follow-up: [WP-0010](../wp/WP-0010-release-roadmap.md) holds the calendar, the content of
  each minor and the tasks.
