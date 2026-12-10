# ADR-0014: Deployment waves and MVP scope

- Status: accepted
- Date: 2026-12-07
- Deciders: STARTX La Suite numérique team
- Related: [OpenShift readiness analysis](../analysis/openshift-readiness/README.md#deployment-waves),
  [other repositories](../analysis/openshift-readiness/other-repos.md), [WP-0003](../wp/WP-0003-openshift-platform-baseline.md)
  to [WP-0008](../wp/WP-0008-mvp-integration-openshift.md)

## Context and problem

The suite has about twenty deployable components. Their maturity, popularity and OpenShift
effort vary widely. We need an order of delivery and a minimal viable product on OpenShift.
The team asked for at least Docs, Drive and Messages in the MVP.

## Considered options

Several placements for Meet:

- W1, in the MVP;
- W2;
- W3.

The other placements follow from maturity, the upstream production status and the blockers
found in the analysis.

## Decision

Classification criteria, in order:

1. In production upstream (DINUM or ANCT).
2. Popularity (stars, number of users).
3. Helm maturity.
4. OpenShift effort: values, template, image or architectural changes.
5. Dependencies on other waves.

| Wave | Content |
|---|---|
| **W0 platform** | CNPG, Valkey, RHBK, S3 (OBC or external), OpenSearch, cert-manager, MetalLB, user workload monitoring |
| **W1 MVP** | docs, drive, messages, file-scanner |
| **W2** | people; menshen + find; meet + LiveKit |
| **W3** | conversations, dictaphone, meet-whisperx (GPU), transfers, projects, calendars, contacts, Collabora (WOPI), ClamAV for Messages |
| **W4 watch only** | hub, accounts, calc, livekit-sip, roomkit-visio, meet-kyutai-moshi-stt |
| on demand | drive-migrator |

MVP choices:

- **Drive**: storage, sharing and previews. **No WOPI editors.** Collabora needs a custom SCC,
  so it is W3.
- **Messages, inbound**: pymta behind a **MetalLB L2** LoadBalancer Service, port 25 → 2525,
  with `externalTrafficPolicy: Local`.
- **Messages, outbound**: **relay mode** to a smarthost. Direct delivery waits for an upstream
  EHLO setting and an egress IP design.
- **Messages, filtering**: **stock rspamd + Valkey + unbound, no antivirus**. ClamAV/exav comes
  in W3.
- **Antivirus for Docs and Drive**: file-scanner, with its UIDs nulled through values.
- **Search**: the built-in search of each app. find comes in W2.

Meet goes in W2. It is popular and in production at DINUM. Its blocker is LiveKit UDP
exposure, which reuses the MetalLB setup from W1. Its exposure option needs its own ADR before
W2 starts.

## Consequences

- Good: the MVP has no SCC exception, needs no GPU or LLM, and every W1 change is a chart
  change that can go upstream.
- Bad: the MVP has no office editing, no cross-app search, no video and no mail antivirus.
- The operator capability levels follow these waves (lsn-operator ADR-0009): I basic install
  in W1 (automates the install of [WP-0008](../wp/WP-0008-mvp-integration-openshift.md)),
  II seamless upgrades and first community catalog publication by the end of W1 (the publication is not a `v1.0` criterion: its review is external and starts after `v1.0.0`, [ADR-0017](ADR-0017-release-cadence-and-versioning.md) prevails), III full
  lifecycle (backup and restore, day-2 changes) in W2, IV deep insights in W2–W3, V not planned.
- Follow-up: [WP-0003](../wp/WP-0003-openshift-platform-baseline.md) to
  [WP-0008](../wp/WP-0008-mvp-integration-openshift.md). W2 and later WPs are listed as planned
  in the [WP index](../wp/README.md).
