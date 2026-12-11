# Documentation retrospective of 2026-12-11: what was done, process, audit and governance

- Status: retrospective, written on 2026-12-11 by lsn-documentaliste. It covers the work of the day in
  lsn-startx-context (commits `3b8aa11` to `c5cdb01`, all on `origin/devel`), the documentation fixes of the
  same day, and the state the day leaves.
- Sources: the git history of the STARTX repositories, the v0.8 gate page, ADR-0025, WP-0010, and the answers of
  lsn-operator, lsn-assist and lsn-main. Cluster facts are lsn-operator's; code facts are lsn-assist's, checked
  against the clones where this page says so.

## 1. What was persisted

| Commit | Change | Why it matters |
|---|---|---|
| `3b8aa11` | v0.8 gate: the F7 expectation corrected from code reading | The gate no longer expects a ready file after a scanner outage |
| `ae45eea`, `aac7af7`, `df1d13d` | [ADR-0025](../adr/ADR-0025-docs-keeps-a-file-on-unknown-verdict.md): Docs keeps a file when the scan verdict is unknown; index row | Accepted on 2026-12-11: fail closed, no deletion on UNKNOWN |
| `cc07e61` | v0.8.1 addendum to the gate; the live SDK workaround removed | Records the patch and its undo (no roll) |
| `83cfadf` | Gate 3.4 passed in a browser on the v0.8.1 demo; send not tested | Send stays open for v0.9 |
| `33205d1`, `dbb0f6a` | The Drive picker sets the link reach to PUBLIC, as read in the code | The attribution moved from Messages to Drive |
| `a6e2851` | Suite release `2027.1.0-alpha.9` in the allinone Suite file, the demo script default and the demo README | The repository matches the live Suites |
| `c5cdb01` | Lab State line: both Suites on alpha.9, operator v0.8.1, on 2026-12-11 about 01:03 UTC | Dated state of the lab |

Two more fixes, in the commits that close this page: the demo README (step 3) and the usage header of
`demo.sh` still named `2027.1.0-alpha.5`; they now name `alpha.9`, the default of `SUITE_VERSION`. The
workflow page gained the rule on amending pushed commits (section 2.1).

The v0.9 gate draft (`environments/openshift/lasuite-dev/v0.9-gate.md`) stays untracked until its run, as the
v0.8 gate did before its run.

Outside this repository, the same day: the `lsn-docs` patch `0003` (`fa199f182`) is on `origin/devel`, and
`docs-backend` `6.1.1-startx.3` runs in suite release alpha.9, as lsn-operator reported.

## 2. Process: what went wrong and what changed

### 2.1 Amend of pushed commits

- What happened: ADR-0025 commits were amended after lsn-main had pushed them. `devel` diverged; lsn-main reset
  it to `origin/devel` and re-applied the two-line change as `df1d13d`.
- Change: [workflow](../workflow.md) now says: never amend, rebase or force-push a commit that `origin/devel`
  already has; run `git log --oneline origin/devel..devel` first; add a commit on top otherwise.
- Status: written in this commit; lsn-main to review.

### 2.2 Claims that were not traced to a source

- What happened today, all corrected before the decision that depended on them:
  - F7 expectation: the submit retries 5 times, 30 s apart; a longer outage ends SUSPICIOUS, with no
    resubmission. The first wording said the file becomes ready after the outage.
  - The Drive picker was first attributed to Messages. Messages uses `url_permalink`.
  - ADR-0025 said PARTIAL is kept. The Docs callback deletes it, like UNKNOWN.
  - The patch hash was wrong (`176f33617`, now `fa199f182`); the test count was 40, now 41.
  - ADR-0025 said a 413 is resubmitted. It is not: the re-scan command skips it.
  - Code 5000 is the file-scanner backend's `SCAN_ERROR_CODE`, not a Docs error.
- Earlier, the same pattern: the identity breakdown counted 786 s as specs; the CI saving was 53% in one run and
  43% in the green run; "6.1 GiB" was 6144 Mi, that is 6 GiB.
- Change proposed to lsn-main: each fact in a gate page or an ADR carries its source (file and line, commit,
  run id or command output). Before the commit, the owner of the area checks it: code by lsn-assist, cluster by
  lsn-operator, decisions by lsn-main. Not applied to the gate template yet.

### 2.3 Lab files behind the live state

- What happened: the allinone Suite file stayed at alpha.8 after the Suites moved (fixed on 2026-12-10 by
  `c7bccef` and `a6e2851`). Today the same drift was found in the demo README and the demo script header.
- Change: a release move updates the repository files in the same work as the move, with a dated State line
  (done: `a6e2851`, `c5cdb01`, and this commit for the demo).
- Proposal to lsn-operator, not automated: at each gate, a read-only comparison of `spec.version` in the files
  with the live Suites, the result written in the gate page.

### 2.4 Operator pages at an old version

- The 2026-12-09 review listed the lsn-operator pages that stated `v0.4` or `v0.5`. Today, by grep, lsn-operator
  had already updated them: README status `v0.8` and tag `v0.8.1`; an architecture row for `v0.5`; no `v0.4`
  tag in getting-started; the identity banner "since `v0.5.0`"; qualified cross-repository references.
- The v0.5 gate page (step 10) now lists the pages to refresh at each operator release.
- Limit: I checked the version markers, not each sentence of the managed path in getting-started.
- ProConnect is in `v0.11` (user decision of 2026-12-10, [WP-0007](../wp/WP-0007-identity-keycloak-realm.md));
  the 2026-12-09 plan said `v0.8`, now superseded, and the keycloak reference already says `v0.11`.

