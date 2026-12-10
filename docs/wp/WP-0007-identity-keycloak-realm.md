# WP-0007: Keycloak realm and ProConnect brokering

- Status: in progress (started 2026-12-08, needed by `v0.5`, 2027-01-08, WP-0010; the ProConnect part is in `v0.11` by the user decision of 2026-12-10; planned for `v0.6`, then moved to `v0.8` on 2026-12-09)
- Owner: Christophe Larue; work done by lsn-assist (Claude session, coordinated by lsn-main)
- Created: 2026-12-07 · Updated: 2026-12-09
- Related: [ADR-0011](../adr/ADR-0011-identity-federation-keycloak-broker.md),
  [identity federation analysis](../analysis/openshift-readiness/identity-federation.md)
- Lab naming: on 2026-12-09 the SNO lab moved to `lasuite-dev*` ([ADR-0021](../adr/ADR-0021-dev-environment-naming.md)). The test beds below (`lsn-kc-test`, `lsn-kc-pg`, the realm
  `lsn-docs-test-lab`) are retired and kept as a record in `retired-test-beds/identity-test/`. The live Keycloak is in `lasuite-dev`
  (`https://auth-dev.apps.lsnsno.startx.fr`, its own CNPG cluster `keycloak-db`), with one realm per app (`docs`, `drive`, `messages`) made from the
  same realm template ([lasuite-dev/keycloak/](../../environments/openshift/lasuite-dev/keycloak/README.md)). The database mode 2 test of `lsn-kc-pg` has no successor.

## Objective

A tenant realm template on the **standard RHBK image** lets Docs, Drive and Messages log in through
Keycloak. It works in private mode (local accounts) and in public-sector mode (ProConnect brokered,
integration platform).

**Plan of 2026-12-09 (user decision):** `v0.5` ships in private mode, with local accounts. ProConnect
brokering moves to `v0.8` (first planned for `v0.6`), with its done criterion and the DataPass procedure. At the `v0.5` gate the
operator recreates the hand-made realms of `lasuite-dev`. The target date is as early as possible; 2027-01-08
is the ceiling.

## Scope

- **In**
  - RHBK operator with the standard image, and community Keycloak on OKD.
  - Realm template (`KeycloakRealmImport`) containing:
    - clients for docs, drive and messages;
    - the `serviceaccount-messages` client (realm-management roles and the `kc-admin-api` scope);
    - mappers for `siret` and `proconnect:roles`;
    - the ProConnect identity provider (generic OIDC, optional).
  - The DataPass procedure.
- **Out**
  - Custom Keycloak images and providers.
  - Messages' mandatory TOTP and custom-attribute claims.
  - People's resource-server setup (wave 2).
  - Realm changes after day 1. These belong to the operator, because `KeycloakRealmImport` only
    creates realms.

## Tasks

- [x] Deploy RHBK, with a CNPG database, on the wave 0 baseline. Pin the operator channel.
      Done 2026-12-08 on the SNO, see the install log (modes 1 and 2 tested by hand; mode 3, an external PostgreSQL, was not).
      The operator supports three database modes and two external Keycloak levels (lsn-operator ADR-0014):
      test on the SNO the CNPG cluster made by the operator and an existing CNPG cluster.
- [x] Write the customer checklist for an external Keycloak in connection-only mode: the realm and client
      settings the customer creates (redirect URIs, scopes, mappers, ProConnect broker in public-sector
      mode), taken from the realm template. It feeds case 5 of the lsn-operator identity guide.
- [x] Write the realm template: one confidential client per app, redirect URIs, `serviceaccount-messages`.
      Done 2026-12-08 as a `KeycloakRealmImport` and proven on the SNO, see the install log.
      Use the operator's naming (lsn-operator ADR-0007), so the template can be encoded as-is:
      realm `<namespace>-<name>` of the Suite (immutable once created), and the operator's
      admin client `lsn-operator` in the `master` realm.
      Done 2026-12-08: [keycloak-connection-only-checklist.md](../analysis/openshift-readiness/keycloak-connection-only-checklist.md).
