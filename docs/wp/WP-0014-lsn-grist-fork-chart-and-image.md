# WP-0014: lsn-grist-core, the fork, the chart and the image

- Status: draft
- Owner: Christophe Larue
- Created: 2026-12-14 · Updated: 2026-12-14
- Related: [ADR-0028](../adr/ADR-0028-grist-third-party-upstream-and-the-lsn-grist-fork.md), [ADR-0002](../adr/ADR-0002-upstream-scope-and-fork-model.md),
  [ADR-0015](../adr/ADR-0015-startx-artifact-registry.md), [ADR-0027](../adr/ADR-0027-ci-supply-chain-rules.md),
  [build-map-images-and-charts](../analysis/build-map-images-and-charts.md), lsn-operator
  [ADR-0031](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0031-grist-as-an-app-of-the-suite.md) and
  [WP-0014](https://github.com/startxfr/lsn-operator/blob/main/docs/wp/WP-0014-grist-app-in-the-suite.md)

## Objective

`startxfr/lsn-grist-core` exists as a fork of `gristlabs/grist-core` under the usual rules, it publishes a Helm chart of
Grist and carries the community image by digest on `quay.io/startx_lsn`, and the guardrails protect `gristlabs/*` as
they protect the two other upstream organisations.

## Scope

- In: the change of the guardrails (the upstream list and the guard hook); the creation of the fork with `lsn-fork`;
  the chart and its publication workflow; the image mirror by digest; the entry in the status, hooks and build map; the
  rules text.
- Out: the code of the operator (lsn-operator WP-0014); the full-edition image (not mirrored); any change of the Grist code.

## Tasks

- [ ] T1 ADR-0028 accepted (lsn-main, lsn-security). The user already chose the fork on 2026-12-14.
- [ ] T2 (the commit is on `origin/devel` since 2026-12-14, 7597114; its follow-up from lsn-security's review, the guard refusing a
  `gh api` call with fields, a GraphQL mutation and an owner in any case, waits for its review) Guardrails: add `gristlabs` to `LSN_UPSTREAM_ORGS` (`scripts/lib.sh`) and to the organisation pattern of
  `scripts/hooks/guard-upstream.sh`, a test for each, `make guards-test`; a commit of its own, read by lsn-security
  **before any push**.
- [x] T3 (done on 2026-12-14: `startxfr/lsn-grist-core` created, `devel` pushed, the push URL of the upstream remote reads
  `DISABLED-no-push-to-upstream`, the hooks installed, registered in `forks.tsv`) Create the fork: `scripts/lsn-fork.sh gristlabs/grist-core` (a GitHub write on the `startxfr` account, the user's
  go of 2026-12-14); check `origin` and `upstream` (push disabled), the branch `devel` on the fork, the entry in `forks.tsv`
  (name `lsn-grist-core`: check that the script derives it from `grist-core`, or pass the name), the hooks, `make status`.
  Commit the registry change with Conventional Commits.
- [ ] T4 Chart: `src/helm/grist` in the fork (the layout of the other forks), with the lsn-operator T2 of
  WP-0014; the publication workflow `startx-chart-oci.yml` on `devel` (guarded by `github.repository`), tags
  `<version>-startx.<run>` ([ADR-0017](../adr/ADR-0017-release-cadence-and-versioning.md)); test job on pull requests.
- [ ] T5 Image: mirror `gristlabs/grist-oss` by digest into `quay.io/startx_lsn/grist-oss` (`skopeo`, the user logs in
  to Quay; same method as `hack/mirror-e2e-fixtures.sh`); verify the digest, the signature if the project signs, and
  the licence file; public repository on Quay. Record whether upstream signs `grist-oss` and the full-edition image
  (cosign): if it does not, write what replaces the verification (the digest read twice, the SBOM, the date). The
  image of the full edition is pinned by digest by the user of it, never mirrored (lsn-security, 2026-12-14).
- [ ] T6 Supply chain ([ADR-0027](../adr/ADR-0027-ci-supply-chain-rules.md)): the workflows follow the rules (pinned actions, minimal
  permissions, signature, SBOM).
- [ ] T7 Documents: a row in `docs/analysis/build-map-images-and-charts.md`, the fork in `docs/workflow.md`, and the
  rules text (R1, R2) and the workspace summary, by lsn-main.
- [ ] T8 Licence note: what STARTX may mirror, what a customer pulls itself; answered by lsn-main and the user.

## Done criteria

- `lsn-status` lists `lsn-grist-core` with `main` and `devel`; `git push upstream` on it fails; the guard refuses a write to
  `gristlabs/*`.
- The chart is published on Quay by digest and the image is mirrored and readable without a login.
- The guardrail tests pass and lsn-security has read the change.

## Upstream contribution

None planned. A pull request to `gristlabs/grist-core` is opened by hand from `main`, after a team decision recorded
here (rule R6) and the contributor rules of the project.

## Notes

- `lsn-fork.sh` today refuses an owner that is not an upstream organisation; T2 comes before T3.
- The chart is needed by the operator at its task T4 (the suite release lists it by digest).