### 2.5 Permission boundary on a gate page

- What happened: a shell rewrite of the v0.8 gate page was refused by the permission check of the session.
  I stopped and asked. The user authorised the edit in the chat; I then used the file edit tools.
- Change proposed: when the user authorises a change to a gate page, the commit body says so and gives the
  date. Applies from the next commit on a gate page.

### 2.6 Ownership across repositories

- lsn-operator: the 2026-12-09 list of lines was sent to lsn-main and applied by lsn-operator. I edited no
  lsn-operator file.
- lsn-socle: its uncommitted changes (troubleshooting page, WP-0001, install task, tests) and its untracked
  release files (`cliff.toml`, `docs/releasing.md`, `ee/release-check.sh`, `release.mk`, the release workflow,
  ADR-0008 on collection releases) are lsn-socle's. I committed none of them and did not review the release set.
- Keep: send lines to another repository as a proposal; stage only named paths.

### 2.7 One concern per commit

- lsn-main asked for the alpha.9 version lines and the State line as two commits, so the State line could be
  reviewed after the move. Keep this practice.

## 3. Audit: what is verified, by whom, and what is not

| Statement in the documentation | Evidence | Checked by | Status |
|---|---|---|---|
| Docs deletes a file on any verdict other than SAFE | lsn-docs `a51890835`, `src/backend/core/malware_detection.py` lines 40 to 63 | lsn-assist, by tests that are red without the patch | Code and tests. Not seen on the cluster |
| UNKNOWN after an outage of about 2.5 minutes (code 9100) | lsn-django-lasuite, `src/lasuite/malware_detection/tasks/filescanner.py`: five submits, 30 s apart | lsn-assist, code reading | Code reading. F7 not run on the SNO |
| Patch `0003` of lsn-docs: `fa199f182`, 41 tests | lsn-docs, `origin/devel` | lsn-assist | On origin. I did not re-check the CI result |
| alpha.9 applied on 2026-12-11, 01:01 to 01:03 UTC; Docs rolled once per Suite | lsn-operator's report, from `oc` output | lsn-operator | Cluster facts of lsn-operator |
| v0.8 gate results | [v0.8-gate.md](../../environments/openshift/lasuite-dev/v0.8-gate.md) | lsn-operator, lsn-assist, lsn-main | As recorded in the page; F7 and F10 accepted, not run; N15 is not a pass |

Not yet on the cluster: UNKNOWN end to end (F7); the "Analyzing the file" state of an UNKNOWN file on the
demo; the large-file measurement on the SNO (the offline reference, 1 GiB in 71.8 s, is not a cluster result);
send through Messages.

## 4. Governance state at the end of the day

- Operator: `v0.8.0` (tag `3ef1189`, release run `48662556362`) and `v0.8.1` (tag `e925b8d`, release run
  `48672037162`). `v0.9` is planned.
- Suite release: `2027.1.0-alpha.9` on both lab Suites, with `docs-backend` `6.1.1-startx.3` ([ADR-0025](../adr/ADR-0025-docs-keeps-a-file-on-unknown-verdict.md)).
- [WP-0010](../wp/WP-0010-release-roadmap.md): the v0.8 row and the v0.8.0 note are in; the v0.8.1 note is missing.
- ADRs: ADR-0025 accepted, indexed.
- Decisions pending from the user:
  1. `AlertEncrypted`: block password-protected archives or not. The default (no) accepts them as clean in v0.8.
  2. The timing of the upstream pull request for the `lsn-docs` patch: after `v1.0.0`, opened by hand (R6).
- Decisions pending from the team: the two process proposals of section 2 (lsn-main).

## 5. The review plan of 2026-12-09, closed

| Item | State on 2026-12-11 |
|---|---|
| A.1 workflow, steps 3 and 4 | Done. Step 4 says `devel`; an optional branch goes through `lsn-merge` |
| A.2 keycloak reference, ProConnect | Done at `v0.11`, the decision of 2026-12-10 (the plan said `v0.8`) |
| A.3 release refresh line, v0.5 gate step 10 | Done |
| B.1 to B.6 lsn-operator pages | Applied by lsn-operator in later releases; version markers checked by grep |
| Link and anchor check | Done for this page and the changed lines; not repeated on the whole repository |

## 6. Next steps by owner

- lsn-documentaliste: the WP-0010 note for v0.8.1 (tag `e925b8d`, run `48672037162`; InstallPlan at 23:32:06Z;
  CSV succeeded at 23:32:43Z; demo Drive roll at 23:33:07 to 23:33:08Z; allinone workaround undone at 23:46:24Z
  with no roll; govulncheck green). The v0.9 gate draft: the v0.9 scope from lsn-operator, the large-file method.
  lsn-socle: check the environment-file placeholders against the published `cluster-argocd` 21.3.440 chart.
- lsn-main: review and push these commits; decide the proposals of section 2.
- lsn-operator: the v0.9 scope; a CronJob for `rescan_unknown_attachments`; the user-guide line "Analyzing the
  file" for an UNKNOWN file.
- lsn-assist: the CI result of `fa199f182` in lsn-docs, if not already known.
- User: `AlertEncrypted`; the timing of the upstream pull request.

## 7. Practices kept for the documentation role

- Read the code before writing a behaviour. The two largest corrections of the day (F7, ADR-0025) came from code.
- Keep a gate page untracked until its run, then commit the results with the run id.
- Keep units exact: 6144 Mi is 6 GiB, not 6.1 GiB.
- One concern per commit, so a reviewer can accept one part and reject another.
