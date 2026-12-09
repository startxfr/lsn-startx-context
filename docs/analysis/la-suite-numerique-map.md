# La Suite numérique: repository map

Snapshot of 2026-12-07, built from a shallow clone of the 46 public repositories
of [github.com/suitenumerique](https://github.com/suitenumerique). Relations come
from each repository's `pyproject.toml`, `package.json`, `settings.py` and
`Chart.yaml`, not from the READMEs alone. Stars and versions are those of that day.

> **Update 2026-12-07**: `calendars` and `contacts` have also moved to `suiteterritoriale`,
> the `file-scanner` chart is published as OCI (`oci://ghcr.io/suitenumerique/charts/file-scanner`),
> and `calc` is dormant since 2025-06. Activity, Helm maturity and OpenShift readiness of every
> repository: [openshift-readiness/](openshift-readiness/README.md).

> `suitenumerique/messages` has since moved to
> [`suiteterritoriale/messages`](https://github.com/suiteterritoriale/messages)
> (GitHub redirects the old URL). Both organisations are upstream for STARTX
> (see [ADR-0002](../adr/ADR-0002-upstream-scope-and-fork-model.md)).

## Key findings

- **46 repositories**: 5 forks of third-party projects, 1 archived.
- **No umbrella repository.** Nothing builds or deploys the whole suite. What
  holds it together is a set of shared libraries and common conventions (OIDC,
  PostgreSQL, Redis, S3, the same repository layout).
- **`django-lasuite` is the keystone**: 15 Django backends import it. The STARTX fork `lsn-django-lasuite` is cloned in the
  workspace to read how the apps implement OIDC; a change there is a last resort, since it means rebuilding every app image
  (user decision of 2026-12-09, [ADR-0022](../adr/ADR-0022-single-sign-on-and-global-logout.md)).
- **`docs` is the reference product**: 17,025 stars. `calc` is a copy of it (its chart is still
  called `docs`), and its Kubernetes guide is the template for Drive and Conversations.
- **No release train**: each product upgrades the shared libraries on its own schedule
  (`django-lasuite` 0.0.x in messages/transfers/calc, 1.2.x in docs).
- **11 Helm charts published**, but **no chart or helmfile installs the whole suite**.

## Layers

```mermaid
flowchart TB
  subgraph F["Foundation (imported by the products)"]
    DL[django-lasuite]
    UI[ui-kit / cunningham]
    IN[integration]
    MS[menshen]
    FS[file-scanner]
  end
  subgraph P["Flagship products (in production)"]
    docs
    meet
    drive
    messages
    people
  end
  subgraph D["Products in development"]
    find
    conversations
    dictaphone
    calendars
    others["contacts, transfers, hub,<br/>projects, calc, accounts"]
  end
  subgraph S["Satellites"]
    MSAT["meet-whisperx, livekit-sip,<br/>roomkit-visio, kyutai-stt"]
  end
  F --> P
  F --> D
  D -->|plug into| P
  S -->|serve| meet
```

### Foundation

| Repository | Role | Consumers |
|---|---|---|
| [django-lasuite](https://github.com/suitenumerique/django-lasuite) | Common Django library: OIDC login, OIDC resource server, malware detection, configuration, DRF helpers | 15 backends |
| [ui-kit](https://github.com/suitenumerique/ui-kit) | Current UI kit: `@gouvfr-lasuite/ui-components`, `ui-tokens`, `ui-codemod` | docs, drive, messages, calendars, contacts, dictaphone, hub |
| [cunningham](https://github.com/suitenumerique/cunningham) | Historical design system: `@gouvfr-lasuite/cunningham-react`, `cunningham-tokens` | people, conversations, transfers, accounts, projects, calc |
| [integration](https://github.com/suitenumerique/integration) | Cross-app "waffle" menu and headers, widgets, integration website | ui-components, conversations, calc |
| [menshen](https://github.com/suitenumerique/menshen) | OAuth 2.0 Token Exchange server (RFC 8693) + `menshen-client` | meet, find |
| [file-scanner](https://github.com/suitenumerique/file-scanner) | Antivirus scanning service (ClamAV, exav, JCOP), a backend of django-lasuite | docs, drive, conversations, calc (optional) |

`@gouvfr-lasuite/ui-kit` 0.x, still used by several frontends, is the old name of
the kit; `ui-codemod` migrates code to `ui-components`. Drive publishes
`@gouvfr-lasuite/drive-sdk` (used by messages and transfers) and Meet publishes
`@gouvfr-lasuite/visio-sdk` (no consumer in the organisation yet).

## Runtime relations

Who calls whom once deployed (simplified; every Django app also talks to the
OIDC provider, PostgreSQL, Redis and S3).

```mermaid
flowchart LR
  OIDC[(OIDC provider<br/>Keycloak / ProConnect)]
  conversations --> docs
  dictaphone --> docs
  docs --> find
  drive --> find
  find --> menshen
  meet --> menshen
  meet --> LK[(LiveKit)]
  messages --> drive
  transfers --> drive
  calendars <--> messages
  people --> DIM[(dimail mail platform)]
  drive --> WOPI[(Collabora / OnlyOffice)]
  hub --> MTX[(Matrix)]
  find --> OS[(OpenSearch)]
  messages --> OS
```

| From | To | Evidence (setting) |
|---|---|---|
| conversations | docs | `DOCS_BASE_URL` |
| dictaphone | docs | `DOCS_BASE_URL`, `DOCS_INTEGRATION_ENABLED` |
| docs, drive | find | `SEARCH_INDEXER_CLASS` (`FindDocumentIndexer`), `SEARCH_INDEXER_URL` |
| find, meet | menshen | `MENSHEN_URL`, `MENSHEN_SERVER_URL` |
| meet | LiveKit, summary service, meet-whisperx | `LIVEKIT_*`, `SUMMARY_SERVICE_*`, `WHISPERX_BASE_URL` |
| messages | drive, CalDAV, Keycloak admin, OpenSearch | `DRIVE_BASE_URL`, `CALDAV_*`, `KEYCLOAK_*`, `OPENSEARCH_*` |
| calendars | messages | `MESSAGES_API_URL` |
| transfers | drive | `DRIVE_API_URL`, `DRIVE_SDK_URL` |
| people | dimail | `MAIL_PROVISIONING_API_URL` |
| drive | Collabora / OnlyOffice | `WOPI_*` |
| docs, messages, conversations, calc | OpenAI-compatible LLM (e.g. Albert) | `AI_BASE_URL`, `ALBERT_API_URL` |

## Inventory

Grouped by role, then by stars. **Helm**: `published` = installable with
`helm repo add https://suitenumerique.github.io/<repo>/`; `in source` = a chart
exists in the repository but is not published; `none` = no chart.

### Flagship products

| Repository | Role | Stars | Helm |
|---|---|---:|---|
| [docs](https://github.com/suitenumerique/docs) | Real-time collaborative editor (BlockNote, Yjs, yhub, y-provider) | 17,025 | published |
| [meet](https://github.com/suitenumerique/meet) | Video conferencing (LiveKit), AI agents, summary service, visio SDK | 2,526 | published |
| [drive](https://github.com/suitenumerique/drive) | File storage and sharing, WOPI office editing, drive-sdk | 497 | published |
| [messages](https://github.com/suiteterritoriale/messages) | Collaborative inbox with its own MTA, IMAP/PST import, OpenSearch | 218 | none (Compose, Ansible) |
| [people](https://github.com/suitenumerique/people) | "La Régie": teams, mail domains and mailboxes via dimail (chart `desk`) | 146 | published |

### Products in development

| Repository | Role | Stars | Helm |
|---|---|---:|---|
| [conversations](https://github.com/suitenumerique/conversations) | AI assistant (Albert / OpenAI-compatible), reads Docs | 85 | published |
| [projects](https://github.com/suitenumerique/projects) | Kanban project management (ANCT), derived from Planka v1 | 58 | none |
| [find](https://github.com/suitenumerique/find) | Cross-app search on OpenSearch | 35 | published |
| [calendars](https://github.com/suitenumerique/calendars) | Calendar on SabreDAV (CalDAV) | 34 | none |
| [dictaphone](https://github.com/suitenumerique/dictaphone) | Recording transcription, export to Docs | 27 | published |
| [calc](https://github.com/suitenumerique/calc) | Collaborative spreadsheet prototype, copy of the Docs base | 20 | in source |
| [hub](https://github.com/suitenumerique/hub) | Group chat + meet + drive, on Matrix | 7 | published |
| [accounts](https://github.com/suitenumerique/accounts) | User account management (not production-ready) | 4 | published |
| [contacts](https://github.com/suitenumerique/contacts) | Shared contacts service | 3 | none |
| [transfers](https://github.com/suitenumerique/transfers) | Large file transfer, Drive companion | 2 | none |
| [messagerie](https://github.com/suitenumerique/messagerie) | README only, points to dimail (postfix, dovecot, Open-Xchange) on gitlab.mim-libre.fr | 12 | none |

### Foundation

| Repository | Role | Stars | Helm |
|---|---|---:|---|
| [django-lasuite](https://github.com/suitenumerique/django-lasuite) | Common Django library | 68 | – |
| [cunningham](https://github.com/suitenumerique/cunningham) | Historical design system | 60 | – |
| [ui-kit](https://github.com/suitenumerique/ui-kit) | Current UI kit | 37 | – |
| [integration](https://github.com/suitenumerique/integration) | Waffle menu, common headers, widgets | 7 | – |
| [menshen](https://github.com/suitenumerique/menshen) | OAuth 2.0 Token Exchange server and client | 7 | published |
| [file-scanner](https://github.com/suitenumerique/file-scanner) | Antivirus scanning service | 4 | published (OCI) |
| [encryption](https://github.com/suitenumerique/encryption) | Common encryption logic (empty so far) | 1 | – |

### Video and real-time ecosystem

| Repository | Role | Stars |
|---|---|---:|
| [meet-whisperx](https://github.com/suitenumerique/meet-whisperx) | WhisperX transcription API (GPU) used by Meet's summary service | 10 |
| [livekit-sip](https://github.com/suitenumerique/livekit-sip) | Fork: SIP to WebRTC bridge for LiveKit | 8 |
| [media-sdk](https://github.com/suitenumerique/media-sdk) | Fork of the LiveKit media SDK | 3 |
| [e2esdk](https://github.com/suitenumerique/e2esdk) | Fork: SDK for end-to-end encrypted web apps | 3 |
| [roomkit-visio](https://github.com/suitenumerique/roomkit-visio) | SIP room systems and PSTN gateway to LiveKit (Kamailio, rtpengine) | 2 |
| [gallene-deployment](https://github.com/suitenumerique/gallene-deployment) | Docker image and Helm chart for the Galène video server | 2 |
| [meet-kyutai-moshi-stt](https://github.com/suitenumerique/meet-kyutai-moshi-stt) | Kyutai Moshi speech-to-text server (subtitles) | 1 |
| [meet-matting](https://github.com/suitenumerique/meet-matting) | Background segmentation (experimental) | 1 |
| [gallene-sdk](https://github.com/suitenumerique/gallene-sdk) | Galène integration SDK | 0 |

### Infrastructure and tooling

| Repository | Role | Stars |
|---|---|---:|
| [drive-migrator](https://github.com/suitenumerique/drive-migrator) | Resana → Drive file migration (chart in source) | 9 |
| [helm-dev-backend](https://github.com/suitenumerique/helm-dev-backend) | Test-only chart: PostgreSQL, Redis, MinIO or Garage, Keycloak, ds_proxy, c-icap | 4 |
| [buildpack](https://github.com/suitenumerique/buildpack) | Scalingo / Heroku buildpack for the suite's apps | 4 |
| [containers](https://github.com/suitenumerique/containers) | Fork: RunPod image Dockerfiles | 3 |
| [ci](https://github.com/suitenumerique/ci) | Shared GitHub Actions workflows, Renovate preset, Trivy scans | 1 |
| [interop](https://github.com/suitenumerique/interop) | Interoperability resources (dev Keycloak, tutorials) | 0 |

### Documentation and community

| Repository | Role | Stars |
|---|---|---:|
| [hackdays2025](https://github.com/suitenumerique/hackdays2025) | 2025 hackathon on European digital sovereignty | 60 |
| [documentation](https://github.com/suitenumerique/documentation) | Table of the suite's services, licences and doc links | 19 |
| [dev-handbook](https://github.com/suitenumerique/dev-handbook) | Development practices (Python, Docker, Helm, Git) | 18 |
| [.github](https://github.com/suitenumerique/.github) | Organisation profile README | 6 |
| [hackdays](https://github.com/suitenumerique/hackdays) | Hackathon landing page | 4 |
| [docs-website](https://github.com/suitenumerique/docs-website) | Website of the Docs project | 0 |
| [hackathon42](https://github.com/suitenumerique/hackathon42) | Five-day hackathon on the suite's apps | 0 |

### Archived

| Repository | Role | Stars |
|---|---|---:|
| [planka](https://github.com/suitenumerique/planka) | Archived Planka fork, ancestor of projects | 14 |

## Installing the suite on Kubernetes

There is **no official "whole suite" installation**. Each product ships its own
chart and guide; a shared infrastructure is installed first, then the products
one by one.

### Official guides

| Product | Helm repository → chart | Guide |
|---|---|---|
| Docs (reference guide) | `https://suitenumerique.github.io/docs/` → `docs` | [documentation/installation/kubernetes.md](https://github.com/suitenumerique/docs/blob/main/documentation/installation/kubernetes.md) |
| Drive | `https://suitenumerique.github.io/drive/` → `drive` | [docs/installation/kubernetes.md](https://github.com/suitenumerique/drive/blob/main/docs/installation/kubernetes.md) |
| Meet + LiveKit | `https://suitenumerique.github.io/meet/` → `meet`; `https://helm.livekit.io` → `livekit-server` | [prerequisites](https://github.com/suitenumerique/meet/blob/main/docs/self-hosting/kubernetes/prerequisites.md), [helm](https://github.com/suitenumerique/meet/blob/main/docs/self-hosting/kubernetes/helm.md) |
| Conversations | `https://suitenumerique.github.io/conversations/` → `conversations` | [docs/installation.md](https://github.com/suitenumerique/conversations/blob/main/docs/installation.md) |
| People | `https://suitenumerique.github.io/people/` → `desk` | [docs/local_development_kube.md](https://github.com/suitenumerique/people/blob/main/docs/local_development_kube.md) (development) |
| Find, Menshen, Dictaphone, Hub, Accounts | `https://suitenumerique.github.io/<repo>/` | no guide: read `src/helm/*/values.yaml` |
| File-scanner | chart in `deploy/helm/file-scanner` | [chart README](https://github.com/suitenumerique/file-scanner/blob/main/deploy/helm/file-scanner/README.md) |
| Calc | reuses the `docs` chart | [docs/installation.md](https://github.com/suitenumerique/calc/blob/main/docs/installation.md) |
| Messages | no chart ("coming in future releases") | [docs/self-hosting.md](https://github.com/suiteterritoriale/messages/blob/main/docs/self-hosting.md) (Compose, Ansible) |
| Test backends | `https://suitenumerique.github.io/helm-dev-backend` → `dev-backend` | [helm-dev-backend](https://github.com/suitenumerique/helm-dev-backend) (not for production) |

### Installation order

Follows the runtime relations: a service must exist before the ones calling it.

```mermaid
flowchart LR
  A["1. Cluster<br/>ingress-nginx, TLS"] --> B["2. Data<br/>PostgreSQL, Redis, S3"]
  B --> C["3. Identity<br/>OIDC, one client per app"]
  C --> D["4. Shared services<br/>menshen, find + OpenSearch,<br/>file-scanner"]
  D --> E["5. Flagships<br/>docs, drive, people,<br/>meet + LiveKit"]
  E --> F["6. Dependent apps<br/>conversations, dictaphone,<br/>hub, accounts"]
```

1. **Cluster and ingress**: ingress-nginx and TLS (cert-manager in production).
   For a local test, `bin/start-kind.sh` in the docs (or drive) repository creates a
   kind cluster named `suite` with ingress-nginx and mkcert certificates on
   `*.127.0.0.1.nip.io`.
2. **Data**: PostgreSQL (one database per product, two for Docs: backend and
   `yhub`), Redis (Docs needs a durable dedicated instance for its collaboration
   server), S3 with one bucket per product. `dev-backend` provides all of it for tests.
3. **Identity**: one OIDC provider for the whole suite (Keycloak, or ProConnect for
   public administrations), one client per product. All products read the same
   `OIDC_OP_*` variables; only `OIDC_RP_CLIENT_ID` / `OIDC_RP_CLIENT_SECRET` change.
4. **Shared services**: menshen (required by find and meet), find with OpenSearch,
   file-scanner if antivirus is enabled.
5. **Flagships**: Docs, Drive, People, then Meet with its LiveKit server (UDP media
   ports to open) and optionally meet-whisperx on GPU.
6. **Dependent products**: Conversations and Dictaphone (point to Docs), Hub (needs
   Matrix), Accounts. Messages is deployed outside Helm for now (Compose, Ansible)
   or with custom manifests built from its Docker images.

Example values files live in each repository: `docs/documentation/examples/helm/`,
`drive/docs/examples/helm/`, `meet/docs/examples/kubernetes/`. Meet's guide also
covers helmfile for several environments and SOPS-encrypted secrets.

STARTX follow-up: [WP-0001](../wp/WP-0001-local-kind-environment.md) (local kind
environment) and [ADR-0007](../adr/ADR-0007-lsn-operator.md) (operator).
