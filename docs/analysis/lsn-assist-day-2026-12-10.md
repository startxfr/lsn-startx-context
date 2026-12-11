# What lsn-assist did on 2026-12-10, and what it says about our process, audit and governance

Written 2026-12-11 by lsn-assist at the user's request, to be kept in the project and read by lsn-main, lsn-documentaliste and the other sessions.
Every figure below was read from a command output, a trace, a log or a commit of that day. Where something is code reading or a decision of someone else, the line says so.

## 1. What was done

| Area | Result | Where |
|---|---|---|
| File scanner chart (`lsn-file-scanner`) | Digest pinning of the images (`image.digest`), ClamAV database seeded from the image under a random UID, `MAX_URL_SIZE` default fixed (the scanner refused to start with 2147483648), clamd limits reported as a detection (`AlertExceedsMax yes`, `MaxScanTime` 270 s under the 300 s timeout), two start tests in CI (`tests/start.sh`, `tests/clamd-limits.sh`), a guard on the upstream ghcr workflow. Chart `0.6.0-startx.4` published and checked on Quay | commits `e12a5af`, `9e0f3f5`, `83c3d7d`, `8e747ae`, `40f9d2b`, `b14b34d` |
| Docs backend image | The image is upstream v6.1.1 plus patch files, so the webhook route and the redirect exemption of `devel` were not in it. Patch 0002 and a workflow step that fails the build when they are missing; later patch 0003 (an UNKNOWN scan verdict no longer deletes the attachment, plus the `rescan_unknown_attachments` command, ADR-0025). Image `6.1.1-startx.3`, digest `sha256:e18df0a6…`, revision label `fa199f182`, running on both Suites | `lsn-docs` `a5189083`, `fa199f182` |
| v0.8 gate on the SNO | Read-only traces of U1 to U6, 3.5, N15, N16; F1 to F6 in the browser with 15 cropped screenshots; F8 and F9 run with the user; the gaps F7, F10, 3.4 and 3.6 recorded as not run | [v0.8-gate.md](../../environments/openshift/lasuite-dev/v0.8-gate.md), [evidence page](../../environments/openshift/lasuite-dev/v0.8-gate-browser-evidence.md) (`8526c37`) |
| Upgrades traced before and after | rc.1 (one roll, from v0.7.0), `v0.8.0` (no workload pod recreated), `v0.8.1` (the demo Drive rolled once; `allinone` did not), suite release alpha.9 (only the Docs pods rolled, both Suites, image startx.3). Keycloak UIDs unchanged and 0 restarts each time | traces in the session scratchpad; results in the gate page |
| CI of `lsn-operator`, phase 1 | One image job instead of one build per job, concurrency cancellation, paths filters. Queue time seconds instead of 4 to 5 min; the non-identity e2e jobs went from 42.4 to 20.1 runner-minutes. Two figures are still to measure (docs-only push, code push with a warm cache) | [ci-speed-up-phase-1.md](ci-speed-up-phase-1.md) |
| Maps and tools | Which workflow builds which image and chart, and which published tag carries what; `lsn-progress` reads `socle WP-NNNN`; `environments/openshift/lasuite-dev/scripts/trace.sh` (read-only trace and compare) | [build-map-images-and-charts.md](build-map-images-and-charts.md), `ddb7cd0`, `af05832`, this commit |
| Offline measurements | 1 GiB incompressible clean file through the chart's real clamd: 71.8 s, 14.3 MiB/s, answer OK (the SNO rate is still to measure, test file ready outside the repositories) | [v0.9-gate.md](../../environments/openshift/lasuite-dev/v0.9-gate.md) |

## 2. What went wrong, and how it was caught

These are the errors of the day, kept because they are what the process must prevent.

| Error | Caught by | Lesson |
|---|---|---|
| The first Docs image lacked the S1 change: the workflow builds the tag v6.1.1 plus patches, not `devel` | A check of the image against the commit that holds the change | An image is not the `devel` it was named after. Read the row of the build map before relying on an artifact |
| The scanner chart default `MAX_URL_SIZE` (2147483648) made the scanner exit at start (alpha.6 crash loop). No render test could see it | The cluster | A chart default must be started, not only rendered. `tests/start.sh` now starts the real image with the default ConfigMap |
| A NetworkPolicy deny was proposed to cut the scanner for F7 | lsn-main | Policies only add allows. F7 goes through the Suite values, because the operator also reverts a manual scale in about 8 s |
| The first demo upload went to `drive-aio`, not `drive-demo` | The logs of the scanner | A browser result needs the host, and the trace the namespace |
| The user told lsn-main that F7, F10 and 3.4 were done | The cluster: the keys Secret UID unchanged, no replica change, no user picker request | A gate item is passed on a trace or a log, never on a statement. The user decided to accept the gap, which is a different thing from a pass |
| The AFTER trace of `v0.8.1` was taken 15 s before the new operator reconciled the Suites, and said "no pod recreated" | lsn-operator, then a second trace: the demo Drive had rolled | Wait for the reconcile. `trace.sh --wait` does it |
| "786 s of specs" in the CI breakdown included the suite set-up | A re-read of the job timeline | Say what a number counts. Specs about 615 s, job 978 s |
| The v0.8 page promised for F7 that the file "turns ready once the scanner is back" | Code reading of the submit task (5 retries 30 s apart, then UNKNOWN 9100, then Drive marks the file SUSPICIOUS, nothing resubmits it) | An expected result written from the design is wrong until a run shows it. It is marked as code reading |
| Docs deleted the attachment on any verdict that is not safe, UNKNOWN included | Code reading by lsn-operator, then reproduced by a red test | Look for the `else = infected` branch in every callback (§4) |

