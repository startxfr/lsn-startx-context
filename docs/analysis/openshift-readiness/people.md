# People (Desk) on OpenShift

- Upstream: [suitenumerique/people](https://github.com/suitenumerique/people). Fork: `lsn-people`.
- Audited commit: `lsn-people` @ `377bb6e5` (release 1.28.0). Charts audited: `src/helm/desk`
  (published), `dimail`, `maildev`, `extra` (dev only).
- Date: 2026-12-07. Read-only audit.

| Chart | Helm maturity | OpenShift readiness |
|---|---|---|
| desk | **2/5** | **Green** for the chart. **Amber** for the product: dimail and claims tied to ProConnect |
| dimail, maildev | 1/5 | n/a: development stubs, never published |

## Architecture

People is the "Régie": it manages teams, mail domains and mailboxes.

- **Application**:
  - Django/gunicorn backend on `:8000`.
  - Next.js static frontend on nginx-unprivileged, `:8080`.
  - Celery worker and beat.
- **Data**: PostgreSQL and Redis.
- **External services**:
  - **dimail API** (`MAIL_PROVISIONING_API_URL`), which sits in front of an Open-Xchange
    mail platform that the chart cannot provide.
  - `recherche-entreprises.api.gouv.fr`, to resolve a SIRET to an organisation name.
- **Interfaces**: a resource-server API under `/resource-server/`.

## Publication and lifecycle

- **Publication**: only `desk` is published. The other charts are deleted before publishing.
- **Versioning**: version 0.0.8, with no `appVersion` and `latest` tags. There were
  8 versions, then a 19-month gap between 0.0.7 (2025-04) and 0.0.8 (2026-11).
- **Kubernetes documentation**: development only (Tilt + kind).
- **Quality issues**, all of them upstream PR candidates:
  - `createsuperuser` is **on by default with admin/admin** (`values.yaml` L186-189).
  - Job pods carry the backend selector labels, so they join the backend Service and its PDB.
  - Liveness and readiness probes are swapped: liveness hits `/__heartbeat__`, which checks the database.
  - No `envFrom`, no pod-level securityContext, no TTL on Jobs, no `resources`.
  - CI writes a malformed image USER, `1001:127:-1000` (probably harmless on OpenShift).

## OpenShift

- No hard-coded UID, no nginx-only annotations, no host networking.
- **It runs under restricted-v2 with values only.**
- It needs egress to the SIRET API and to the IdP.

## Identity: not a pure switch

| Need | ProConnect | Keycloak |
|---|---|---|
| `email` | native | native |
| `siret` (`OIDC_ORGANIZATION_REGISTRATION_ID_FIELD`) | native | user attribute and mapper |
| Mail-domain creation right: claim `proconnect:roles` = `agent_public`. The claim name is **hard-coded** in `settings.py` L496 | native | mapper that emits a claim literally named `proconnect:roles` |
| Resource server | signed and encrypted introspection: `JWTResourceServerBackend`, ES256 | JSON introspection, RS256 |

Under [ADR-0011](../../adr/ADR-0011-identity-federation-keycloak-broker.md), People talks to Keycloak:

- The realm template must carry the `siret` and `proconnect:roles` mappers.
- Brokered ProConnect users get these claims from ProConnect.
- Local users get them from their attributes.

**Upstream PR candidate:** make `OIDC_DOMAIN_CREATION_CLAIMS` configurable.

## Wave

**Wave 2.** dimail (Open-Xchange) is an external platform. Mailbox provisioning only makes
sense for customers who run it. Messages already covers mailboxes in the MVP.