- [ ] Configure the ProConnect integration platform as a generic OIDC identity provider (`v0.11`, moved 2026-12-10, before that `v0.8`). Check that it handles:
  - [x] userinfo returned as a signed JWT (Keycloak side, fake upstream; to repeat with the real platform);
  - [ ] `nonce`, and a `state` of at least 32 characters (`state` is 238 characters, **`nonce` is 22**: below the minimum, see the ProConnect section);
  - [x] no extra authorize parameter (`Y000400`) (the request carries only the six standard parameters; to repeat with the real platform);
  - [ ] `acr` requested through `claims` (not sent by default; possible by forwarding the `claims` parameter of the application, see the ProConnect section);
  - [x] logout via `session/end` (Keycloak sends `id_token_hint`, `state` and `post_logout_redirect_uri`; to repeat with the real platform).
- [x] First-login flow: import `usual_name` into `lastName`, and the `siret` and role attributes.
      Keep "detect existing user" on, since `sub` is pairwise and links depend on the client.
      Done on a fake upstream 2026-12-08 (`lastName` and `siret` filled, an existing account detected); the role attribute (`proconnect:roles`) is not defined yet. To repeat with the real ProConnect.
- [x] T1 (lsn-assist): check every app with `oidc.preset: keycloak`. For `v0.5` in private mode; the
      public-sector mode follows with ProConnect in `v0.11`.
      For Messages: run `identity_sync` with `FEATURE_MAILDOMAIN_MANAGE_TOTP` off.
      Done 2026-12-09, see [keycloak-v0.5-lab-findings.md](../analysis/openshift-readiness/keycloak-v0.5-lab-findings.md):
      the three apps work with `oidc.preset: keycloak` in private mode; the Messages full-name gap was
      fixed in chart `0.1.0-startx.7`; `identity_sync` works with TOTP management off.
- [x] T2 (lsn-assist): a reference dump of the hand-made realms `docs`, `drive` and `messages` of
      `lasuite-dev`, to compare with what the operator creates at the `v0.5` gate.
      Done 2026-12-09, see [keycloak-realm-reference.md](../analysis/openshift-readiness/keycloak-realm-reference.md):
      the authenticator configurations came out empty from the import, so the operator sets them through the
      Admin API and reads them back.
