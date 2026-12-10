# Docs on the dev platform (namespace `lasuite-dev-docs`)

Since operator **v0.7** the `Suite` `docs` creates and owns the Docs resource (before, a `Docs` made by hand sat next to a `Suite` that only provided the infrastructure). Host `docs-dev.apps.lsnsno.startx.fr`,
realm `docs`. Nothing is installed by hand.

| File | What |
|---|---|
| [00-suite.yaml](00-suite.yaml) | the `Suite` `docs`: the app with its host and one replica of everything, the realm `docs`, the bucket `startx-lsnsno-docs`, suite release `2027.1.0-alpha.5` |

| Secret | Made by | Content |
|---|---|---|
| `docs-docs-oidc` | the `Suite` | `clientId`, `clientSecret`, `issuer` (https://auth-dev.apps.lsnsno.startx.fr/realms/docs), `internalIssuer` (http://dev-keycloak-service.lasuite-dev.svc:8080/realms/docs) |
| `docs-docs-database`, `-collaboration-database`, `-cache`, `-durable-cache`, `-object-storage` | the `Suite` | the connections of the app (PostgreSQL with its CA, Valkey, the bucket) |
| `docs-generated` | the `Docs` resource | the Django secret key, written once |
| `lasuite-s3` | the user, copied from the old platform namespace | `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` of the IAM user `lsnsno-s3`; **never deleted: never delete this namespace**. The bucket is `startx-lsnsno-docs` (no CORS needed: the browser never calls S3 for Docs) |

`oc apply -f 00-suite.yaml` after the cleanup of [../v0.7-gate.md](../v0.7-gate.md) (step 3). The hand-made `Docs`, and the old Secret `docs-oidc` of `../keycloak/realms.sh secrets`, are gone at that gate.

The checks that prove Docs on the platform: sign-in through the realm `docs`, an attachment through the media proxy (200 with a session, 403 without, one `nosniff`), and the collaboration WebSocket
answering 101. The old lab for the chart work is in [../retired-test-beds/docs-test/](../retired-test-beds/docs-test/README.md).
