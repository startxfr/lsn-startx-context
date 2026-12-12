# ADR-0025: Docs keeps a file when the scan verdict is unknown

- Status: accepted
- Date: 2026-12-11
- Deciders: the user (decision of 2026-12-11), lsn-main (review), lsn-documentaliste (writing)
- Related: [ADR-0026](ADR-0026-drive-rescans-suspicious-items.md) (the Drive twin: Drive re-scans suspicious items after an outage); [ADR-0022](ADR-0022-single-sign-on-and-global-logout.md) (the last-resort rule for the fork `lsn-django-lasuite`); lsn-operator ADR-0018 (FileScanner in a Suite); lsn-operator ADR-0020 (planned, `v0.9`: scanner availability and the re-scan of Drive); [WP-0010](../wp/WP-0010-release-roadmap.md); the `v0.10` gate draft ([v0.10-gate.md](../../environments/openshift/lasuite-dev/v0.10-gate.md), untracked; formerly `v0.9-gate.md`)

## Context and problem

Docs and Drive receive the verdict of the file scanner through its signed webhook. A verdict of **UNKNOWN** is an error, not a verdict on the file. The file-scanner backend of `lsn-django-lasuite` (commit `eea37d1`) produces UNKNOWN in four cases:

- **9100**: the scanner is unreachable. The submit task retries 5 times, 30 s apart (`src/lasuite/malware_detection/tasks/filescanner.py`), about 2.5 minutes; then `failed_analysis` reports UNKNOWN with 9100.
- **5000**: a scanner error, a malformed payload, or a worker failure with no verdict (`src/lasuite/malware_detection/backends/filescanner.py`, `SCAN_ERROR_CODE`).
- **413**: the file is too large to analyse.
- **The HTTP code of a refused submit**, such as 401, with no retry.

The consequence is not the same in the two apps:

- **Docs deletes the file.** Its callback (`lsn-docs` `a51890835`, `src/backend/core/malware_detection.py`, lines 40 to 63) treats every status other than SAFE as unsafe. PARTIAL is logged as "could not be fully scanned"; any other status, UNKNOWN included, is logged as "infected with malware". In both cases the callback removes the attachment from the document and deletes the file from storage. For PARTIAL that is intended: a partly scanned file is never trusted (`AlertExceedsMax`). For UNKNOWN, a scanner outage of about 2.5 minutes, a scanner restart (a ClamAV database reload, a node drain) or a worker failure destroys a file that was never judged. Reproduced by lsn-assist with tests on the unpatched callback.
- **Drive marks the item SUSPICIOUS** (`lsn-drive`, `src/backend/core/malware_detection.py`, lines 52 to 88). The item is not deleted and can be recovered by a re-scan. Drive keeps UNKNOWN as "file too large" only for code 413.

These facts come from code reading by lsn-operator and lsn-assist, checked against the clones and, for the Docs callback, by tests. They are not yet seen on the cluster; the `v0.8` gate row F7 was corrected for them.

## Considered options

1. **Patch the `lsn-docs` fork.** On UNKNOWN, keep the file and the attachment, log an error that says the scanner was unavailable or failed, and keep the file unready.
2. **Requeue in `lsn-django-lasuite`.** A FAILED record goes back to PENDING, so the periodic job resubmits it. This is the right root fix and a good upstream proposal, but the fork is shared by every app image: each one is rebuilt, which is the last-resort case of [ADR-0022](ADR-0022-single-sign-on-and-global-logout.md).
3. **Documentation only.** The user guide says what happens. The data loss stays.

## Decision

Chosen option 1, "patch the `lsn-docs` fork", because it removes the data loss in the one app that deletes files, without touching the library that every app uses. Fail closed, without deleting:

