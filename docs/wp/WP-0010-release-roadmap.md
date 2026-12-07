# WP-0010: Release roadmap, December 2026 to September 2027

- Status: ready
- Owner: lsn-main (Claude session, coordination)
- Created: 2026-12-07 · Updated: 2026-12-07
- Related: [ADR-0017](../adr/ADR-0017-release-cadence-and-versioning.md), [ADR-0014](../adr/ADR-0014-deployment-waves-and-mvp.md),
  [WP-0001](WP-0001-local-kind-environment.md), [WP-0003](WP-0003-openshift-platform-baseline.md),
  [WP-0004](WP-0004-docs-chart-openshift.md) to [WP-0009](WP-0009-messages-configurable-search-index.md),
  lsn-operator [WP-0001 to WP-0006](https://github.com/startxfr/lsn-operator/tree/main/docs/wp)

## Objective

One calendar ties the chart work in the forks, the operator, the CI/CD and publication chain
and the test benches (kind, OCP SNO, OCP compact, OKD). It gives the date, the content and the
gates of every release up to `v2.0.0`, and places waves W0 to W3 in it.

## Scope

- In: the release calendar, the content of each minor mapped on existing WPs, the dated
  prerequisites, the risks, and the workstream drivers.
- Out: the content of the WPs themselves, owners (they stay with each WP), and any upstream
  pull request (rule R6).

## Calendar

Operator releases, 2026–2027. Rules and gates: [ADR-0017](../adr/ADR-0017-release-cadence-and-versioning.md).

| Phase | Period | Rhythm |
|---|---|---|
| A. Foundations, operator MVP | 2026-12-07 to 2027-01-15 | 2 patches + 1 minor per week |
| B. Application MVP to v1.0 | 2027-01-18 to 2027-03-05 | 1 patch per week, 1 minor every 2 weeks |
| C. Next waves | 2027-03-08 to 2027-09-03 | 1 patch per week, 1 minor per month |

| Release | Date | Milestone | Operator | Charts and platform | Bench gate |
|---|---|---|---|---|---|
| `v0.1` | Fri 2026-12-11 | | Scaffold and API types, no reconciliation: `operator-sdk init`, `v1alpha1` `SuitePlatform` and `Suite` with CEL validation, empty controllers, Makefile, CI, kind e2e (operator WP-0001) | WP-0001 (kind) starts; WP-0003 starts, SNO lab ordered | CI, kind |
| `v0.2` | Fri 2026-12-18 | | Controllers and conditions, e2e on kind, multi-arch image on `quay.io/startx-lsn`, automated release (tag, build, push, changelog); operator WP-0001 done | | CI, kind |
| `v0.3` | Wed 2026-12-23 | | Chart engine, suite release (OCI, calendar version), render and server-side apply (operator WP-0002) | Docs chart from `lsn-docs` `devel` on kind (WP-0004) | CI, kind |
| `v0.4` | Wed 2026-12-30 | | Infrastructure components: CNPG, Valkey, S3 (operator WP-0003) | SNO lab up, baseline on SNO (WP-0003) | CI, kind, **SNO** |
| `v0.5` | Fri 2027-01-08 | | Identity: Keycloak, realms, clients (operator WP-0004) | Realm template (WP-0007); Docs on SNO | CI, kind, SNO |
| `v0.6` | Fri 2027-01-15 | **W0 done**, operator MVP | OpenSearch, MetalLB, monitoring components | Drive chart (WP-0005) | CI, kind, SNO |
| `v0.7` | Fri 2027-01-29 | | Wave 1 app resources (operator WP-0005) | Messages chart and search index (WP-0006, WP-0009) | CI, kind, SNO |
| `v0.8` | Fri 2027-02-12 | | file-scanner, Messages inbound through MetalLB | MVP integration (WP-0008); compact cluster and OKD ready by 2027-02-15 | CI, kind, SNO |
| `v1.0.0-rc.1` | Fri 2027-02-26 | | API `v1beta1` and conversion, OLM bundle and catalog (operator WP-0006) | | CI, kind, SNO, compact, OKD |
| `v1.0.0` | Fri 2027-03-05 | **W1 done** | Published in the catalog (`stable`), level II | | all |
| `v1.1` | Fri 2027-04-02 | W2 starts | People and Keycloak claims | | all |
| `v1.2` | Fri 2027-05-07 | | menshen and find on OpenShift | | all |
| `v1.3` | Fri 2027-06-04 | **W2 done** | Meet and LiveKit | | all |
| `v1.4` | Fri 2027-07-02 | W3 starts | Conversations, Dictaphone | | all |
| `v1.5` | Fri 2027-08-06 | | Collabora (dedicated SCC), ClamAV for Messages | | all |
| `v2.0.0` | Fri 2027-09-03 | **W3 done** | API `v1` | | all |

Patches carry fixes and small changes between minors. Channels are `alpha` up to `v0.x`, then `stable`.

## Tasks

Prerequisites for the user, before `v0.1`:

- [ ] By 2026-12-10: create a `quay.io/startx-lsn` robot account that can push the operator image,
      the bundle and the catalog, and store it as a GitHub secret on `startxfr/lsn-operator`.
- [ ] By 2026-12-10: give the go-ahead to start the operator scaffold.
- [ ] First half of December: provision the AWS account and the SNO lab
      ([WP-0003](WP-0003-openshift-platform-baseline.md)), so that `v0.4` can pass its SNO gate.
- [ ] By 2026-12-16: assign the "charts and identity" workstream (WP-0004 to WP-0009), since
      `v0.3` (2026-12-23) already needs the Docs chart from `lsn-docs` `devel` (WP-0004).

Roadmap tasks:

- [ ] Create the GitHub milestones `W0` to `W3` and the release milestones, and attach the WPs.
- [ ] Publish the compatibility matrix (operator minor, suite release, chart versions) with each minor.
- [ ] Compact cluster and OKD 4.22 ready by 2027-02-15 (gate of `v1.0.0-rc.1`).
- [ ] Decide the `v1alpha1` to `v1beta1` conversion (no-op or webhook) in an lsn-operator ADR, before `v1.0.0-rc.1`.
- [ ] ADR on Meet/LiveKit exposure (MetalLB vs `hostnetwork-v2`), accepted before wave 2 starts,
      target 2027-03-19, before `v1.1`.
- [ ] After `v1.0.0`: decide, topic by topic, which chart changes go upstream (rule R6).
- [ ] After `v1.0.0`: the user opens the `community-operators-prod` pull request by hand.
- [ ] Review the calendar at `v0.6` (2027-01-15) and at `v1.0.0`; record changes in this WP.

## Workstreams

Who drives each one. Owners of the WPs are set in the WPs, not here.

| Workstream | WPs | Driven by |
|---|---|---|
| Coordination, final say | all | lsn-main |
| Kind bench, OpenShift baseline | WP-0001, WP-0003 | lsn-assist |
| Operator, CI/CD, publication | operator WP-0001 to WP-0006 | lsn-operator |
| Charts and identity in the forks | WP-0004 to WP-0009 | to be assigned |

## Done criteria

- `v1.0.0` is released on 2027-03-05, within a week, with all its gates passed.
- Every release in the table has its date, its gates and its milestone recorded in GitHub.
- The calendar in this WP matches the releases actually cut.

## Upstream contribution

None in this WP. Chart changes go upstream only after `v1.0.0`, by team decision (rule R6),
and the pull requests are opened by hand (rule R5).

## Risks

- The operator MVP has about five weeks, two of them holidays. `v0.3` and `v0.4` can slip by
  a week around Christmas and New Year. This is accepted.
- The SNO lab is needed from `v0.4`. If it is late, minors from `v0.4` wait for their gate.
- The compact cluster and OKD are needed by 2027-02-15. If they are late, `v1.0.0` moves.
- The ADR on LiveKit exposure must be accepted before `v1.1`, or wave 2 starts late.
- The `v1beta1` conversion may need a webhook, which the bundle does not have yet.
- The `community-operators-prod` review is external and its delay is not under our control.

## Notes

- Waves are milestones, not OLM channels (see [ADR-0017](../adr/ADR-0017-release-cadence-and-versioning.md)).
- The content of the minors is a plan. Adjust it in this WP as the work shows what fits.
