# Lab findings for the v0.5 identity work (T1 and T3), 2026-12-09

Read-only checks and a throwaway test on the `lasuite-dev` platform of the SNO (RHBK 26.6.9, lsn-operator v0.4.0). They feed lsn-operator
[WP-0004](https://github.com/startxfr/lsn-operator/blob/main/docs/wp/WP-0004-identity.md) and
[ADR-0014](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0014-keycloak-database-modes-and-external-levels.md). The list of what the three realms hold is in
[keycloak-realm-reference.md](keycloak-realm-reference.md). No secret value was printed or stored here.

## 1. The three apps against Keycloak, private mode (T1)

**Proven by the user's real sign-in on 2026-12-09 and read back on the servers:** each app created its user (`docs1@example.com`) at its first sign-in, at 07:50, 07:51 and 07:51 UTC,
with `last_login` set. Settings read from the running pods:

| Setting | Docs | Drive | Messages |
|---|---|---|---|
| client id, signature | `docs`, RS256 | `drive`, RS256 | `messages`, RS256 |
| browser endpoints (authorize, logout) | public `auth-dev` | public `auth-dev` | public `auth-dev` |
| server endpoints (token, userinfo, JWKS) | in-cluster `keycloak-service:8080` | same | same |
| scopes, nonce, create user | `openid email profile`, on, on | same | same |
| full name stored | `Docs One` (from `given_name`, `family_name`) | `Docs One` | **empty** |

**Finding 1, Messages stores no name.** The Messages chart preset `oidc.preset: keycloak` sets the endpoints and the scopes, but not `OIDC_USERINFO_FULLNAME_FIELDS`. The application default is
`first_name,last_name`, while Keycloak sends `given_name` and `family_name`, so `full_name` and `short_name` stay empty. The fix is one variable in the preset (`given_name,family_name` for
Keycloak; `given_name,usual_name` would be the ProConnect equivalent, to confirm at v0.6). Until then `envVars` can set it. Not applied: a chart change needs lsn-main's decision.

**Public-sector mode (ProConnect)** is not checked: it moved to v0.6.

**Messages `identity_sync`, TOTP management off (default), against the realm `messages` and its `serviceaccount-messages`:** works with the four `realm-management` roles and nothing else.
Run from the backend pod with the settings passed in the environment (`IDENTITY_PROVIDER=keycloak`, the in-cluster `KEYCLOAK_URL`, `KEYCLOAK_REALM=messages`,
`KEYCLOAK_CLIENT_ID=serviceaccount-messages`, the secret from the environment, `KEYCLOAK_GROUP_PATH_PREFIX=/`):

| Step | Result |
|---|---|
| token by client credentials | ok |
| a `MailDomain` with `identity_sync` | a Keycloak group named after the domain is created, then updated once |
| a `Mailbox` with `is_identity` | a Keycloak user `<mailbox>` is created with `emailVerified`, and added to the group |
| attributes on the user | `mailbox_id`, `maildomain_id`, `local_part`, `domain_name` are kept: `unmanagedAttributePolicy: ADMIN_EDIT` of the realm is what allows it |
| `manage.py identity resync-all` | one domain and one mailbox synced |
| `manage.py identity list-users` | lists the realm users, the new one included |
| cleanup | group, user, mailbox and domain deleted |

Not tested: a prefix such as `/maildomains/` (the code creates a top-level group when the parent does not exist, then looks it up by the full path, so it likely duplicates; to check before
anyone sets a prefix), the TOTP role (`FEATURE_MAILDOMAIN_MANAGE_TOTP`, needs `KEYCLOAK_TOTP_ROLE_ID`), password reset. Side effect: the secret of the client `serviceaccount-messages` was reset
for the test (the realms are recreated at the v0.5 gate anyway); the key `messages-sa` of `lsn-kc-clients` is stale.

## 2. Keycloak on an external PostgreSQL, TLS (T3)

A second Keycloak (`Keycloak` resource `kc-ext-test`) was pointed at a PostgreSQL through a JDBC URL, the way the operator would for ADR-0014 mode 3. The server was a throwaway
CloudNativePG cluster used only as "a PostgreSQL with a certificate": the Keycloak side sees a host, a port, a user and a CA, which is what the mode is. Both were deleted afterwards.
What this does not test: a PostgreSQL that is not CNPG (its pg_hba and TLS setup differ), a password rotation, a server certificate signed by a public CA.

| JDBC URL parameters | Result |
|---|---|
| `sslmode=verify-full&sslrootcert=/etc/pgca/ca.crt` (the CA mounted from the `ca.crt` key only) | **works**: Keycloak Ready, 90 tables created, a realm created and deleted through the Admin API, the server sees TLS 1.3 |
| `sslmode=require` | works, encrypted and not verified |
| `sslmode=disable` | works (CNPG accepts it), no TLS on the server side |
| `sslmode=verify-full` **without** `sslrootcert` | **fails**: `Could not open SSL root certificate file //.postgresql/root.crt`; the driver does not fall back to the JVM trust store, and `HOME` is `/` under the arbitrary user ID of `restricted-v2` |
| `sslmode=verify-full`, host given by IP | **fails**: `The hostname 172.30.… could not be verified by hostnameverifier PgjdbcHostnameVerifier`: the host must be one of the names in the server certificate |

For comparison, the existing Keycloak of the platform (mode 1, a `host` and `database`, no `sslmode`) connects with TLS 1.3 but without verifying the server.

**Findings for ADR-0014 and the controller (T11):**

1. **`spec.db.url` works, and the user and password Secrets (`usernameSecret`, `passwordSecret`) are still used with it.** The external mode can be expressed with the URL, `sslmode` and `sslrootcert` only.
2. **The CA has to be a file in the pod, and the `Keycloak` resource has no field for it.** The way tested is `spec.unsupported.podTemplate` (a volume and a mount), which the RHBK operator documents as unsupported:
   the operator needs a decision (use it, or build the pod template itself). The volume must project only the `ca.crt` key (`items`), so that a CA Secret that also holds a key, such as the one of CNPG, never reaches the pod.
   `spec.truststores` was not tested for this and, from the error above, is unlikely to be read by the JDBC driver.
3. **A wrong TLS setting does not show in the `Keycloak` status.** The pod goes into `CrashLoopBackOff`, the resource says `Ready=False` and `HasErrors=False`, and the cause is only in the pod log
   (a `PSQLException`). `DatabaseUnavailable` (ADR-0014) cannot come from that status: the operator must test the connection itself (a short Job or a client call) before creating or changing the `Keycloak`.
4. **A broken `db.url` is not healed by fixing it.** After a failing URL, patching the resource to another URL did not roll the pod: the StatefulSet waits for the unhealthy pod (the rolling update rule),
   and the pod had to be deleted by hand. The operator must delete the pod, or an invalid change must be refused before it is applied.
5. **The credentials are read from the Secrets when the pod starts** (environment variables from a Secret): a rotated password needs a pod restart (stated from how Kubernetes works; not tested here).

## Cleanup

The test objects (`kc-ext-test`, `pg-ext-test`, their Secrets and volume) were deleted: none carries the label `lasuite.startx.fr/temporary`. The realms and the Keycloak of the platform were not touched.
