# Customer checklist: your own Keycloak in connection-only mode

For [lsn-operator ADR-0014](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0014-keycloak-database-modes-and-external-levels.md) level 2
(`external.realmManagement: None`) and case 5 of the lsn-operator identity guide. You run Keycloak and keep its administration; the operator never calls its
Admin API. **You create the realm and the clients below; the operator only connects the apps** with the client Secrets you give it.
The source of truth is the realm template validated on the standard Red Hat build of Keycloak 26.6
([WP-0007](../../wp/WP-0007-identity-keycloak-realm.md), `environments/openshift/lasuite-dev/keycloak/realm/realm-template.yaml.tpl`): if a value below differs, the template wins.
Written 2026-12-08, tested on RHBK 26.6.9; a ProConnect broker is **not tested against the real ProConnect** (see the end).

Replace `<realm>` by the realm of the Suite, `<docs-host>`, `<drive-host>` and `<messages-host>` by the hostnames of its apps (the `domain` of the Suite and the names the operator gives the apps).

## 1. The realm

- [ ] A realm per Suite (a separate realm per tenant: the apps of two Suites must not share users).
- [ ] Login with email allowed, **duplicate emails not allowed** (users are matched by email when a provider changes), registration off.
- [ ] SSL required `external` at least. Token lifetimes of your choice; the validated values are access token 5 minutes, SSO session idle 8 hours and max 12 hours.
- [ ] The user profile declares every attribute you use in the apps. Keycloak 26 **drops undeclared attributes**: declare `siret` (single value, edited by admin only) if you use it; `proconnect_roles` (multivalued) only for People (wave 2).
- [ ] Optional: the attribute `lasuite.startx.fr/managed: "true"` on the realm and clients marks what the operator would own; in this mode it owns nothing, you can leave it out.

## 2. One confidential client per app

For each enabled app (Docs, Drive, Messages): **Client authentication on** (confidential), **standard flow only** (no implicit flow, no direct access grants, no service account).

| Client id | Valid redirect URI | Valid post-logout redirect URI | Web origin |
|---|---|---|---|
| `docs` | `https://<docs-host>/api/v1.0/callback/` | `https://<docs-host>/*` | `https://<docs-host>` |
| `drive` | `https://<drive-host>/api/v1.0/callback/` | `https://<drive-host>/*` | `https://<drive-host>` |
| `messages` | `https://<messages-host>/api/v1.0/callback/` and `https://<messages-host>/api/v1.0/logout-callback/` | `https://<messages-host>/*` | `https://<messages-host>` |

- [ ] Default client scopes: `basic`, `email`, `profile`, `roles`, `web-origins`, `acr` (the built-in ones). Scopes asked by the apps: `openid email profile`.
- [ ] If you use the `siret` claim (Drive entitlements, public-sector mode): a **user attribute mapper** on the client, user attribute `siret`, claim name `siret`, type String, added to the ID token, the access token and the userinfo.
- [ ] Keep the client id equal to the name in the table: it is the `clientId` the operator passes to the app.

## 3. The Secrets the operator needs

In the **namespace of the Suite**, one Secret per app, with exactly two keys (`clientId`, `clientSecret`), the id and the secret of the client above:

```sh
kubectl -n <suite namespace> create secret generic <suite>-docs-oidc --from-literal=clientId=docs --from-file=clientSecret=<(printf %s "$SECRET")
```

Name them in `Suite.spec.identity.clients` (`docs: {name: …}`, `drive`, `messages`) and give the realm in `identity.realm`. Do not paste the secret on a command line you keep in a history.
The Keycloak URL, and a `caSecretRef` (key `ca.crt`) if its certificate comes from a private CA, are declared once on the `SuitePlatform`.
The apps call the token, userinfo and JWKS endpoints of the realm **from the pods**: the Keycloak URL must be reachable and trusted from the cluster.

## 4. What the operator will NOT do in this mode (so you do it, or do without)

- No `identity_sync` of Messages: the service account client `serviceaccount-messages` is not created or used. If you want mailboxes provisioned in your Keycloak, create it
  yourself (confidential, service accounts and Authorization on, standard flow off; the `realm-management` roles `query-users`, `manage-users`, `view-users`, `view-realm`;
  **and the client scope `kc-admin-api` as a default scope**: without it the Admin REST API answers 401 on this version) and configure Messages by hand.
- No repair of a client you delete by hand, no secret rotation: rotate in Keycloak, then update the Secret of the Suite (the apps pick it up at the next restart).
- Mandatory TOTP per mail domain and the custom-attribute claims of Messages need the Messages Keycloak image, not the standard one: unavailable here as on the managed Keycloak.

## 5. First login through a broker (only if you federate another provider, for example ProConnect)

- [ ] Use a first-broker-login flow that **detects an existing user** (the built-in *first broker login* does: *Create User If Unique*, then *Handle Existing Account*: confirm the link, verify by email or by password). Do not replace it by a flow that always creates a new user: with ProConnect, `sub` is **pairwise** (specific to your client), so users must find their account again by email if the client is ever re-registered.
- [ ] *Review Profile* with `update.profile.on.first.login: missing`, so that nobody is asked for what the mappers fill.
- [ ] **ProConnect as a generic OpenID Connect provider** (alias `proconnect`):
  - endpoints from the discovery document `https://<proconnect domain>/api/v2/.well-known/openid-configuration` (authorize, token, userinfo, `jwks_uri`, `session/end`); client authentication `client_secret_post`;
  - validate signatures, with the JWKS URL; trust email; scope `openid email given_name usual_name siret`; no stored tokens; "send id_token_hint on logout" on, "send client id on logout" off;
  - **do not turn on** UI locales, `prompt`, `max_age` or any option that adds a parameter to the authorize request: ProConnect answers `Y000400` to an unknown parameter;
  - forward only the `claims` parameter (`forwardParameters: claims`), never `acr_values`, if an app must request a higher authentication level;
  - mappers: `usual_name` to `lastName`, `given_name` to `firstName`, `siret` to the attribute `siret` (user attribute importer mappers);
  - register with ProConnect (DataPass, a client per realm, **kept for the life of the realm**): redirect URI `https://<keycloak>/realms/<realm>/broker/proconnect/endpoint`, post-logout URI
    `https://<keycloak>/realms/<realm>/broker/proconnect/endpoint/logout_response`, ID token and userinfo signed RS256.
- Known risk, to confirm with the real platform: Keycloak's `nonce` is 22 characters and ProConnect's documentation asks for at least 32. If the integration platform refuses it, the fallback is
  to disable the nonce on the provider, if ProConnect accepts a request without one.

## 6. Check before you give the Secrets to the operator

- [ ] `curl -s https://<keycloak>/realms/<realm>/.well-known/openid-configuration` answers, and its `issuer` is `<external.url of the SuitePlatform>/realms/<realm>` (the operator receives the Keycloak base URL, not the issuer).
- [ ] A test user logs in to the first app from a browser, and the app shows the right name and email.
- [ ] After the Suite is created, `kubectl get suite <name> -o jsonpath='{.status.conditions}'` shows `IdentityReady=True`, reason `ConnectionOnly`: the message lists what is unavailable.
