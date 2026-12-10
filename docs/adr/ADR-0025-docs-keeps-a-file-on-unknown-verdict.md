# ADR-0025: Docs keeps a file when the scan verdict is unknown

- Status: accepted
- Date: 2026-12-11
- Deciders: the user (decision of 2026-12-11), lsn-main (review), lsn-documentaliste (writing)
- Related: [ADR-0022](ADR-0022-single-sign-on-and-global-logout.md) (the last-resort rule for the fork `lsn-django-lasuite`); lsn-operator ADR-0018 (FileScanner in a Suite); lsn-operator ADR-0020 (planned, v0.9: scanner availability and the re-scan of Drive); [WP-0010](../wp/WP-0010-release-roadmap.md); the `v0.9` gate draft ([v0.9-gate.md](../../environments/openshift/lasuite-dev/v0.9-gate.md), untracked)

## Context and problem

Docs and Drive receive the verdict of the file scanner through its signed webhook. A verdict of **UNKNOWN** is an error, not a verdict on the file. In the file-scanner backend of `lsn-django-lasuite` (commit `eea37d1`), two errors produce it:

- **The scanner stays down.** The submit task retries 5 times, 30 s apart (`src/lasuite/malware_detection/tasks/filescanner.py`). When the retries are exhausted, `failed_analysis` reports UNKNOWN with error code 9100. That is about 2.5 minutes of outage.
- **The worker fails.** The worker reports an error, or the payload is malformed: UNKNOWN with error code 5000 (`src/lasuite/malware_detection/backends/filescanner.py`, `SCAN_ERROR_CODE`).

The consequence is not the same in the two apps:

- **Docs deletes the file.** Its callback (`lsn-docs`, `src/backend/core/malware_detection.py`, lines 40 to 63) treats every status other than SAFE as unsafe. PARTIAL is logged as "could not be fully scanned"; any other status, UNKNOWN included, is logged as "infected with malware". In both cases the callback removes the attachment from the document and deletes the file from storage. For PARTIAL that is intended: a partly scanned file is never trusted (`AlertExceedsMax`). For UNKNOWN, a scanner outage or a worker failure, it destroys a file that was never judged; an outage longer than about 2.5 minutes is enough.
- **Drive marks the item SUSPICIOUS** (`lsn-drive`, `src/backend/core/malware_detection.py`, lines 52 to 88). The item can be recovered by a re-scan. Drive keeps UNKNOWN as "file too large" only for code 413.

These facts come from code reading by lsn-operator and lsn-assist, checked here against the clones. They are not yet seen on the cluster; the `v0.8` gate row F7 was corrected for them.

## Considered options

1. **Patch the `lsn-docs` fork.** On UNKNOWN, keep the file pending or hidden, and log an error, not malware.
2. **Requeue in `lsn-django-lasuite`.** A FAILED record goes back to PENDING, so the periodic job resubmits it. This is the right root fix and a good upstream proposal, but the fork is shared by every app image: each one is rebuilt, which is the last-resort case of [ADR-0022](ADR-0022-single-sign-on-and-global-logout.md).
3. **Documentation only.** The user guide says what happens. The data loss stays.

## Decision

Chosen option 1, "patch the `lsn-docs` fork", because it removes the data loss in the one app that deletes files, without touching the library that every app uses. On UNKNOWN, the file stays in storage and the attachment stays pending or hidden; the event is logged as an error, not as malware. The file is not reported safe either: it stays pending until a verdict comes. **PARTIAL keeps its current behaviour**: the file is removed and deleted, as intended for a partly scanned file. Only UNKNOWN changes.

The patch ships in the `docs-backend` image for `v0.9` (patch `0003`, prepared by lsn-assist). It is proposed upstream later, as a pull request that the user opens by hand ([R6](../rules.md#r6-contributing-upstream-is-a-decision)).

## Consequences

- Good: an outage or a worker failure no longer deletes a user's file. Once a re-scan succeeds, the file becomes READY.
- Good: the two apps no longer disagree on what a failed scan means: it is not a verdict.
- Bad: one more patch of the `lsn-docs` fork to carry until upstream merges it, and one more `docs-backend` image per change.
- Bad: a file whose scan failed stays pending until a re-scan. The user guide must say so ("What a user sees" in the `v0.9` gate).
- Not changed here: Drive still marks the item SUSPICIOUS on UNKNOWN. Its recovery is the re-scan of lsn-operator ADR-0020 (`v0.9`).
- Follow-up:
  - patch `0003` in the `docs-backend` image (lsn-assist);
  - the `v0.9` gate: after a 4-minute outage, the Docs attachment is kept and pending, and a Drive re-scan turns the items READY;
  - the upstream proposal, when the user decides it (R6);
  - lsn-operator ADR-0020 and WP-0010 for the Drive re-scan.
