# Other repositories: maturity and deployability

This page extends the [repository map](../la-suite-numerique-map.md) with activity data and Helm maturity
for the repositories that have no STARTX fork yet.

- Date: 2026-12-07.
- Sources: `gh api` (GET only), shallow clones (no code run), Helm indexes, and HTTP checks of the
  production hostnames.
- "90d" means commits on the default branch since 2026-09-08.

## Corrections to the repository map

- **`calendars` and `contacts` moved to `suiteterritoriale`**, like `messages`.
- **`suiteterritoriale` has 10 repositories**: messages, calendars, contacts, **ansible**, **deploycenter**,
  helpcenter, home, domain-parking, dashlord, and nodejs-buildpack (a fork).
  - [`ansible`](https://github.com/suiteterritoriale/ansible) (collection 0.8.1) deploys these apps as
    **rootless Podman on Debian**: drive, docs, meet, messages, projects, transfers, file-scanner,
    conversations, contacts and keycloak.
  - `deploycenter` is the ANCT operator portal and the entitlements backend.
- **The `file-scanner` chart is published as OCI**: `oci://ghcr.io/suitenumerique/charts/file-scanner`
  0.6.0. The map wrongly says "in source".
- **`calc` is dormant**: its last commit dates from 2025-06-03.
- **`livekit-sip`**: `main` only mirrors upstream. The real work is on the `sip-video-v2` branch.
- **In production** (HTTP 200 on 2026-12-07):

  | Operator | Apps |
  |---|---|
  | DINUM | docs, visio (meet), fichiers (drive), transcripts (dictaphone) |
  | ANCT | docs, fichiers, messages, visio, projets, transferts, calendriers |

  Neither find nor menshen is publicly exposed. DINUM's "Messagerie" is Open-Xchange, not `messages`.

## Helm maturity scale

| Score | Meaning |
|---:|---|
| 1 | No chart |
| 2 | Chart in source, dev-only, or a published skeleton |
| 3 | Published and versioned, but thin |
| 4 | Published, hardened, documented and used in production |
| 5 | Same as 4, plus tested on OpenShift. **No repository reaches 5.** |

## Survey

| Repo | Role | Product maturity | Last commit | Releases | 90d | Helm | 1–5 | OpenShift risks | Serves |
|---|---|---|---|---|---:|---|:-:|---|---|
| find | Cross-app search | beta | 2026-12-03 | 0 | 61 | `find` 0.0.4 | 3 | `securityContext: null`; the OpenSearch chart has a privileged sysctl init container | docs, drive |
| menshen | OAuth 2.0 token exchange (RFC 8693) | beta, solid | 2026-11-27 | v0.7.0 | 92 | `menshen` 0.2.0 | 3 | Good: `runAsNonRoot` without a fixed UID | find, meet |
| file-scanner | Antivirus REST service (ClamAV, exav, JCOP) | production at ANCT | 2026-12-01 | v0.6.0 | 19 | **OCI** 0.6.0 | **4** | Pinned UIDs 65532 and 100/101 (null them in values). ClamAV is amd64-only, needs a 2 GiB PVC and freshclam egress | transfers; docs/drive optional |
| dictaphone | Recording transcription | **production at DINUM** | 2026-12-07 | v0.19.0 | 307 | `dictaphone` 0.8.2 | 4 | UID 10000 in values; nginx `auth-url` media | docs; needs meet summary + whisperx |
| calc | Spreadsheet prototype | dormant | 2025-06-03 | 0 | 0 | copy of the docs chart, unpublished | 2 | Docs pattern | – |
| hub | Chat, meet and drive on Matrix | experimental | 2026-11-23 | v0.2.0 | 322 | `hub` 0.0.2 | 2 | Needs Matrix (Synapse, MAS, Element) | meet, drive |
| accounts | OIDC provider between ProConnect and the apps | prototype | 2026-12-02 | v0.7.0 | 152 | `accounts` 0.3.0 | 3 | OK | identity, long term |
| calendars (ST) | Calendar on SabreDAV | beta, live at ANCT | 2026-12-03 | v0.2.0 | 64 | none | 1 | **SabreDAV runs php-apache as root on :80**: rebuild the image or use `anyuid` | messages |
| contacts (ST) | Shared contacts, CardDAV | early | 2026-12-02 | 0 | 51 | none | 1 | Distroless nonroot (good) | messages, docs |
| transfers | Large file transfer | **production at ANCT** | 2026-12-03 | v0.6.1 | 47 | none | 1 | Distroless nonroot (good) | drive |
| projects | Kanban (Planka v1 derivative) | **production at ANCT** | 2026-12-04 | v1.4.0 | 43 | none | 1 | `USER node`, port 1337; needs a PVC or S3 | standalone |
| meet-whisperx | WhisperX ASR API | production component | 2026-10-06 | tag v1.2.0 | 5 | none | 1 | GPU (CUDA 12.8) | meet, dictaphone |
| meet-kyutai-moshi-stt | Live subtitles STT | dormant | 2025-12-22 | – | 0 | none | 1 | GPU, RunPod-oriented | meet |
| livekit-sip | SIP video fork | experimental | 2026-12-04 (branch) | tags `-sip-video` | 74 | none | 1 | UDP SIP and RTP, host networking, runs as root | meet |
| roomkit-visio | SIP room-system gateway | dormant | 2026-05-20 | 0 | 0 | none | 1 | Host ports and UDP ranges: **not a fit** for OpenShift | meet |
| drive-migrator | Resana to Drive migration | production tool | 2026-12-07 | v0.15.0 | 144 | in source 0.8.10 | 2 | **`runAsUser: 1001` hard-coded in a template** | drive |
| helm-dev-backend | Test infrastructure | dev tool | 2026-10-15 | – | 18 | `dev-backend` 0.0.17 | 2 | Never for production | kind/CI |
| integration | Waffle menu, widgets | production | 2026-11-23 | npm 1.0.3 | 5 | none (static) | n/a | Nothing to deploy: hide the waffle or use the hosted one | all frontends |
| django-lasuite | Common Django library | production | 2026-12-07 | v1.2.1 | 53 | n/a | n/a | Built into the images; watch for version skew | 15 backends |

## Needed for the Docs + Drive + Messages MVP

| Component | Status | Why |
|---|---|---|
| PostgreSQL, Redis, S3, OIDC (Keycloak) | **mandatory** | All three products need them |
| y-provider, yhub | **mandatory** | Part of the docs chart |
| OpenSearch | **mandatory for Messages** | Thread indexing is on by default |
| file-scanner | **recommended** | Docs and Drive default to `DummyBackend`; this chart is the easiest to run on OpenShift |
| find, menshen | optional, wave 2 | `SEARCH_INDEXER_CLASS` defaults to `None`; menshen is only needed by find and meet |
| Collabora / OnlyOffice | optional, wave 3 | Office editing in Drive |
| integration, deploycenter, calendars, contacts | not needed | – |
| Messages chart | **missing** | [WP-0006](../../wp/WP-0006-messages-helm-chart.md) |
