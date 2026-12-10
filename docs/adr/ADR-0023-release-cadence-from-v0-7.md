# ADR-0023: Release cadence and gates from v0.7

- Status: accepted
- Date: 2026-12-10
- Deciders: STARTX La Suite numérique team (user decisions of 2026-12-10)
- Related: [ADR-0017](ADR-0017-release-cadence-and-versioning.md) (partly superseded),
  [WP-0010](../wp/WP-0010-release-roadmap.md), [ADR-0014](ADR-0014-deployment-waves-and-mvp.md),
  lsn-operator [ADR-0009](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0009-olm-distribution-and-capability-roadmap.md)
  and [ADR-0011](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0011-api-versioning-and-conversion.md)

## Context and problem

[ADR-0017](ADR-0017-release-cadence-and-versioning.md) fixed a cadence by period (weekly minors, then
every two weeks, then monthly), patches twice a week, and a major every 6 months. Three facts
changed on 2026-12-10:

- `v0.6.0` was released five weeks early, so the early part of the calendar is obsolete.
- `v0.8` and `v0.9` held too many topics. The team wants more `0.y` minors, each smaller.
- The team wants evolutions of existing apps to ship as patches, and `v1.0` in March 2027.

The rule "a major every 6 months" also has no reason to exist: a major is only needed for an
incompatible API change.

## Considered options

1. Keep ADR-0017 as it is, and move the dates in WP-0010.
2. Amend ADR-0017 in place.
3. A new ADR for cadence and gates, ADR-0017 keeping the rest (versioning schemes, waves, meaning of
   `v1.0`, charts and upstream).

## Decision

Chosen option 3: the history of the decision stays readable, and ADR-0017 keeps what is still true.

**What a release is.**

- **Minor** (`0.y`, `1.y`): a new app managed by the operator, a new kind or API field, a new platform
  capability (ProConnect, backups, LoadBalancer, ...), or a change that needs a user action at upgrade.
- **Patch** (`0.y.x`, `1.y.z`): fixes, a new suite release, chart or image bumps, evolutions of existing
  apps without an API change. A patch never changes the API, never needs a user action and never has a
  release candidate.
- **Major**: no date. `v2.0.0` only for an incompatible API change (API `v1`, with lsn-operator ADR-0011).
  An ADR decides each one. The rule "a major every 6 months" of ADR-0017 is dropped.

**Rhythm.**

| Line | Minors | Patches |
|---|---|---|
| `v0` | one every 2 weeks, on Friday | on demand, no calendar |
| `v1` | one `v1.y` every 3 months | on demand |

Dates are targets. A release may ship early when its gates pass. A missed gate moves the release, not the
gate (kept from ADR-0017). The calendar is reviewed at each minor and the review is recorded in
[WP-0010](../wp/WP-0010-release-roadmap.md).

**Release candidates.** Each minor goes through `-rc.N` with the SNO gate, then the final release.

**Gates.**

| Release | Must pass |
|---|---|
| Patch | CI, the e2e test on kind, the OLM upgrade job in CI, then the OLM upgrade on the SNO |
| Minor | the same, plus the install or the upgrade from the previous release on the SNO |
| `v1.0.0-rc.1`, `v1.0.0` and every `v1.y` | all of the above, plus the compact cluster and OKD |

**Suite releases** stay independent of the operator versions (ADR-0017, unchanged): `minOperatorVersion` and
the compatibility matrix make the link.

## Consequences

- Good: smaller minors, easier to gate and to roll back; evolutions of existing apps do not wait for a minor.
- Good: no date is promised for a major that may never be needed.
- Bad: a minor every 2 weeks leaves little margin; the review at each minor is the answer, and the gates do
  not move.
- Bad: the rule "a patch never needs a user action" must be checked at each patch; a change that breaks it
  becomes a minor.
- Follow-up: [WP-0010](../wp/WP-0010-release-roadmap.md) holds the new calendar and the tasks; the sections
  "Cadence of the operator" and "Test gates" of ADR-0017 point here.
