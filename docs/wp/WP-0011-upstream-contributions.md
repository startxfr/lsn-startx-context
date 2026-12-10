# WP-0011: Upstream contributions of the chart work

- Status: draft (work starts after `v1.0.0`, 2027-03-26)
- Owner: Christophe Larue; coordinated by lsn-main
- Created: 2026-12-08 · Updated: 2026-12-08
- Related: [WP-0004](WP-0004-docs-chart-openshift.md) (Docs, its upstream split analysis),
  [WP-0005](WP-0005-drive-chart-openshift.md) (Drive), [WP-0006](WP-0006-messages-helm-chart.md) (Messages),
  [WP-0010](WP-0010-release-roadmap.md), [ADR-0012](../adr/ADR-0012-openshift-support-in-upstream-charts.md),
  [ADR-0013](../adr/ADR-0013-media-auth-proxy.md), rules R1, R5 and R6 of [rules.md](../rules.md)

## Objective

The chart changes made in the STARTX forks for OpenShift and the operator are proposed upstream, in
upstream-sized pull requests that follow each project's `CONTRIBUTING.md`, after a team decision recorded here.
When they are merged, the kind environment and lsn-operator go back to the upstream charts.

## Scope

- In: the Docs chart (first, analysis done in WP-0004), then Drive and Messages when their WPs are done; the
  issue that opens the discussion upstream; the branching model for upstream pull requests.
- Out: STARTX-only work, never proposed: the `startx-chart-oci.yml` workflows, the kind environment, the
  OpenShift test beds, the `devel` branches.

## Tasks

- [ ] Decide the open points below (team decision, recorded here), before the first pull request.
- [ ] If the branching changes rule R3 or R5, write the ADR.
- [ ] A person opens the upstream issue (EPIC) for Docs and contacts the product manager. No automation (rule R1).
- [ ] Docs: re-author the pull requests from `upstream/main`, in the order of the WP-0004 analysis; the user opens
      each one by hand (rule R5).
- [ ] Drive and Messages: same analysis when WP-0005 and WP-0006 are done.
- [ ] After the merges: move the kind environment and the lsn-operator suite releases back to the upstream charts.

## Open points (to decide after `v1.0.0`)

1. **Branching.** Rule R3/R5 starts pull requests from the fork's `main`, which `lsn-promote` fast-forwards from
   `devel` and which therefore carries every STARTX commit. Leading option (lsn-assist, 2026-12-08): one topic
   branch per pull request on the fork, created from `upstream/main`, named `upstream/<topic>` and kept off `devel`;
   `main` stays a mirror of upstream.
2. **Appetite**: all six Docs pull requests, or only the first four, keeping the OpenShift part STARTX only (then
   carried by merge in `devel` on every upstream sync).
3. **Who** opens the issue and talks to the product manager.
4. **Test format**: shell script (today), `helm-unittest`, or `helm template` snapshots; ask upstream first.

## Done criteria

- Each accepted change is merged upstream, or the refusal is recorded here with its consequence for the forks.
- The kind environment and lsn-operator use the upstream charts wherever upstream merged the change.

## Upstream contribution

This WP is the upstream contribution. Targets: `suitenumerique/docs`, `suitenumerique/drive`,
`suiteterritoriale/messages`.

## Notes

- Docs: the full analysis (PR candidates and order, upstream requirements per pull request, what is STARTX only)
  is in [WP-0004, "Upstream split analysis"](WP-0004-docs-chart-openshift.md#upstream-split-analysis-2026-12-08).
- Messages candidates: the chart itself ([WP-0006](WP-0006-messages-helm-chart.md); an issue first, [ADR-0012](../adr/ADR-0012-openshift-support-in-upstream-charts.md)), and
  `OPENSEARCH_INDEX_PREFIX` ([WP-0009](WP-0009-messages-configurable-search-index.md)): small, backward compatible, with its tests and docs, so a good first Messages pull request.
  The user decided on 2026-12-09 that it waits for this WP, after `v1.0.0`.
- Small bug fixes with a test, each independent of OpenShift (Docs chart, found by lsn-operator, 2026-12-09): a `secret` extra volume became an `emptyDir` in the migrate, superuser and custom Jobs and in the CronJobs
  (`lsn-docs` `f5980b67`, the Deployments and the yhub init Job already had the branch). Messages: multipart imports answered 404 for the upload ids of AWS S3, which hold dots (`lsn-messages` `484aa5d7`).
  The Drive chart had no `secret` branch in any of its nine `extraVolumes` loops (Deployments included): same bug, fixed in `lsn-drive` `a0c2a2e0` with the same kind of test (published with the next Drive chart, `startx.3`).
  The Messages chart renders every volume source as given in all its pod specs, tested from the start.
- File scanner (found by the e2e of lsn-operator, 2026-12-10), a candidate **issue** for `suitenumerique/file-scanner`, to be opened by the user by hand: the Helm chart default `config.MAX_URL_SIZE: "2147483648"` (`deploy/helm/file-scanner/values.yaml`, still on `upstream/main`, since the chart commit `b35b4e2`) is refused by the scanner itself at startup, because `validate_registry` caps it at 2147483645 bytes (`INT_MAX - 2`, what clamav scans) while clamav decides a category. With the chart defaults, the app exits with code 3 and the worker with code 1. The fix is one value (`2147483645`); the fork carries it with a test that starts the image with the default ConfigMap (`lsn-file-scanner` `8e747ae`, `tests/start.sh`).
- First candidate on its own: the fix of finding D11 in WP-0004 (Job pods matching the Service selectors), a small
  bug fix with a clear failure case, independent of OpenShift.