- [x] The operator does what the template did: lsn-operator
      [WP-0004](https://github.com/startxfr/lsn-operator/blob/main/docs/wp/WP-0004-identity.md) T6 to T10
      (managed Keycloak, bootstrap, realms, clients, Docs rollout).
      Done 2026-12-09, released in lsn-operator `v0.5.0` (see [WP-0010](WP-0010-release-roadmap.md)).
      Gate: [v0.5-gate.md](../../environments/openshift/lasuite-dev/v0.5-gate.md). The user chose option A: the managed
      Keycloak replaced the hand-made one at the gate.

Moved to `v0.11` (user decision, 2026-12-10; first moved to `v0.6`, then to `v0.8` on 2026-12-09). The operator side is lsn-operator [WP-0008](https://github.com/startxfr/lsn-operator/blob/main/docs/wp/WP-0008-proconnect.md):

- [ ] Write the DataPass procedure: one ProConnect client per tenant realm, filed on behalf of
      the administration, with STARTX as the technical contact.

## Done criteria

**Status (2026-12-09):** the `v0.5` criteria below are met and released in lsn-operator `v0.5.0`; the ProConnect criterion (`v0.11` since 2026-12-10) is still open. The status of 2026-12-08, kept for the record:

**Status (2026-12-08):** the realm template and its Docs login are ready for the user's browser test; the brokered ProConnect login is **not** proven (no integration credentials, the user chose "later"; it does not block `v0.5`, see Open points);
Drive and Messages are not deployed on the SNO. Details in the install log below.

`v0.5` (private mode):

- [x] On SNO, one local Keycloak user logs in to Docs, Drive and Messages, and an admin-created
  mailbox appears as a Keycloak user. Proven 2026-12-09: `docs1` signed in on the three apps on the
  realms of the operator; the mailbox part was proven in the T1 lab test
  ([findings](../analysis/openshift-readiness/keycloak-v0.5-lab-findings.md)).
- [x] A local Keycloak user logs in to an app deployed by the operator, through the client that the
  operator generated. Proven at the `v0.5` gate (Docs).
- [x] A client deleted in the Keycloak console comes back with a new secret, which reaches the app.
  Proven at the gate: the new secret reached Docs, which rolled; Drive and Messages are rolled by hand
  until `v0.7`.

`v0.11` (moved on 2026-12-10, before that to `v0.8` and `v0.6`):

- A ProConnect integration test account logs in to the three apps through the broker.

## Open points

- **`acr` above `eidas1`:** the apps must send `claims` (`OIDC_AUTH_REQUEST_EXTRA_PARAMS`); Keycloak forwards it with `forwardParameters: claims`
  (see [the ProConnect section](#proconnect-what-keycloaks-generic-oidc-provider-does-2026-12-08-fake-upstream)). Decide before ProConnect MFA becomes
  mandatory on 2027-02-28.
- **`nonce` of 22 characters** against the 32 that the ProConnect documentation asks for: test with the real integration platform, fallback `disableNonce`.
  **Open, waiting for a client from the ProConnect integration platform, no date.**
- **The real ProConnect test** (a test account logging in through the broker, the checks marked "to repeat with the real platform" above): **open, waiting for a client
  from the integration platform, no date.** The user chose "later" on 2026-12-08: there are no integration credentials for now.
- **The DataPass procedure** (task above): stays open, now for `v0.11`, and it starts early so that its delay does not hold the release.
- **Not blocking `v0.5`** (2027-01-08): since 2026-12-09, `v0.5` ships in private mode (local accounts) and the ProConnect work belongs to `v0.11` (first `v0.8`). The realm template, its clients and the broker
  configuration tested on a fake upstream are ready. The done criterion "a ProConnect integration test account logs in to the three apps" is a `v0.11` criterion.

## Upstream contribution

None planned. A later option is to propose that Messages replace its script mapper with
standard mappers, which would need its own decision.

## Install log

### RHBK in its own namespace and the two database modes (2026-12-08)

Files: [environments/openshift/lasuite-dev/retired-test-beds/identity-test/](../../environments/openshift/lasuite-dev/retired-test-beds/identity-test/README.md). Namespaces `lsn-kc-test` and `lsn-kc-pg`,
not `lasuite-prod` (the SuitePlatform owns it and creates its own Keycloak there in `v0.5`). All Secrets random, through pipes, never read.

**1. RHBK, one Subscription per platform namespace.** One `OperatorGroup` (`OwnNamespace`) and one Subscription (`stable-v26.6`, `startingCSV`
`rhbk-operator.v26.6.9-opr.2`, Manual) in `lsn-kc-test`, next to the one in `lasuite-prod`. The InstallPlan contained exactly the pinned CSV, was
approved, and the CSV is `Succeeded`; the Keycloak CRDs are shared, each operator watches its own namespace. The baseline rule of
[WP-0003](WP-0003-openshift-platform-baseline.md) (one OperatorGroup and one Subscription per platform namespace) works as written.

**2. Mode 1, a managed CNPG cluster.** A `Cluster` `keycloak-db` (database and owner `keycloak`) and a `Keycloak` resource (`k8s.keycloak.org`,
`v2alpha1` accepted, `v2beta1` stored, the operator warns to migrate) with `db.vendor: postgres`, the CNPG `keycloak-db-app` Secret for the user and
password, `http.httpEnabled`, `proxy.headers: xforwarded`, the public `hostname`, `ingress.enabled: false` and a Route written by hand. The
resource is `Ready` and the pod `keycloak-0` runs the **standard image** (`registry.redhat.io/rhbk/keycloak-rhel9`, Keycloak `26.6.9.redhat-00002`)
under `restricted-v2`; the RHBK operator creates `keycloak-initial-admin` itself. The master realm answers through the Route.

**3. Mode 2, an existing CNPG cluster in another namespace** (`shared-pg` in `lsn-kc-pg`, already owning a role `other-app` of its own tool).
What was done, and what it says about [lsn-operator ADR-0014](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0014-keycloak-database-modes-and-external-levels.md):

| Check | Result | ADR-0014 |
|---|---|---|
| `spec.managed.roles` on CNPG 1.30.2 | no `x-kubernetes-list-type`: an atomic list, as the ADR says | confirmed |
| JSON Patch `test` on `/metadata/resourceVersion` then `add` at `/spec/managed/roles/-` | appended, `other-app` kept; both roles `reconciled` | confirmed |
| the same patch with a stale `resourceVersion` | refused: `the server rejected our request due to an error in our request` (HTTP 422), nothing changed | confirmed |
| how often the guard fails on an idle cluster | 20 patches out of 20 accepted; the `resourceVersion` did not move in 5 s | the retry rule is rarely needed when idle |
| CNPG `Database` owned by the role, `databaseReclaimPolicy: retain` | `applied`; the role is not a superuser, has no `CREATEDB`, owns the database, can create and drop a table; no superuser used | confirmed |
| credentials copied into the Keycloak namespace | a Secret `keycloak-db-m2` (`username`, `password`, `host`, `database`); a Job in `lsn-kc-test` connects with it across namespaces | confirmed |
| **password Secret without the label `cnpg.io/reload: "true"`** | **a changed password is NOT picked up** (no change of `passwordStatus` in 60 s). With the label: picked up in 5 s | **to add**: the operator labels the role password Secret, and rotates the CNPG Secret and the copy in the Keycloak namespace from one value |
| the owner's tool rewrites `roles` without the operator's role (JSON Patch `remove` of its entry) | CNPG does **not** drop the role from PostgreSQL: it becomes `not-managed`, the login and the database keep working, only the password is no longer reconciled | softer than the ADR assumes: nothing breaks at once; `DatabaseRoleConflict` detection should look at the spec, not at a failure |
| `ensure: absent` while the role still owns a database | `pending-reconciliation`, `could not perform DELETE on role …: owner of database …` | consistent with the order of the ADR |
| `ensure: absent` once the `Database` (`databaseReclaimPolicy: delete`) is gone | role dropped within 5 s; the entry removed afterwards by an index-checked JSON Patch (`test` on the name at the index, then `remove`) | confirmed (this is the ADR order) |
| **a failed `absent` is not retried by CNPG** | after the `Database` was deleted late, the role was still there 150 s later; **a change on the `Cluster` (an annotation) made CNPG drop it** | **to add**: if the operator finds a role `pending-reconciliation` after the `Database` is gone, it touches the `Cluster` (a patch) rather than waiting |

Not tested: mode 3 (an external PostgreSQL, a plain connection), a real GitOps tool re-applying the whole `roles` list (only simulated by the
`remove` patch), the Barman backup of mode 1, and several concurrent operator patches.

### The realm template (2026-12-08)

Files: [identity-test/realm/](../../environments/openshift/lasuite-dev/retired-test-beds/identity-test/README.md). A `KeycloakRealmImport` for the Suite `lab` of the namespace `lsn-docs-test`:
realm **`lsn-docs-test-lab`** (`<namespace>-<name>`), imported with `spec.placeholders` from a Secret (no secret in the file), no user in the template (the lab adds
`docs1` and `docs2`). It holds:
- **Realm settings the operator declares:** `sslRequired: external`, no registration, no password reset, `loginWithEmailAllowed`, no duplicate email, access token
  5 min, SSO session idle 8 h and max 12 h (ProConnect sessions last 12 h), the attribute `lasuite.startx.fr/managed`.
- **User profile** with `siret` and `proconnect_roles` declared (Keycloak 26 drops attributes that the profile does not declare), `unmanagedAttributePolicy: ADMIN_EDIT`.
- **One confidential client per app**, `docs`, `drive` and `messages`: standard flow only, redirect URI `https://<host>/api/v1.0/callback/` (Messages also
  `/api/v1.0/logout-callback/`), post-logout URIs `https://<host>/*`, web origin, default scopes `web-origins acr profile roles basic email`, a `siret` user-attribute mapper
  (claim `siret` in the ID token, the access token and userinfo), the attribute `lasuite.startx.fr/managed`. Secrets from the placeholders.
- **`serviceaccount-messages`:** confidential, service accounts and Authorization on, standard flow off, default scopes including **`kc-admin-api`**, its service
  account user with the `realm-management` roles `query-users`, `manage-users`, `view-users`, `view-realm` (Messages' own list, nothing more).
- **The first-broker-login flow `lsn first broker login`**: Review Profile (only when something is missing, `update.profile.on.first.login: missing`), then "User creation
  or linking": *Create User If Unique* (the "detect existing user", by email) or *Handle Existing Account* (confirm link, then verify by email or by re-authentication).
  It is a copy of the built-in flow of this version (read with `kcadm` first), so that the operator owns it and an RHBK upgrade cannot change it under the realm.
  The ProConnect broker, when there is one, points to it (step 5).

**Proof on the SNO** (`60-kcadm-verify.yaml`, read back with `kcadm` after the import): the import is `Done`, without errors, and the realm has exactly what is above:
four clients with the redirect URIs and scopes; the `siret` mapper on `docs`; the five flows; the six user profile attributes; the two lab users; the four service
account roles; realm and client attributes (`lasuite.startx.fr/managed`, `post.logout.redirect.uris`). **As `serviceaccount-messages`** (client credentials): the token is issued,
`get users` works, `get clients` is refused with 403 (least privilege). Imported with no Authorization settings, `authorizationServicesEnabled` is true.

**Findings for lsn-operator ADR-0007 and WP-0004:**
1. **The `lsn-operator` client of the `master` realm needs the client scope `kc-admin-api` as a default scope.** Created by `kcadm` with a service account and the `create-realm`
   role only, it gets a token but **every Admin REST API call is refused with 401**, even creating a realm. With the scope added as a default client scope of the client,
   it creates a realm, and creates a client in it. It is the same rule as Messages' doc gives for `serviceaccount-messages`, here on RHBK 26.6.9 (`kc-admin-api` exists in
   the master realm). The operator's bootstrap must add it.
2. **A realm created by the operator's client is manageable by it; a realm created by anything else is not.** The client created `lsn-probe` and a client inside it,
   but got 403 on `lsn-docs-test-lab` (made by the import with the initial admin). The creator of a realm receives its administration, `create-realm` alone gives nothing on other realms.
   So a realm created by hand or by `KeycloakRealmImport` cannot be adopted by the operator without an extra role assignment: the Suite realm must be created through the Admin API, as ADR-0007 says.
3. `KeycloakRealmImport` cannot import the `master` realm: the `lsn-operator` client was created by a Job calling `kcadm` with the initial admin Secret mounted by `secretKeyRef`
   (never read), as ADR-0007 describes the bootstrap.
4. `KeycloakRealmImport` accepts custom authentication flows (`autheticatorFlow`, the historical spelling of the key, is the one read), the declarative user profile, a service account user with
   client roles, and `spec.placeholders` from Secrets. A custom client scope in the import would replace the default scopes of the realm (not done here: the `siret` mapper is on the clients).
5. The RHBK `Keycloak` resource is `v2beta1` (stored), `v2alpha1` still served with a warning.

**Docs on this realm** (`docs-overlay-rhbk.yaml`, release `docs` at revision 10): `oidc.preset: keycloak`, `oidc.issuer` the public realm URL, `oidc.internalIssuer` the in-cluster
Service of the RHBK `Keycloak`, and the client id and secret read from the Secret `docs-oidc` (keys `clientId` and `clientSecret`: the shape lsn-operator gives its per-app connection
Secrets; the value is the one of the realm client, generated once and written to both Secrets from one variable). No `OIDC_*` variable in the overlay. `/api/v1.0/authenticate/`
redirects to the realm's authorization endpoint and Keycloak answers 200. **The browser login is the user's:** https://docs-test.apps.lsnsno.startx.fr, users `docs1` and `docs2`,
password in the key `lab-password` of the Secret `lsn-kc-clients` (`oc -n lsn-kc-test get secret lsn-kc-clients -o jsonpath='{.data.lab-password}' | base64 -d`).
Not done: Drive and Messages are not deployed on the SNO, so their clients exist and the `serviceaccount-messages` token works, but no app logged in through them yet.

### ProConnect: what Keycloak's generic OIDC provider does (2026-12-08, fake upstream)

Files: [identity-test/proconnect/](../../environments/openshift/lasuite-dev/retired-test-beds/identity-test/proconnect/README.md). **Nothing here was tested against the real ProConnect**: it needs integration credentials
(DataPass, about 5 working days) that only the user can obtain, and none was given. What was checked is **Keycloak's side**, with a second realm of the same Keycloak as a fake upstream
that returns the userinfo as a signed JWT (RS256) with `given_name`, `usual_name` and `siret`. A fake cannot prove what ProConnect itself accepts.

The provider `proconnect` (generic `oidc`, `clientAuthMethod: client_secret_post`, `validateSignature` and `useJwksUrl` on, `trustEmail`, scope `openid email given_name usual_name siret`,
first-login flow `lsn first broker login`) and three mappers (`usual_name` to `lastName`, `given_name` to `firstName`, `siret` to the user attribute `siret`) are created by `70-idp-job.yaml`,
which is the content lsn-operator will reconcile through the Admin API. Read from the sources of the ProConnect partner documentation
([implementation technique](https://partenaires.proconnect.gouv.fr/docs/fournisseur-service/implementation_technique)): paths `/api/v2/authorize`, `/token`, `/userinfo`, `/session/end`;
the host of each platform (integration, internet, RIE) and the JWKS path are **not on that page**: take the `jwks_uri` and the endpoints from the discovery document
`https://<domain>/api/v2/.well-known/openid-configuration` of the platform (the only host seen in the documentation is the integration example `fca.integ01.dev-agentconnect.fr`).

| ProConnect requirement | What Keycloak does (observed) | Result |
|---|---|---|
| userinfo as a signed JWT | the provider validated the signature (JWKS) and filled the user from the signed userinfo | **works** (fake upstream) |
| `state` of at least 32 characters | 238 characters | **works** |
| `nonce` of at least 32 characters | **22 characters**; `disableNonce: true` removes the parameter | **does not match the documented minimum**: to test with the real platform. If it is rejected, `disableNonce` is the fallback if ProConnect accepts a request without nonce (not documented, to ask) |
| no extra authorize parameter (`Y000400`) | the request has exactly `scope`, `state`, `response_type`, `client_id`, `redirect_uri`, `nonce`: no `prompt`, `ui_locales`, `acr_values`, `claims` | **works** |
| `acr` through `claims` | the provider setting `claims` is **not sent** (the request had no `claims` parameter). With `forwardParameters: claims`, the `claims` parameter of the application's own request is forwarded as is (`acr_values` is not, which is right: ProConnect would reject it) | **not by default**: `eidas1` is the default level; a higher level needs the application to send `claims` (django-lasuite `OIDC_AUTH_REQUEST_EXTRA_PARAMS`), to decide before MFA becomes mandatory on 2027-02-28. The template keeps `forwardParameters: claims` |
| logout `session/end` | on a logout of the application Keycloak redirects to the provider's `logoutUrl` with `id_token_hint` (about 1200 characters), `state` and `post_logout_redirect_uri` = `https://<keycloak>/realms/<realm>/broker/proconnect/endpoint/logout_response` | **matches** the three parameters ProConnect requires; the `post_logout_redirect_uri` must be registered with ProConnect exactly as it is |
| first login, new user | the user is created, `lastName` from `usual_name`, `firstName`, the email, the attribute `siret`; the browser reaches the application's callback | **works** |
| first login, an account with that email exists | the page "Account already exists, add to existing account" (`lsn first broker login`: detect existing user, then confirm and verify by email or by password) | **works**, as ADR-0011 requires |

Registration at ProConnect, per tenant realm: redirect URI `https://<keycloak>/realms/<realm>/broker/proconnect/endpoint`, post-logout URI as above, scopes `openid email given_name usual_name siret`, ID token and userinfo signed RS256,
token endpoint authentication `client_secret_post` (the documentation sends `client_id` and `client_secret` in the body). One client per realm for life: `sub` is pairwise.

Not tested: the real ProConnect; the `acr` request; the verification by email (no SMTP in the lab realm); the confirmation by password of "add to existing account"; `proconnect:roles`
(People, wave 2: the claim is not defined by ProConnect, to specify with People's own needs); the RIE platform.
