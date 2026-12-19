# ADR-0028: Grist, a third-party upstream, and the fork lsn-grist-core

- Status: accepted (2026-12-19)
- Date: 2026-12-14
- Deciders: STARTX La Suite numérique team; key points decided by the user on 2026-12-14 (an app of La Suite, a
  fork of it, the edition model, the topology); lsn-main and lsn-security review the guardrail change
- Related: [ADR-0002](ADR-0002-upstream-scope-and-fork-model.md), [ADR-0008](ADR-0008-devel-integration-branch.md),
  [ADR-0015](ADR-0015-startx-artifact-registry.md), [ADR-0018](ADR-0018-secret-scanning-pre-commit-hook.md),
  [WP-0014](../wp/WP-0014-lsn-grist-fork-chart-and-image.md), lsn-operator
  [ADR-0031](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0031-grist-as-an-app-of-the-suite.md)

## Context and problem

Grist (a spreadsheet and database, `gristlabs/grist-core`, Apache-2.0) is one of the apps of La Suite numérique,
and the user wants it in the operator. Unlike Docs, Drive or Messages it is not in `suitenumerique` or
`suiteterritoriale`: its upstream is a company repository. [ADR-0002](ADR-0002-upstream-scope-and-fork-model.md)
and rule R2 allow forks of the two organisations only, `lsn-fork.sh` refuses any other owner, and the guard hook
protects only those two names. No Helm chart of Grist is published by the project, and none was found for La Suite.
We must decide whether a third-party repository may be an upstream, what a fork of it carries, and what we may
redistribute (the project ships a second image with extensions under a non-free licence).

## Considered options

1. No fork: use the upstream image by digest and a chart that lives in lsn-operator.
2. A fork `startxfr/lsn-grist-core` of `gristlabs/grist-core`, with the same rules as the other forks.
3. Reuse an image or chart published by the French state, if it exists.

## Decision

Chosen option 2 (user, 2026-12-14), named `startxfr/lsn-grist-core` (the user chose that name over `lsn-grist` on 2026-12-14: `lsn-fork.sh` names a fork `lsn-` plus the name of the upstream repository, as for every other fork): `startxfr/lsn-grist-core`, a fork of `gristlabs/grist-core` with `main` (exchanges
with upstream) and `devel` (working branch), as [ADR-0008](ADR-0008-devel-integration-branch.md) and
[ADR-0019](ADR-0019-devel-single-working-branch.md) describe. No state chart or image was found.

- **Upstream list.** `gristlabs` is added to the upstream organisations (`LSN_UPSTREAM_ORGS` of `lib.sh`, and the
  organisation pattern of the guard hook). Every rule that protects `suitenumerique/*` and `suiteterritoriale/*`
  then protects `gristlabs/*`: no commit, push, branch, pull request, issue or comment from automation. Pull
  requests are opened by hand from `main`, after a team decision (R5, R6). `lsn-fork.sh` accepts the new owner.
- **What the fork carries.** The Helm chart of the app (the project publishes none), the workflow that publishes
  it, and the mirror or build of the image, under `quay.io/startx_lsn` by digest ([ADR-0015](ADR-0015-startx-artifact-registry.md)),
  with the rule of [build-map-images-and-charts](../analysis/build-map-images-and-charts.md). Patches to the code
  are allowed and go to upstream when the team decides.
- **Licence.** `grist-core` is Apache-2.0 and is mirrored or built by STARTX (the community image, `grist-oss`).
  The image of the full edition holds extensions under a non-free licence: STARTX does not mirror it. A user who
  wants the full edition names the image and its digest in the resource, and provides the activation key
  as a Secret. The question of the licence of that use for the customers of STARTX is open and owned by the user, who raises it with lsn-main separately.
  Decision of the user, 2026-12-19: the field `edition: full` stays in the API of the operator and the controller REFUSES it, with a condition that
  names the reason only, until the user tells lsn-main that the licence of that use is confirmed with Grist Labs. The user did not rule on the licence itself.
- **Guardrails.** Adding the organisation is a change of the guardrails: it is a commit of its own, read by
  lsn-security before any push (rule R11), with a test.
- **Rules text.** `docs/rules.md` and the summary in the workspace instructions name the organisations (`suitenumerique`, `suiteterritoriale` and `gristlabs`). lsn-main
  updates them once this ADR is accepted.

## Consequences

- Good: Grist is built, charted and pinned like the other apps, with a fork to carry fixes (OpenShift, chart).
- Good: the same guardrails protect the new upstream; nothing changes for the existing forks.
- Bad: one more fork to keep in sync (`lsn-sync`), and a project with a release rhythm of its own.
- Bad: the full edition cannot be mirrored: its users pull from Docker Hub, unless the licence allows more.
- Follow-up: [WP-0014](../wp/WP-0014-lsn-grist-fork-chart-and-image.md) (guardrail change, fork, chart, image),
  lsn-operator ADR-0031 and WP-0014 (the app in the operator; the ADR-0028 of lsn-operator is the access model, not this one).
