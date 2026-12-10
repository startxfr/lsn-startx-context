# Which workflow builds which image or chart, from which ref

Rule of thumb: **before counting on a published image or chart to carry a change of `devel`, find its row here.** Read on 2026-12-10 from `.github/workflows/` of each fork.
Lesson behind this page: the Docs backend image is built from the upstream tag v6.1.1 plus patch files, not from `devel`, so the first S1 push (webhook route,
`SECURE_REDIRECT_EXEMPT`) was in the Docs chart and `devel` but not in the image (found on 2026-12-10, fixed by patch 0002).

Common to every row: workflows run on `startxfr/*` only (guard `github.repository`), publish to `quay.io/startx_lsn`, and tag `<version>-startx.<run number>` (ADR-0017).
The run number counts the runs of **that workflow**, so two artifacts of the same version have different `startx.N`. A run is triggered by a push to `devel` that touches the listed paths:
a change outside them publishes nothing. The digest is read from the run summary, never assumed from the tag.

## lsn-docs

| Artifact | Workflow | Source built | Triggered by paths | Version base |
|---|---|---|---|---|
| chart `charts/docs` | `startx-chart-oci.yml` | `devel`, `src/helm/impress` | `src/helm/impress/**` | `version` of `Chart.yaml` |
| image `docs-backend` | `startx-docs-backend-quay.yml` | **upstream tag v6.1.1 (by commit) plus `.github/startx/docs-backend/*.patch`**, target `backend-production` | the patch folder and the workflow only: **`src/backend/**` of `devel` does not trigger it and is not built** | `6.1.1` |
| frontend, y-provider, yhub | none | upstream images `lasuite/impress-*` on Docker Hub, pinned by digest in the suite release | | |

A backend change in `devel` reaches the image only as a patch file in that folder.

## lsn-drive

| Artifact | Workflow | Source built | Triggered by paths | Version base |
|---|---|---|---|---|
| chart `charts/drive` | `startx-chart-oci.yml` | `devel`, `src/helm/drive` | `src/helm/drive/**` | `version` of `Chart.yaml` |
| image `drive-backend` | `startx-images-quay.yml` | `devel` at the pushed commit (label `org.opencontainers.image.revision`), target `backend-production` | `src/backend/**`, `Dockerfile`, `docker/**`, `src/helm/drive/Chart.yaml` | `version` of `Chart.yaml` |
| frontend | none | upstream `lasuite/drive-frontend` | | |

## lsn-messages

| Artifact | Workflow | Source built | Triggered by paths | Version base |
|---|---|---|---|---|
| chart `charts/messages` | `startx-chart-oci.yml` (tests: `startx-chart-test.yml`, also on pull requests) | `devel`, `src/helm/messages` | `src/helm/messages/**` | `version` of `Chart.yaml` |
| image `messages-backend` | `startx-images-quay.yml` | `devel` at the pushed commit, target `runtime-prod` of `src/backend/Dockerfile` on the base `deploy/python-uv` | `src/backend/**`, `deploy/python-uv/**`, `src/helm/messages/Chart.yaml` | `appVersion` of `Chart.yaml` |
| frontend, pymta | none | upstream images on `ghcr.io/suitenumerique` | | |

## lsn-file-scanner

| Artifact | Workflow | Source built | Triggered by paths | Version base |
|---|---|---|---|---|
| chart `charts/file-scanner` | `startx-chart-oci.yml` (job `test` also on pull requests, job `publish` on `devel` only) | `devel`, `deploy/helm/file-scanner` | `deploy/helm/file-scanner/**`, `pyproject.toml` | `version` of `pyproject.toml` |
| scanner, worker image | none | upstream `ghcr.io/suitenumerique/file-scanner` (chart default, tag = appVersion) | | |
| clamav, exav, redis | none | `clamav/clamav`, `ghcr.io/sylvinus/exav`, `redis` (chart defaults) | | |

The chart gets `--version <pyproject version>-startx.<run>` and `--app-version <pyproject version>` in CI: `Chart.yaml` in the repository says `0.1.1`, the published chart says `0.6.0`, and the default scanner image tag follows the published appVersion.
To pin an image by digest, set `image.digest` (also `clamav.image.digest`, `exav.image.digest`, `redis.image.digest`; chart `0.6.0-startx.2` and later), not `image.tag`: the version label cannot hold a digest.

`scanner-ghcr.yml` is upstream's and runs on `main`; since 2026-12-10 its job is guarded with `github.repository == 'suitenumerique/file-scanner'`, so promoting `devel` to `main` does not push to ghcr.

The `test` job of the scanner chart also starts the real scanner image with the default ConfigMap (`tests/start.sh`) and a real clamd with the chart's entrypoint (`tests/clamd-limits.sh`), so a default that the scanner refuses, or a clamd limit that reports a file as clean, fails the run before anything is published.

## Which published version carries what (state of 2026-12-10, suite release alpha.8)

Read before pinning: an older tag of the same artifact exists on Quay and is **not** equivalent.

| Artifact | Pinned by alpha.8 | Older tags to avoid, and why |
|---|---|---|
| chart `file-scanner` | `0.6.0-startx.4` | `startx.1`: the default `MAX_URL_SIZE` is refused by the scanner, which never starts. `startx.2`: adds `image.digest`, still the bad default. `startx.3`: seeds the ClamAV database from the image, still the bad default (alpha.7 overrides it). `startx.4`: the default is fixed, a clamd limit is a detection (`AlertExceedsMax yes`), and two start tests run in CI. |
| image `docs-backend` | `6.1.1-startx.2` | `6.1.1-startx.1` has the session-engine patch only: no file-scanner webhook route and no `SECURE_REDIRECT_EXEMPT` (patch 0002 of `.github/startx/docs-backend/`). |
| image `drive-backend` | `1.2.0-startx.2` | `1.2.0-startx.1` was built before the webhook route and the redirect exemption. |
| chart `docs`, `drive` | `6.1.1-startx.13`, `1.2.0-startx.7` | Earlier charts have no `malwareDetection.fileScanner` values. |

Pin charts and images by digest, never by tag: the tag says the run number, not the content.

## Forks with no STARTX workflow

`lsn-meet`, `lsn-people`, `lsn-conversations`, `lsn-django-lasuite`: nothing is published from them. No chart or image of theirs is built by a STARTX workflow.
`lsn-django-lasuite` is a library: a change there is built into the image of every app that pins it (ADR-0022).

## Checks before relying on an artifact

1. Find its row: is the source `devel`, or an upstream ref plus patches?
2. Did the push touch the trigger paths? If not, no run exists, whatever the commit says.
3. Read the revision or base label of the image (`skopeo inspect`) and compare it with the commit that holds the change.