- On **UNKNOWN**: the file stays in storage and the attachment stays on the document. The file keeps its `status: processing` metadata, so the media authorisation refuses it (`403`) and the media check answers *processing*. The event is logged as an **error** that says the scanner was unavailable or failed, not as malware. A later **SAFE** verdict makes the file ready.
- **UNSAFE and PARTIAL are unchanged**: the file is removed and deleted. PARTIAL stays blocked on purpose: with `AlertExceedsMax`, a partly scanned file is never trusted.
- **Re-scan**: a new management command, `rescan_unknown_attachments [--dry-run]`, resubmits each failed `django-lasuite` record whose file still exists and is not ready, then removes the old record. It needs no change to `lsn-django-lasuite`. It **does not resubmit UNKNOWN 413** (file too large): a re-scan can never succeed for it. Its record is kept; the command lists the file as "too large to scan, remove by hand or raise the scanner limit", and the file stays kept and unavailable until an administrator removes it or the scanner limit is raised. The callback keeps the file on 413, like on every UNKNOWN. The command is **not scheduled** in `v0.8.x`; in `v0.9` it is scheduled by a CronJob or an operator Job (the follow-up of lsn-operator ADR-0020).

The patch is `0003` of the Docs backend, commit `fa199f182` of `lsn-docs` (local, not pushed), in `.github/startx/docs-backend/`, prepared by lsn-assist. The Docs backend image is upstream v6.1.1 plus patches `0001` (session engine), `0002` (webhook route and redirect exemption) and `0003` (this). Tests: 41 passed on v6.1.1 plus `0001` to `0003` (10 callback tests, 3 command tests, webhook and media-check tests), and red without the change. A workflow step checks in the built image that an UNKNOWN verdict does not touch the document. The patch is written to be upstream-ready (gitmoji, sign-off, a CHANGELOG entry under Fixed); the upstream pull request is a later decision of the team, opened by hand after `v1.0.0` (rules R5 and [R6](../rules.md#r6-contributing-upstream-is-a-decision) of [rules.md](../rules.md); [WP-0010](../wp/WP-0010-release-roadmap.md)).

## What the user sees (code reading, lsn-assist)

- The uploader gets "Analyzing the file" with a spinner. The frontend polls every 5 seconds with no timeout while the editor is open. On reload, image blocks become that loader again; viewers see the static loader.
- No "scanner unavailable" state exists in the frontend. The warning "The antivirus has detected an anomaly" appears only when the status request fails.
- So the frontend shows "analysing" indefinitely for an UNKNOWN file. The user guide must say so, and the `v0.9` gate must check it on the demo.

## Consequences

- Good: an outage, a scanner restart or a worker failure no longer deletes a user's file. Once a re-scan succeeds, the file becomes ready.
- Good: the two apps no longer disagree on what a failed scan means: it is not a verdict.
- Good: no file is reported safe without a verdict; the media authorisation refuses a file that is still processing.
- Bad: a patch of the `lsn-docs` fork to carry until upstream merges it, and one more `docs-backend` image per change.
- Bad: a file whose scan failed stays unavailable and shows "analysing" until a re-scan. The re-scan is manual until the CronJob exists.
- Bad: the unscanned file stays in storage until it is re-scanned or removed.
- Not changed here: Drive still marks the item SUSPICIOUS on UNKNOWN, with no deletion and no automatic recovery. Its recovery is lsn-operator's design item for `v0.9` or `v0.10` (lsn-operator ADR-0020).
- Not changed here: Messages.
- Follow-up:
  - the image that carries `0003` does not exist yet: a push of the `lsn-docs` `devel` branch, the CI run, and a new pin in the suite release (lsn-operator);
  - the `v0.9` gate: after a 4-minute outage, the Docs attachment is kept and pending, and a Drive re-scan turns the items READY; check the "analysing" state on the demo;
  - `rescan_unknown_attachments` scheduled in `v0.9` by a CronJob or an operator Job (lsn-operator ADR-0020 follow-up); until then it runs by hand;
  - the upstream proposal, when the user decides it, after `v1.0.0` (R6);
  - lsn-operator ADR-0020 and WP-0010 for the Drive re-scan.
