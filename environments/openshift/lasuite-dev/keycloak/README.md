# Keycloak of the dev platform (namespace `lasuite-dev`)

Red Hat build of Keycloak, as in the WP-0007 lab. **Since the v0.5 gate (2026-12-09) the operator runs it:** the `SuitePlatform` `dev` has `identity.keycloak.managed: true`
(hostname `auth-dev.apps.lsnsno.startx.fr`, one instance), and lsn-operator creates the `Keycloak` `dev-keycloak`, its CloudNativePG cluster `dev-keycloak-db` (connection by
`verify-full` through `spec.truststores`, the CA Secret `dev-keycloak-db-trust` holds only `ca.crt`), the Route `dev-keycloak`, the client `lsn-operator` of the `master` realm, and
the realms `docs`, `drive` and `messages` with their clients. What stays by hand is the RHBK operator: Subscription `rhbk-operator`, channel `stable-v26.6`, pinned CSV
`rhbk-operator.v26.6.9-opr.2`, Manual approval, OwnNamespace OperatorGroup (manifest [../../subscriptions/rhbk.yaml](../../subscriptions/rhbk.yaml)); the operator checks it
(`IdentityReady=False/ProviderMissing` without it) and never installs it.

| What | Where |
|---|---|
| admin credentials | since lsn-operator `v0.11` the initial admin of the Secret `dev-keycloak-initial-admin` is disabled once the client of the operator works (`dev-keycloak-operator-client`); no person and no agent uses either. The users of a realm come from [../../scripts/realm-users.sh](../../scripts/realm-users.sh), which a person runs |
| OIDC of each app | the Secret `<app>-<app>-oidc` of the Suite namespace (`issuer`, `internalIssuer`, `clientId`, `clientSecret`); Messages also has `messages-messages-identity-sync` |
| lab user `docs1` (`docs1@example.com`, Docs One) and `admin` | made in the realm `allinone` by `realm-users.sh allinone` (the operator creates no user); passwords in `~/.config/lsn/secrets/lsn-allinone.env` (mode 600). The Secret `lab-users` of `lasuite-dev` (the realms of `v0.5`) is no longer used |
| issuers | browser `https://auth-dev.apps.lsnsno.startx.fr/realms/<app>`, servers `https://dev-keycloak-serving.lasuite-dev.svc:8443/realms/<realm>` (HTTPS only since lsn-operator `v0.11`; the realm of the all-in-one Suite is `allinone`) |

Read the lab passwords yourself (no session reads them): `sed -n 's/^ALLINONE_USER_PASSWORD=//p' ~/.config/lsn/secrets/lsn-allinone.env` for `docs1`, `ALLINONE_ADMIN_PASSWORD` for `admin`.
Docs reads `docs-docs-oidc` through `spec.connections.oidc`; Drive and Messages are charts installed by hand whose overlays point at `drive-drive-oidc` and `messages-messages-oidc`
(`existingSecret`) and at the in-cluster issuer above. When the operator rotates a client secret, the pods of Drive and Messages are rolled by hand until v0.7 (Docs rolls by itself).

## The hand-made setup (before the gate, kept as the way back)

Until the gate lsn-operator declared the Keycloak **external** (`realmManagement: None`) and the realms were ours. The files below are that setup; applying them again also needs the platform patched
back to its external Keycloak and the Suites given their `clients` again ([v0.5-gate.md](../v0.5-gate.md#if-it-fails)).

| File | What |
|---|---|
| `00-keycloak-db.yaml` | CNPG cluster `keycloak-db` (database mode 1 of lsn-operator ADR-0014, by hand) |
| `10-keycloak.yaml` | the `Keycloak` CR `keycloak` and its Route `auth-dev.apps.lsnsno.startx.fr` (edge TLS) |
| `realms.sh` | `secrets` creates the random Secrets once (`lsn-kc-clients` here, `<app>-oidc` in each app namespace, never printed), `apply` imports the three realms, `print` renders them |
| `realm/` | the realm template of WP-0007 and the two lab users; `realms.sh` keeps one client per realm (the realm `messages` also keeps `serviceaccount-messages`, for `identity_sync`) |

The hand-made realms differed from the template in two ways that the operator now fixes (the authenticator configurations came out empty, `serviceaccount-messages` got a `+` post-logout attribute);
see [keycloak-realm-reference.md](../../../../docs/analysis/openshift-readiness/keycloak-realm-reference.md).
