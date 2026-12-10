# A STARTX Docs backend image: facts and recommendation

Request of `lsn-main` (2026-12-10), after the e2e of lsn-operator. Facts only: no workflow was pushed, no image built, nothing published, no Quay repository created.
Read on 2026-12-10 from the clones (`git`), from Docker Hub (public API, `skopeo inspect`) and from `releases/2027.1.0-alpha.3.yaml` of lsn-operator.

## 1. The problem

`lasuite/impress-backend:v6.1.1` (2026-11-26) hard-codes `SESSION_ENGINE = "django.contrib.sessions.backends.cache"` in `src/backend/impress/settings.py` (line 742 of the tag).
The chart value `oidc.sessionEngine` (C1 of WP-0013) sets the environment variable, which this image never reads. The back-channel logout of django-lasuite then refuses the call with
HTTP 400 ("requires database-backed sessions", `lasuite/oidc_login/views.py:598`).

The setting is made configurable by `55686336` "support back-channel logout" (René Fischer, committed 2026-11-27, one day after v6.1.1). It is in upstream `main` and in our `devel`, in no release.

**A second gap, found while reading the same code:** the back-channel view validates the `iss` claim of the logout token against `settings.OIDC_OP_URL`
(`views.py:376`, `essential: True`). Docs v6.1.1 already reads that setting (`OIDC_OP_URL`, line 914), but **no chart sets it** (`grep` finds no `OIDC_OP_URL` in `src/helm` of lsn-docs, lsn-drive and lsn-messages): the `keycloak` preset
writes the `OIDC_OP_*_ENDPOINT` variables only (read in the Drive `drive.oidc.env` helper, line 434 onwards), and lsn-operator does not set it in `releases/` or `internal/`.
Once the engine is fixed, the e2e will meet this one next: the `iss` of Keycloak is the realm URL, the same value as `oidc.issuer`. It does not depend on the image, so it is a chart (or operator values) fix for C1, to decide with the engine fix.

## 2. Docs: what `devel` is

- `devel` contains `upstream/main` entirely (checked with `merge-base --is-ancestor`), plus 19 commits of ours. Those 19 touch `src/helm`, `.github` and `CHANGELOG.md` only:
  **the backend source of `devel` is exactly the backend source of upstream `main`** (`bce5a10dd`, 2026-12-09 12:17).
- v6.1.1 → `main`: 52 commits, 146 files, 16 of them in the backend.
- Upstream has not tagged anything after v6.1.1 (tags: `v6.1.1`, `v6.1.1-preprod`).
- The fork `startxfr/lsn-docs` has **no `v6.1.1` tag on GitHub** (`git ls-remote --tags origin`): only `main` and `devel` exist there (ADR-0019).

### Migrations and breaking changes, v6.1.1 → upstream `main`

| Area | Result |
|---|---|
| Django migrations (`core/migrations`) | **none**, in `main` and in `devel` |
| Python dependencies | `django-lasuite[all]==1.2.0` unchanged; only Django 5.2.17 → 5.2.20 in `uv.lock` |
| New environment variables (all optional) | `SESSION_ENGINE`, `OIDC_USERINFO_ESSENTIAL_CLAIMS`, `POSTHOG_CAPTURE_PAGEVIEW`, and for the frontend `FRONTEND_CSP_MODE`, `FRONTEND_CSP_POLICY` |
| Renamed setting | `USER_OIDC_ESSENTIAL_CLAIMS` → `OIDC_USERINFO_ESSENTIAL_CLAIMS`, the old name still read ("retrocompatibility"). Neither chart nor operator sets either |
| Behaviour change | essential claims are now **enforced** when set (fix `e5df7cbdd`); with the default `[]` nothing changes |
| API | favorites can be ordered (new parameter, compatible); the media auth refuses the attachments of a deleted doc to non-owners (security fix `0664ab3e5`); the AI user rate limit honours `NUM_PROXIES` |
| `AI_BOT.name` | the backend now sends `null` and the **frontend translates it** (`d9f2095c6`). With the v6.1.1 frontend the name is `null`; visible only if the AI feature is on (not checked in our values) |
| New management command | `migrate_users_to_accounts` (needs django-lasuite 1.2.0 and `OIDC_OP_URL`); nothing in the chart runs it |
| Chart | upstream changes one file (`backend_cronjob_list.yaml`, a pod label), which `devel` already carries in its own form |
| `yhub` server | `@y/hub` 0.10.1 → 0.11.0 and a fix that seeds legacy documents as a row (`a0a252c79`); the backend side of the collaboration is not touched in the diff |
| Frontend image | the nginx entrypoint changes: `/docker-entrypoint.sh` renders `/tmp/impress/default.conf` (CSP, report-only by default) from a template; the chart sets no `readOnlyRootFilesystem`, so `/tmp` is writable, but this has **not been run on the SNO** |

