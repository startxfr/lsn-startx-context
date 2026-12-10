# CI speed-up of lsn-operator, phase 1

Written 2026-12-10 by lsn-documentaliste from figures sent by lsn-assist and lsn-main, for lsn-main's review. The figures were
read from the GitHub API with a read-only script; nothing was re-run for this page. Runner-minutes are the sum of the jobs.
The wall clock is the time of the workflow, or of the whole push where the row says so.

Item 5 of the speed-up, the split of the identity job, was **not done**: the identity job stays one job (lsn-main decision),
about 15 min on a green run.

## Results

| Measure | Before, `d2e131d` | After, run `f7ba34b` | After, green run `efbdb6e` |
|---|---|---|---|
| Queue before a job starts (six e2e jobs) | 4 to 5 min | 3 to 6 s | not read |
| Runner-minutes, five e2e jobs other than identity | 42.4 | 20.1 | 24.1 |
| Change on those five jobs | | about 53 % less | about 43 % less |
| Runner-minutes, new image job | not there | 4.1 (3.5 on the first run, cache cold) | 3.9 |
| Identity job (e2e) | 16.4 min | 31.3 min, failed: not comparable | 15.4 min |
| Wall clock | 20.7 min (the whole push, all workflows) | not read | 19.4 min (the E2E workflow, 20:30:03 to 20:49:26) |

Notes:

- The five jobs of the green run add up to 24.1. With the image job (3.9), the e2e total is 28.0, about 34 % less than the
  42.4 of the five jobs before.
- Run `f7ba34b` is not the reference. Its image job ran with a cold cache, and its identity job failed because the
  FileScanner did not start in kind (fixed in chart `startx.4`). The first fully green run is `efbdb6e`, with the cache warm.
- The docs job is 10.5 min in the green run, close to its 11.2 min before: its specs dominate, not the build (lsn-main).
  It was 6.4 min in run `f7ba34b`; the cause of the difference is not measured.
- The 53 % saving of run `f7ba34b` is kept for the record only. The green run gives the 43 % figure.

The per-job figures are rounded to 0.1 min. Unrounded, the five jobs of `f7ba34b` sum to 20.1 min.

## Per job (minutes)

| Job | Before, `d2e131d` | After, run `f7ba34b` | After, green run `efbdb6e` |
|---|---|---|---|
| opensearch | 9.3 | 4.8 | 5.0 |
| providers | 9.2 | 4.3 | 4.3 |
| docs | 11.2 | 6.4 | 10.5 |
| api | 6.0 | 2.2 | 2.3 |
| other | 6.8 | 2.2 | 2.0 |
| image (new job) | not there | 4.1 (3.5 on the first run) | 3.9 |
| identity | 16.4 | 31.3, failed | 15.4 |

## Other workflows (runner-minutes)

| Workflow | Before, `d2e131d` | After, run `f7ba34b` |
|---|---|---|
| Lint | 2.2 | 2.2 |
| Tests | 3.4 | 4.1 |
| OLM | 8.4 | 9.6 (6.2 wall) |
| govulncheck | 0.7 | 0.8 |
| Secret scan | 0.1 | 0.2 |

The green run's other workflows are not read.

## The identity job before the change (`d2e131d`)

Measured from the log timestamps of the reference run (job `149359314142`), in seconds from the start of the job.

| Phase | From to (s) | Duration (s) | Removed by phase 1 |
|---|---|---|---|
| Job setup, checkout, Go and kind installation | 0 to 14 | 14 | no |
| kind cluster creation | 14 to 47 | 33 | no |
| Manifests, generate, fmt, vet and compile of the test | 47 to 192 | 145 | **yes** |
| BeforeSuite: operator image build | 192 to 320 | 128 | **yes** |
| BeforeSuite: load into kind | | 2 | no |
| BeforeSuite: deploy | 322 to 363 | about 41 | no |
| Specs (10), including the wait for the operator to be ready | 363 to 978 | about 615 | no |
| **Total** | | **978 (16.3 min; the API gives 16.4)** | **273 s, 4.5 min** |

BeforeSuite takes 171 s in all (192 to 363). The 786 s that Ginkgo reports as the run of the suite is BeforeSuite plus the
specs, so it is not the duration of the specs alone.

## What changed (lsn-operator, all pushed)

| Commit | Change | Effect |
|---|---|---|
| `d71b76e` | `paths-ignore` for `docs/**` and `**/*.md` on the E2E, OLM and Tests workflows. Tests still runs for `docs/reference/api.md`. | A docs-only push runs no e2e or OLM job. |
| `f4ce134` | Concurrency per workflow and ref: a newer push cancels the older run, except on `main` and on tags. | An old push no longer holds places in the account queue. |
| `6c5ec4d` | One `image` job builds the operator image (buildx, GitHub Actions layer cache). The six e2e jobs load it with `docker load` and `E2E_IMAGE` (lsn-operator `0b38083`). | The image is built once per run, not in each job. |
| `e0b9e16` | `E2E_PREPARE` and `DEPLOY_PREPARE` in the Makefile, empty in the e2e job. The jobs no longer run manifests, generate, fmt and vet, nor rebuild controller-gen. | Lint and tests already do it, and the tests check that the generated files are committed. |

Not changed:

- **Image pulls** were measured: 0 to 18 s each, in the background. They do not dominate, so no image cache was added to the jobs.
- **Identity** is kept as one job (lsn-main decision): about 15 min on a green run, 15.4 min in `efbdb6e`. Splitting it is not planned.

## Why the queue was long

- **Cause:** the limit of 20 concurrent jobs for the account, filled by lsn-operator alone. Between 17:28 and 17:34, exactly 20
  jobs ran and 5 to 21 waited. Pushes `8218421`, `6967c50` and `d2e131d` landed within about one minute: about 36 jobs for 20 places.
  No other startxfr repository had a workflow running.
- **Remedies:** the concurrency commit `f4ce134`, and pushing a series of commits as one push.

## Cancelled run

The E2E run of `e0b9e16` was cancelled when `f7ba34b` arrived nine minutes later. The jobs opensearch, docs and identity ended
`cancelled`. The run had already spent 29.4 runner-minutes.

## To measure

| Measure | Expected | Status |
|---|---|---|
| A docs-only push: only lint, secret scan and govulncheck run | about 3 runner-minutes | to measure |
| A clean code push, image cache warm | not estimated | measured: green run `efbdb6e`, see the results |

## Sources

GitHub API, read-only. Runs: `48604442141` (the push `d2e131d` and its other workflows), `48617040903` (the E2E run of
`f7ba34b`), `48640571653` (the first fully green E2E run, commit `efbdb6e`, cache warm). Job `149359314142` is the identity
job of `d2e131d`. Commits of lsn-operator: `d2e131d`, `d71b76e`, `f4ce134`, `6c5ec4d`, `0b38083`, `e0b9e16`, `f7ba34b`, `efbdb6e`.
