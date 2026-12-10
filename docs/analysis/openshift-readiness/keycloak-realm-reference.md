# Reference: what the three hand-made realms of `lasuite-dev` hold

Reference list for the realm reconciler of lsn-operator ([WP-0004 of lsn-operator](https://github.com/startxfr/lsn-operator/blob/main/docs/wp/WP-0004-identity.md), task T9 of the v0.5 plan),
read back from the live realms with `kcadm` on 2026-12-09 and compared with the realm template of [WP-0007](../../wp/WP-0007-identity-keycloak-realm.md)
(`environments/openshift/lasuite-dev/keycloak/realm/realm-template.yaml.tpl`).
Source: Keycloak `26.6.9.redhat-00002` (RHBK operator `rhbk-operator.v26.6.9-opr.2`), realms `docs`, `drive` and `messages` of `https://auth-dev.apps.lsnsno.startx.fr`, imported with `KeycloakRealmImport`.

**No secret is in this file.** Client secrets, user passwords and credentials were filtered when the dump was read; only their presence is stated.
The three realms are identical except for the client and host names, so one table serves for all of them. These realms are deleted and recreated by the operator at the v0.5 gate, so what
the operator must reproduce is this list, plus the differences recorded in section 5.

## 1. Realm settings

Read back, identical in the three realms. "Declared" means the template sets it; the others are Keycloak defaults that the reconciler does not need to set, but a comparison must expect.

| Setting | Value | Declared |
|---|---|---|
| `enabled` | true | yes |
| `sslRequired` | `external` | yes |
| `registrationAllowed`, `resetPasswordAllowed`, `rememberMe`, `duplicateEmailsAllowed` | all false | yes |
| `loginWithEmailAllowed` | true | yes |
| `accessTokenLifespan` | 300 | yes |
| `ssoSessionIdleTimeout`, `ssoSessionMaxLifespan` | 28800, 43200 | yes |
| attribute `lasuite.startx.fr/managed` | `"true"` | yes (ownership tag) |
| `verifyEmail`, `editUsernameAllowed`, `bruteForceProtected`, `eventsEnabled`, `adminEventsEnabled`, `internationalizationEnabled` | all false | default |
| `accessCodeLifespan`, `accessCodeLifespanUserAction`, `actionTokenGeneratedByUserLifespan` | 60, 300, 300 | default |
| `defaultSignatureAlgorithm`, `otpPolicyType` | `RS256`, `totp` | default |
| flows bound to the realm | `browser`, `registration`, `direct grant`, `reset credentials`, `clients`, **`first broker login` (the built-in one)** | default |
| other realm attributes | CIBA, device code and PAR defaults (`cibaExpiresIn` 120, `oauth2DeviceCodeLifespan` 600, `parRequestUriLifespan` 60, `realmReusableOtpCode` false, and so on) | default |

## 2. User profile

Declarative user profile with the attributes `username`, `email`, `firstName`, `lastName`, `siret` and `proconnect_roles`; `unmanagedAttributePolicy` is `ADMIN_EDIT`. As in the template
(`siret` and `proconnect_roles` are viewable by admin and user and editable by admin only; `proconnect_roles` is multivalued).

## 3. Authentication flows

One custom top-level flow and four sub-flows, none built in, all present as in the template: `lsn first broker login`, `lsn user creation or linking`, `lsn handle existing account`,
`lsn account verification options`, `lsn verify existing account by re-authentication`. The executions and their requirements read back are the template's:
Review Profile (REQUIRED), then `lsn user creation or linking` (REQUIRED), made of Create User If Unique (ALTERNATIVE) and `lsn handle existing account` (ALTERNATIVE), which holds Confirm link
existing account (REQUIRED) and `lsn account verification options` (REQUIRED), made of Verify existing account by Email (ALTERNATIVE) and the re-authentication sub-flow (ALTERNATIVE, Username Password Form, REQUIRED).
The realm keeps its built-in `first broker login` bound; the custom flow is not bound to anything because no identity provider exists yet.

## 4. Clients

Common to the four clients: protocol `openid-connect`, confidential, `clientAuthenticatorType` `client-secret`, a secret present, `implicitFlowEnabled` false, `directAccessGrantsEnabled` false,
`consentRequired` false, `fullScopeAllowed` true, attribute `lasuite.startx.fr/managed` `"true"`.

| Client (realm) | Standard flow | Service account | Redirect URIs | Web origin | Default scopes | Mappers |
|---|---|---|---|---|---|---|
| `docs` (`docs`) | yes | no | `https://docs-dev…/api/v1.0/callback/` | `https://docs-dev…` | `acr basic email profile roles web-origins` | `siret` (user attribute to claim `siret`, ID token, access token, userinfo) |
| `drive` (`drive`) | yes | no | `https://drive-dev…/api/v1.0/callback/` | `https://drive-dev…` | same | same |
| `messages` (`messages`) | yes | no | `https://messages-dev…/api/v1.0/callback/` and `…/api/v1.0/logout-callback/` | `https://messages-dev…` | same | same |
| `serviceaccount-messages` (`messages`) | no | yes, with Authorization services | none | none | the above plus **`kc-admin-api`** | none |

Each of the three app clients has `rootUrl` and `baseUrl` set to its host and the attribute `post.logout.redirect.uris` `https://<host>/*`. No client has an optional scope.
The service account user `service-account-serviceaccount-messages` holds exactly four `realm-management` roles: `query-users`, `manage-users`, `view-users`, `view-realm`, and no realm role.
The built-in clients `account`, `account-console`, `admin-cli`, `broker`, `realm-management` and `security-admin-console` exist unchanged. There is no group, no custom role and no identity provider; the lab
adds two users, `docs1` and `docs2`, in each realm (not part of the template).

## 5. Differences with the template (what the reconciler must handle)

1. **The authenticator configurations came out empty.** The template gives `lsn review profile` the setting `update.profile.on.first.login: missing` and `lsn create unique user` the setting
   `require.password.update.after.registration: "false"`. In the live realms both configurations exist (the executions reference them) but **their `config` is `{}`**, in the three realms. The behaviour is
   still the intended one because both values are the Keycloak defaults, but the reconciler must set them through the Admin API and read them back, not trust an import. The same empty configuration is
   attached to the second use of Create User If Unique in the nested flows.
2. **`serviceaccount-messages` has the attribute `post.logout.redirect.uris` `+`**, added by Keycloak (the template declares none for this client). It is harmless; a strict comparison must ignore it.
3. **The realm still points to the built-in `first broker login`.** The template defines `lsn first broker login` but does not bind it at realm level, and no identity provider uses it yet. When the ProConnect
   provider arrives (v0.11) it must name `lsn first broker login` as its first-login flow; whether to bind it at realm level too is a decision for the reconciler.
4. **Defaults the template does not mention** (section 1, "default") are present and must not count as drift.
5. **Hosts are explicit.** The template writes `https://<host>` for each client; in the live realms the hosts are the `lasuite-dev` ones. The operator derives them from the Suite domain and the app names
   (ADR-0021 naming). It names the realm `<namespace>-<name>` by default, but the dev Suites already set `spec.identity.realm` (`docs`, `drive`, `messages`), which is
   immutable, so the realm names and the OIDC issuer URLs stay the same at the gate; the overlays only change their Secret names and the in-cluster issuer
   ([v0.5-gate.md](../../../environments/openshift/lasuite-dev/v0.5-gate.md)).
6. **Ownership tag.** The tag `lasuite.startx.fr/managed` is on the realm and on the four clients; the built-in clients and the lab users do not carry it, which is the boundary the reconciler must respect.

## 6. How this was read

`kcadm.sh` inside the pod `keycloak-0`, logged in with the bootstrap admin through the container's own environment (the credentials were never printed or stored), commands `get realms/<realm>`,
`get clients`, `get client-scopes`, `get authentication/flows` and their executions, `get authentication/config/<id>`, `get users/profile`, `get roles`, `get groups`, `get identity-provider/instances`,
and the role mappings of the service account user. The raw output (which contains client secrets) was reduced to the fields above and deleted. Not read: user credentials, the keys of the realm, the
authorization settings of `serviceaccount-messages`.