## 3. Docs: matching images upstream

Docker Hub `lasuite/impress-{backend,frontend,y-provider,yhub}`: each has a tag `main` (a multi-architecture index, amd64 and arm64) rebuilt on every push, and a tag `v6.1.1`.
All four `main` images carry the label `org.opencontainers.image.revision=bce5a10dddea6eb9408ab4e5835810d8d705d49a`, the current head of upstream `main`, so they match each other and the backend of `devel`.
`main` moves: a Suite release must pin the digest. Digests read on 2026-12-10 (index digests):

| Image | `main` | `v6.1.1` (alpha.3 pin) |
|---|---|---|
| impress-backend | `sha256:08b237f7eca7432041dcba38786ceacde032e4b6dcafea62b2cb01a268a6e7af` | `sha256:68d5b45dba3080647da9617d4b3ab4176a6976c115ff29105dac6ac4ca0fea77` |
| impress-frontend | `sha256:1f03fc87e1935122dab7d26a8ee00b03904a103fc76a8f234ebd0f3b6eed24e8` | `sha256:d22ae3b1681da037639359144d73b53ac212fad63c5d1cf76cb561bc3f1726f3` |
| impress-y-provider | `sha256:f2d4920780711ac0cb4b24479a604645639255712f5b8093fa6dc393bbf2e165` | `sha256:f4322509364a2b06b0b90d630f68aaac29f8ff8575056b039b206f9aa4eb1385` |
| impress-yhub | `sha256:b31456acc7de57f786c1def0896a2ee9ad59f6d096338189228ddecd382eb796` | `sha256:99f1f0fddf1af849deaf0d71c86a867d0f509842a2141199c21b52b2ef8b1522` |

## 4. The two bases

| | (a) build from `devel` | (b) v6.1.1 + cherry-pick of `55686336` |
|---|---|---|
| Backend content | upstream `main` (52 commits after v6.1.1, none released) | the released v6.1.1 plus 9 lines of `settings.py` (the commit also touches `CHANGELOG.md`, `documentation/env.md`, `env.d/development/common`) |
| Method | same as `drive-backend` and `messages-backend`: workflow on `devel`, tag `<chart version>-startx.N`, nothing else to keep | needs a base that is not `devel`. The fork has no `v6.1.1` tag and ADR-0019 allows only `main` and `devel` there. Workable without a new ref: a patch file committed on `devel` and a workflow that checks out `suitenumerique/docs` at `v6.1.1` (a public read, rule R1 forbids only writes) and applies it |
| Does it apply? | nothing to apply | **yes, cleanly** on v6.1.1, tested in a temporary worktree (the CHANGELOG merged automatically) |
| Migrations | none | none |
| Frontend, y-provider, yhub | to match, move all three to the `main` digests above (the v6.1.1 ones should work with the `main` backend, since the diff shows no change on the backend side of the collaboration, except `AI_BOT.name` null; they lack the yhub 0.11 fix; not run) | stay on the v6.1.1 digests of alpha.3: nothing changes, all upstream-released |
| Also brings | the security fix `0664ab3e5` (attachments of deleted docs), Django 5.2.20, the essential-claims fix | none of them; each can be cherry-picked on top if wanted (not tested) |
| Image tag | `6.1.1-startx.N`, which would be misleading: the content is `main`, as for Drive (below) | `6.1.1-startx.N`, accurate |
| When upstream releases | nothing to do | drop the patch, return to the upstream image if the release includes the setting (it will: it is in `main`) |
| Untested surface on the SNO | backend `main`, frontend `main` (new nginx entrypoint), yhub 0.11 | the settings line only |

