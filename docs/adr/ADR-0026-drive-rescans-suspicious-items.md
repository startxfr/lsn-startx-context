# ADR-0026: Drive re-scans suspicious items after a scanner outage

- Status: accepted
- Date: 2026-12-11
- Deciders: lsn-main (technical decision, extends the user's decision of ADR-0025 from Docs to Drive), the user (confirmed the extension to Drive on 2026-12-11), lsn-documentaliste (writing)
- Related: [ADR-0025](ADR-0025-docs-keeps-a-file-on-unknown-verdict.md) (the Docs twin: Docs keeps a file on an unknown verdict); [ADR-0022](ADR-0022-single-sign-on-and-global-logout.md) (the last-resort rule for the fork `lsn-django-lasuite`, not used here); lsn-operator [ADR-0020](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0020-scanner-availability-and-recovery.md) (scanner availability and recovery, which renders the CronJob); [WP-0010](../wp/WP-0010-release-roadmap.md)

## Context and problem

- **Drive has no re-scan.** On an UNKNOWN verdict other than code 413, the callback stores the error in `Item.malware_detection_info` and sets the item to `SUSPICIOUS` (`src/backend/core/malware_detection.py` in `lsn-drive` at `a54cdae6`, lines 52 to 67 and 87 to 88). Code 413 becomes `FILE_TOO_LARGE_TO_ANALYZE`, as before.
- **Outages leave items suspicious.** django-lasuite reports UNKNOWN with error code 9100 (`MAX_RETRIES_SUBMIT`, `src/lasuite/malware_detection/tasks/filescanner.py` line 10) after 5 submit retries, 30 s apart. The worker reports 5000 (`SCAN_ERROR_CODE`, `backends/filescanner.py` line 42). So an outage longer than about 2.5 minutes leaves the items suspicious until someone re-analyses them.
- **The only re-analysis entries are manual or per upload.** The admin action `trigger_file_analysis` (`src/backend/core/admin.py` lines 709 to 716) and the upload viewset (`api/viewsets.py` line 1030). Neither selects items by error code, so finding the affected items is a manual job.

## Considered options

1. **A shell snippet in the operator's CronJob** that updates the items. Rejected: it couples the operator to Drive's models, breaks silently on a rename, and is not tested in Drive's test suite.
2. **A management command in a fork patch of `lsn-drive`**, run by a CronJob that lsn-operator renders. Chosen.
3. **A requeue in `lsn-django-lasuite`.** Not chosen: the library is shared by every app image, which is the last-resort case of [ADR-0022](ADR-0022-single-sign-on-and-global-logout.md). Option 2 changes only the Drive image.

## Decision

A management command in the fork `lsn-drive`: `rescan_suspicious_items [--dry-run]`.

- It selects the items with `upload_state` `SUSPICIOUS` and an error code of **9100 or 5000** in `malware_detection_info`.
- It **never selects UNSAFE or PARTIAL**: it selects only those two codes, so a file that was judged (infected, or partly scanned) is not re-analysed, as in [ADR-0025](ADR-0025-docs-keeps-a-file-on-unknown-verdict.md).
- It is **idempotent**: running it again after a successful run changes nothing. The fork's tests have to check this before the image is built.
- It changes only the Drive image, `drive-backend`, planned as `1.2.0-startx.3`. `lsn-django-lasuite` is not touched, so the other apps are not rebuilt.
- A **CronJob rendered by lsn-operator** runs it (lsn-operator ADR-0020), next to the Docs re-scan of [ADR-0025](ADR-0025-docs-keeps-a-file-on-unknown-verdict.md).

## What the user sees

- A Drive item made suspicious by an outage is **not deleted**. It stays suspicious, visible to its creator only, until the scheduled re-scan turns it `READY`. The user guide must say so (`v0.9` gate, S3).
- A file that is really infected or only partly scanned stays suspicious, as before.

## Consequences

- Good: a file that the scanner never judged stops being suspicious for good, without an admin action.
- Good: the change is in the Drive image only. The other apps and the shared library are not rebuilt.
- Bad: a fork patch of `lsn-drive` to carry until upstream merges it, and one more `drive-backend` image per change.
- Bad: a file whose scan failed stays suspicious until the next run. The delay is the CronJob period.
- Not changed: UNSAFE and PARTIAL items stay suspicious and are not re-scanned. Code 413 stays `FILE_TOO_LARGE_TO_ANALYZE`, because a re-scan cannot succeed for it ([ADR-0025](ADR-0025-docs-keeps-a-file-on-unknown-verdict.md)).

## Reversibility

If the user refuses the Drive CronJob, it is dropped and nothing else changes. The patch can then be removed, and no data is affected.

## Follow-up

- lsn-drive: the command, its tests, the image `drive-backend` `1.2.0-startx.3` (written by lsn-operator in the fork, reviewed by lsn-main).
- lsn-operator: the CronJob for Drive, rendered with the Docs one (ADR-0020); the `v0.9` gate step S2 checks both.
- Upstream: a candidate pull request to `suitenumerique/drive`, opened by hand by the user later (rule R5). Not now.
