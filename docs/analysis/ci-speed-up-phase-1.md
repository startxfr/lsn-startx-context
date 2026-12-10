# CI speed-up of lsn-operator, phase 1

Written 2026-12-10 by lsn-documentaliste from figures sent by lsn-assist, for lsn-main's review. The figures were read from the
GitHub API with a read-only script; nothing was re-run for this page. Runner-minutes are the sum of the jobs; wall clock is
the time of the whole push. Identity, the split of the identity job, is item 5 and is left to lsn-operator's step S5b.

## Results

| Measure | Before, `d2e131d` | After, `f7ba34b` |
|---|---|---|
| Queue before a job starts (the six e2e jobs) | 4 to 5 min | 3 to 6 s |
| Runner-minutes of the five e2e jobs other than identity | 42.4 | 20.1 |
| Runner-minutes of the new image job | not there | 4.1 (3.5 on the first run, cache cold) |
| Runner-minutes of the e2e workflow, total | 58.8 (six jobs) | 24.2 (five jobs and the image job; identity not comparable) |
| Change on the five jobs themselves | | about 53 % less |
| Wall clock of the whole push | 20.7 min | not read |
| Identity job (e2e) | 16.4 min | 31.3 min, failed: not comparable (see below) |

The per-job figures are rounded to 0.1 min. Unrounded, the five jobs sum to 20.1 min, and with the image job (4.1) the total is 24.2.
The image job did not exist before, so the saving on the five jobs (20.1 against 42.4) is the fair comparison.

## Per job (minutes)

| Job | Before, `d2e131d` | After, `f7ba34b` |
|---|---|---|
| opensearch | 9.3 | 4.8 |
| providers | 9.2 | 4.3 |
| docs | 11.2 | 6.4 |
| api | 6.0 | 2.2 |
| other | 6.8 | 2.2 |
| image (new job) | not there | 4.1 (3.5 on the first run, cache cold) |
| identity | 16.4 | 31.3, failed |

## Other workflows (runner-minutes)

| Workflow | Before, `d2e131d` | After, `f7ba34b` |
|---|---|---|
| Lint | 2.2 | 2.2 |
| Tests | 3.4 | 4.1 |
| OLM | 8.4 | 9.6 (6.2 wall) |
| govulncheck | 0.7 | 0.8 |
| Secret scan | 0.1 | 0.2 |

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
- **Identity** is still one job of about 31 min on the failed run. Its target is about 15 min (lsn-main). Step S5b splits it.

## Why the queue was long

- **Cause:** the limit of 20 concurrent jobs for the account, filled by lsn-operator alone. Between 17:28 and 17:34, exactly 20
  jobs ran and 5 to 21 waited. Pushes `8218421`, `6967c50` and `d2e131d` landed within about one minute: about 36 jobs for 20 places.
  No other startxfr repository had a workflow running.
- **Remedies:** the concurrency commit `f4ce134`, and pushing a series of commits as one push.

## Cancelled run

The E2E run of `e0b9e16` was cancelled when `f7ba34b` arrived nine minutes later. The jobs opensearch, docs and identity ended
`cancelled`. The run had already spent 29.4 runner-minutes.

## To measure

No figure below is measured yet. lsn-assist will send them when they exist.

| Measure | Expected | Status |
|---|---|---|
| A docs-only push: only lint, secret scan and govulncheck run | about 3 runner-minutes | to measure |
| A clean code push, image cache warm | not estimated | to measure |

## Sources

GitHub API, read-only. Runs: `48604442141` (the push `d2e131d` and its other workflows) and `48617040903` (the E2E run of
`f7ba34b`). Commits of lsn-operator: `d2e131d`, `d71b76e`, `f4ce134`, `6c5ec4d`, `0b38083`, `e0b9e16`, `f7ba34b`.