The build itself is the same in both: target `backend-production` of the root `Dockerfile`, `--build-arg DOCKER_USER=1001:127`, as upstream's `docker-hub.yml` and as our `startx-images-quay.yml` of Drive.
Prerequisite for both, and the user's: a public Quay repository `quay.io/startx_lsn/docs-backend` (repositories of the org are public and created by hand, like `drive-backend`).

## 5. Drive: the same question

- `drive-backend:1.2.0-startx.1` was built from commit `91e49d02` (its label `org.opencontainers.image.revision`), on `devel`. It is **ahead of v1.2.0**: `devel` is 57 commits after the tag, 39 of them upstream (`main`, head `a50d21e0`, 2026-12-09), 18 ours.
- Migrations v1.2.0 → `main` and `devel`: **none**.
- The 39 upstream commits are: security and behaviour fixes in the backend (readable parents of the search results, owner invitations, duplicate in a read-only folder, WOPI cache namespace, `nb_accesses` invalidation, Django 5.2.20, dependency pins), and frontend dependency upgrades (TypeScript 6, jest 30, i18next 27, `next-i18next` removed, vite, ui-components 2.0.1), the file-extension fix, the accessibility fix of the search filters, and agent and contribution documents.
  `django-lasuite` stays at the same version (the lock changes only transitive packages).
- The `v1.2.0` frontend with this backend: the API changes are restrictions (shorter `parents` list for hidden ancestors, abilities of an owner invitation, the duplicate target) and no endpoint or field is added or removed, so the frontend reads them through the `abilities` and `parents` it already has. **Judged safe from the diff; not run.**
  The `main` frontend would add only dependency upgrades and two small fixes, with a lot of lockfile churn and no feature the backend needs: **keep `drive-frontend:v1.2.0`**, no need for the `main` digest.
- To be said plainly: the tag `1.2.0-startx.1` hides that the content is `main` of 2026-12-09. The same would hold for Docs under (a).

## 6. Recommendation and estimate

**Docs: (b), the released v6.1.1 plus the cherry-pick.** It changes the least (9 lines in a settings file), keeps the four images of alpha.3 matched and released, adds no untested surface (frontend nginx entrypoint, yhub 0.11) to the v0.6 gate, and the tag says what is inside.
The patch is short-lived: it disappears with the next upstream release. (a) is the better choice only if the team wants the security fix `0664ab3e5` and Django 5.2.20 now; (b) can carry them as extra patches, or the next suite release can move to (a) or to the upstream release.
Under (a) the order of work is the same, plus a gate run with the `main` frontend, y-provider and yhub.

For Drive nothing to do: keep `drive-backend:1.2.0-startx.1` and `drive-frontend:v1.2.0`, and say in the release comment that the backend is `main` of 2026-12-09.

| Step | Who | Estimate |
|---|---|---|
| Create the public Quay repository `startx_lsn/docs-backend` | user | 5 min |
| (b) patch file, workflow `startx-images-quay.yml` in lsn-docs (checkout of v6.1.1, `git apply`, build, push, summary), local test of the build and of `SESSION_ENGINE` in the image | lsn-assist | 1.5 to 2 h |
| First push to `devel` (after review), run of the workflow, read the digest | lsn-main / user, lsn-assist | 30 min, mostly the build |
| Pin in the suite release (a new `alpha.N` if alpha.3 is already published) and the chart default if wanted | lsn-operator | 30 min |
| `OIDC_OP_URL` in the keycloak preset of the three charts, with tests | lsn-assist | 1 to 1.5 h |
| Re-run of the back-channel e2e on kind, then the SNO | lsn-operator, lsn-assist | 1 h |
| (a) instead: same workflow without the patch, plus a gate run with the three `main` images | | about 2 h more |

Total for (b): about half a day including the `OIDC_OP_URL` fix, three quarters of it waiting for reviews and builds. Not started: it waits for the answer of the user (Quay repository, base).
