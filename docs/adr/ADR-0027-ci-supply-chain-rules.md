# ADR-0027: Supply-chain rules for STARTX CI workflows

- Status: proposed
- Date: 2026-12-12
- Deciders: STARTX La Suite numérique team (lsn-main, lsn-security); the user for the GitHub settings
- Related: [ADR-0015](ADR-0015-startx-artifact-registry.md), [ADR-0018](ADR-0018-secret-scanning-pre-commit-hook.md),
  [rules R10](../rules.md#r10-keep-the-guardrails-on), [lsn-operator WP-0006](https://github.com/startxfr/lsn-operator/blob/main/docs/wp/WP-0006-olm-packaging-and-publication.md) (release), [lsn-socle ADR-0008](https://github.com/startxfr/lsn-socle/blob/main/docs/adr/ADR-0008-collection-releases.md) (release)

## Context and problem

Our GitHub Actions workflows build, sign and publish the artifacts that customers run: operator, bundle and
catalog images, suite releases, fork images and charts, and the lsn-socle execution environment.
The first security review (2026-12-12) found the same weak points in lsn-operator and lsn-socle:
- third-party actions pinned by tag, one of them a floating `@v0`, in jobs that hold `id-token: write`
  (cosign keyless signing) and the Quay robot password;
- binaries downloaded with `curl` and run without a checksum check;
- a `contents: write` token left in `.git/config` by `actions/checkout`;
- a single job holding every privilege while it runs builds and tool downloads.
A moved tag or a tampered download in such a job can sign any image with our release identity, or steal
the Quay robot password. The robot password is the same in every repository (ADR-0015). Nothing wrote these
rules down, so each new workflow repeated the pattern.

## Considered options

1. Workspace rules for every STARTX workflow, checked in review by lsn-security, with Dependabot for
   updates.
2. The same rules enforced by a CI linter (zizmor or actionlint with a pinning check) in every repository.
3. No written rule; fix workflows one finding at a time.

## Decision

Chosen option 1 now, option 2 as a follow-up once the existing workflows comply. Option 3 is what
produced the findings.

The rules apply to every workflow STARTX writes: in lsn-startx-context, lsn-operator and lsn-socle, and the
`startx-*.yml` workflows of the forks. Upstream workflows in the forks are left as upstream wrote them.

1. **Actions pinned by commit.** Every `uses:` names a full commit SHA. A comment gives the exact release tag
   (`# v4.1.4`, not `# v4`). The SHA must be the tag's commit in the action's own repository, never a commit
   reachable only from a fork. `.github/dependabot.yml` (ecosystem `github-actions`) proposes the updates.
2. **Downloads checked against a pinned hash.** Every binary or archive a workflow or Makefile downloads is
   checked with `sha256sum -c` against a hash committed in the repository, before it is unpacked or run.
   The hash is copied from the upstream checksum file when the version is chosen. A checksum file downloaded
   next to the archive, at run time, is not enough. Tools installed through a language package manager with
   a checksum database (`go run module@version`) are exempt.
3. **Least privilege.** The workflow default is `permissions: contents: read`. A job gets only what it needs:
   - `id-token: write` only in the job that signs;
   - `contents: write` only in the job that creates the GitHub Release;
   - the Quay secret only in the step that logs in.
   Building, testing and downloading tools happen in a job without these rights, and that job passes its
   results on as artifacts or digests.
4. **No persisted token.** Every `actions/checkout` sets `persist-credentials: false`, unless a later step
   pushes with git; that step is then named in a comment.
5. **Releases from main only.** A release workflow checks that the tagged commit is an ancestor of `main`,
   and fails otherwise. Publishing that cannot be undone (immutable suite releases, signed tags) happens only
   from `main`. Publishing from `devel` goes to tags or repositories marked as development.
6. **Signed outputs.** Every image, chart and release we publish for others is signed with cosign keyless and
   carries an SPDX SBOM attestation. The workflow verifies the signature, with the expected identity, before
   it ends. Fork images and charts are not signed today: they get this when their workflow is next changed.
7. **Base images by digest.** `FROM` lines and execution-environment base images name a digest.

**User actions (GitHub and Quay settings, not done by agents):**
- a tag ruleset on `v*` in each STARTX repository: only the owner may create such a tag, and nobody may
  update or delete it;
- Quay robot accounts per repository, each with write access only to the repositories it publishes,
  replacing the shared `startx_lsn+github` (an amendment to ADR-0015);
- GitHub private vulnerability reporting enabled on lsn-operator and lsn-socle.

## Consequences

- Good: a moved action tag or a tampered download can no longer sign or publish in our name. The privilege a
  release step holds is visible in the workflow itself.
- Good: a single rule for every repository makes review faster. Dependabot keeps the SHAs current.
- Bad: more workflow lines and a hash to update with every tool bump. Splitting jobs adds artifact passing.
- Bad: until the per-repository robots exist, one leaked Quay password still writes to every repository.
- Follow-up:
  - lsn-operator: rules 1-4 are done in the release workflows (5256a6e). Then: the other workflows, job split,
    rules 5 and 7, as its v0.11 work.
  - lsn-socle: its release chain applies rules 1-6 before its first commit. Then: the gitleaks and EE workflows.
  - forks (lsn-assist): rule 6 for images and charts; rule 1 is already met.
  - lsn-security: add a CI linter (option 2) once the workflows comply, and review every new workflow.