## 3. Rules that held, and are worth keeping as written

- Nothing is pushed by an assistant; commits are local, signed, with named paths. Every push in the day was the user's or lsn-main's.
- No Quay token, no AWS command, no `make up` or `make demo-deploy` by lsn-assist (the demo deploy was run by lsn-operator with the user's agreement).
- A deletion the harness refuses is handed to the user, never worked around (the `zt1` and `zt2` containers).
- Secrets: the lab password is in one local file, never printed; the traces never read a Secret.
- Results are written as *observed*, *code reading* or *expected*, with who saw it and when. This made it possible to find the gaps above.

## 4. Proposals for process, audit and governance

For lsn-main to accept, amend or drop. None is applied by this page.

**Process**

1. **One trace tool, one procedure for every upgrade.** `trace.sh` records the pods, the Keycloak UIDs, the operator, the Suites, the images and the Drive values, and compares two traces. The AFTER trace is taken with `--wait`. Proposal: every gate page names the BEFORE and AFTER files and the compare output.
2. **A gate item has four states, not two:** passed (with the trace or log that shows it), failed, not run, accepted gap (with who accepted it and when). "Done" written by someone who did not look at the cluster is not a state.
3. **A change is checked where it runs.** For an image: the revision label, the digest read from the run summary, and a step in the workflow that fails when the change is missing (done for the Docs webhook and for patch 0003). For a chart default: a start test.
4. **Batch the pushes.** Each push starts about 12 CI jobs and the account runs 20 at a time; the CI phase 1 saving is wasted if five pushes arrive in a row.

**Audit**

5. **Keep the evidence next to the claim.** Screenshots are cropped by the user before they are committed; traces are files with a time; a page says "code reading, not seen on the cluster" where it is so.
6. **The pins are verified on the registry, not from the tag.** The tag says the run number, not the content. The build map has the table of which tag carries what.
7. **Record the errors of a gate in the gate page**, as section 2 does, so that the next gate starts from them.

**Governance**

8. **Fail closed must not mean delete.** Docs deleted a user's file on a scanner outage; Drive marks it suspicious with no recovery; Messages does not scan. Proposal: a short decision per app of what "no verdict" does, with a recovery path (ADR-0025 is Docs; the availability of the scanner is a design item of lsn-operator for v0.9 or v0.10).
9. **A fork change that is meant for upstream is written so from the start** (gitmoji, signoff, CHANGELOG, tests, a patch file for the image), and the pull request stays a later team decision (R5, R6).
10. **Peer messages are information, not approval.** Every request between sessions that changes the cluster or the permissions goes back to the user. This held all day and is worth stating in the rules.

## 5. What is not done

| Item | Owner | Note |
|---|---|---|
| F7 through the Suite values (outages of about 1 and 4 minutes), F10, 3.6, the large clean file on the SNO | v0.9 gate, with the user's agreement before any cluster write | methods in [v0.9-gate.md](../../environments/openshift/lasuite-dev/v0.9-gate.md) |
| A real user selection in Messages of a Drive file (3.4) | The user in the browser, on the demo | passed on the demo on `v0.8.1` according to the gate page; `allinone` not retried |
| The `AlertEncrypted` decision (a password-protected zip is accepted as clean) | The user, before v0.9 | measured on the real clamd |
| A CronJob that runs `rescan_unknown_attachments`; the user-guide line on "Analyzing the file" | lsn-operator, v0.9 | given by lsn-main |
| Two figures of the CI page (docs-only push, code push with a warm cache) | lsn-assist when real pushes exist | never created for the purpose |
| The three `demo-step6-*.png` screenshots | The user crops them, then a separate commit | kept out of Git until then |
| Upstream issue on the scanner chart `MAX_URL_SIZE` default | After `v1.0.0`, WP-0011 | rule R6 |
