# Docs on the dev platform (namespace `lasuite-dev-docs`)

The **operator deploys Docs** here: a `Suite` `docs` created by lsn-operator, host `docs-dev.apps.lsnsno.startx.fr`. Nothing is installed by hand except what the Suite reads:

| Secret | Made by | Content |
|---|---|---|
| `docs-oidc` | `../keycloak/realms.sh secrets` | `clientId` (= `docs`), `clientSecret`, `issuer` (https://auth-dev.apps.lsnsno.startx.fr/realms/docs), `internalIssuer` (http://keycloak-service.lasuite-dev.svc:8080/realms/docs); read by `identity.clients.docs` and by `Docs.spec.connections.oidc` |
| `lasuite-s3` | the user, copied from the old platform namespace | `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` of the IAM user `lsnsno-s3`; the bucket is `startx-lsnsno-docs` (no CORS needed: the browser never calls S3 for Docs) |

The checks that prove Docs on the platform: sign-in through the realm `docs`, an attachment through the media proxy (200 with a session, 403 without, one `nosniff`), and the collaboration WebSocket
answering 101. The old lab for the chart work is in [../retired-test-beds/docs-test/](../retired-test-beds/docs-test/README.md).
