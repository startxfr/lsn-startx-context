# ProConnect brokering, tested against a fake upstream (WP-0007 step 5)

The real ProConnect integration platform needs credentials that only the user can obtain (DataPass). What can be checked without them is how
**Keycloak's generic OpenID Connect provider** behaves where ProConnect is demanding. For that, a second realm of the same Keycloak,
`fake-proconnect`, plays the upstream: it returns the userinfo as a **signed JWT** (RS256), with the claims `given_name`, `usual_name` and `siret`.
It is not ProConnect (no pairwise `sub`, none of its parameter checks): the checks of the *request* are made by reading what Keycloak sends.

| File | What |
|---|---|
| `fake-realm.yaml` | the fake upstream: client `lsn-broker`, two agents (`agent2` has the email of the local user `docs1`) |
| `70-idp-job.yaml` | creates the identity provider `proconnect` and its three first-login mappers in the Suite realm with `kcadm`. For the real platform, change the six `PC_*` values and the Secret |
| `80-fake-delete.yaml` | start clean |
| `85-idp-update.yaml` | changes one setting of the provider (used to test `forwardParameters` and `disableNonce`) |
| `e2e.sh run` | the login driven by `curl` as a browser: a new agent through the broker, the logout, then an agent whose email exists |

Run: `KUBECONFIG=~/.kube/lsnsno.kubeconfig ./e2e.sh run`. Passwords are random and held in the shell only. For the real ProConnect, create a Secret from the
user's local files (never in a repository), point `PC_CLIENT_SECRET` of the Job at its key, set `PC_CLIENT_ID` and the other `PC_*` values and run the Job (the operator will read
the client from the Secret `clientSecretRef` of the Suite, keys `clientId` and `clientSecret`): the redirect URI to register is
`https://<keycloak host>/realms/<realm>/broker/proconnect/endpoint` and the post-logout URI `https://<keycloak host>/realms/<realm>/broker/proconnect/endpoint/logout_response`
(exact, no trailing slash added).
