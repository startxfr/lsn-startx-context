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
Keycloak; `given_name,usual_name` would be the ProConnect equivalent, to confirm at v0.8). Until then `envVars` can set it. Not applied: a chart change needs lsn-main's decision.

**Public-sector mode (ProConnect)** is not checked: it moved to v0.8.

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
2. **The CA has to reach the driver, and the first way found was unsupported.** `spec.unsupported.podTemplate` (a volume and a mount, projecting only `ca.crt`) works but is documented as unsupported.
   **Section 3 supersedes it:** `spec.truststores` plus `sslfactory=org.postgresql.ssl.DefaultJavaSSLFactory` works with supported fields, provided the Secret holds the certificate only.
3. **A wrong TLS setting does not show in the `Keycloak` status.** The pod goes into `CrashLoopBackOff`, the resource says `Ready=False` and `HasErrors=False`, and the cause is only in the pod log
   (a `PSQLException`). `DatabaseUnavailable` (ADR-0014) cannot come from that status: the operator must test the connection itself (a short Job or a client call) before creating or changing the `Keycloak`.
4. **A broken `db.url` is not healed by fixing it.** After a failing URL, patching the resource to another URL did not roll the pod: the StatefulSet waits for the unhealthy pod (the rolling update rule),
   and the pod had to be deleted by hand. The operator must delete the pod, or an invalid change must be refused before it is applied.
5. **The credentials are read from the Secrets when the pod starts** (environment variables from a Secret): a rotated password needs a pod restart (stated from how Kubernetes works; not tested here).

## 3. T3b: the CA through `spec.truststores`, without `unsupported.podTemplate` (2026-12-09)

Same scratch rules as section 2 (a throwaway CNPG cluster and a second `Keycloak`, deleted afterwards). The `Keycloak` resource had
`spec.truststores.pgca.secret.name` set to the CA Secret and the URL `jdbc:postgresql://<host>:5432/keycloak?sslmode=verify-full&sslfactory=org.postgresql.ssl.DefaultJavaSSLFactory`
(no `sslrootcert`, no pod template).

| Variant | Result |
|---|---|
| `truststores` with the CA Secret, `sslmode=verify-full`, `DefaultJavaSSLFactory` | **works**: Ready on the first start, no restart, TLS 1.3 seen by the server |
| the same without `truststores` (control) | **fails**: `SSL error: (certificate_unknown) PKIX path building failed: unable to find valid certification path to requested target` |

So **the CA reaches pgjdbc through the JVM trust store that RHBK builds from `spec.truststores`**, and the earlier guess that the JDBC driver would not read it was wrong. This removes the need
for `spec.unsupported.podTemplate` for the external database mode. The point to check before relying on it:

- **The whole Secret is mounted.** The operator mounts every key of the Secret under `/opt/keycloak/conf/truststores/<name>/`. With the CNPG CA Secret, which holds `ca.crt` **and `ca.key`**, the
  private key of the CA lands in the Keycloak pod (the test mounted both). The operator must give `truststores` a Secret of its own that holds the certificate only, built from what the customer provides
  (a `ca.crt` key); it must never point `truststores` at a CA Secret that also holds a key.
- `sslfactory=org.postgresql.ssl.DefaultJavaSSLFactory` is what makes the driver use the JVM trust store; `sslmode=verify-full` alone still needs it (or a `sslrootcert` file).
- The host name check still applies (section 2): the host must be in the certificate.

## 4. T4: the S3 backup of the Keycloak database, spike stopped (2026-12-09)

The user created the bucket `startx-lsnsno-backup`, the IAM user `lsnsno-kc-backup` and the Secret `lasuite-dev/lasuite-backup-s3` with
[create-backup-bucket.sh](../../../environments/openshift/s3/backup-bucket.md); the check passed (public access blocked, AES256, BucketOwnerEnforced, one policy, one active key, the two key names in the Secret).
The backup itself was **deferred to `v0.8`, with the other CloudNativePG backups (user decision, 2026-12-09)**; this is what the spike found before it stopped, so that `v0.8` starts from it.

| Question | Finding |
|---|---|
| Does the in-tree `spec.backup.barmanObjectStore` still exist on CNPG 1.30.2 (OLM, namespace `openshift-operators`)? | The CRD still accepts it, with a warning: "Native support for Barman Cloud backups and recovery is deprecated and will be completely removed in CloudNativePG 1.32.0". |
| Does it work with the PostgreSQL image of the operator, `ghcr.io/cloudnative-pg/postgresql:16.16-standard-trixie`? | **No.** A scratch cluster with the bucket and the Secret got `ContinuousArchiving=False`: `exec: "barman-cloud-check-wal-archive": executable file not found in $PATH`. The `standard` images carry no barman tools. Nothing reached the bucket. |
| Is the Barman Cloud plugin available? | Latest release `v0.16.0` (2026-11-09), manifest `manifest.yaml` on GitHub. **Not installed on the SNO, and not in an OLM catalog** (only `edb-plugin-for-cnpg` matches); the release notes mention an OLM ClusterServiceVersion, not yet in the catalogs. |
| What does its manifest hold? | The CRD `objectstores.barmancloud.cnpg.io`, ClusterRoles and bindings, a Role, a Service labelled `cnpg.io/pluginName: barman-cloud.cloudnative-pg.io`, a Deployment (`ghcr.io/cloudnative-pg/plugin-barman-cloud:v0.16.0`), cert-manager Certificates and an Issuer. cert-manager is present on the SNO. |
| Where must it run? | **`cnpg-system` is written 12 times in the manifest, but the CNPG operator of the SNO runs in `openshift-operators`**; the plugin is found through its Service and its client and server certificates, so it must sit in the namespace of the CNPG operator, and its manifest needs that namespace substituted. |
| Was it installed and tried? | No: applying it was refused by the permission check (a third-party controller with cluster-scoped RBAC next to the OLM operators), and the user then deferred the backup. No restore was run. |

For the product (operator ADR-0014, WP-0004 T7, now `v0.8`): the plugin is a **cluster prerequisite that the operator checks and never installs**, like CloudNativePG and the Keycloak operator:
`IdentityReady=False`, `ProviderMissing`, naming the plugin and the namespace where it must be, when `database.backup` is set and the `objectstores.barmancloud.cnpg.io` API is not served or the plugin
Service is not in the namespace of the CNPG operator. The operator then writes an `ObjectStore` and a `Cluster` that uses `plugins: [{name: barman-cloud.cloudnative-pg.io}]`, not `barmanObjectStore`.
The `DatabaseBackup` API field of the operator (`destinationPath`, `endpointURL`, `credentialsSecretRef`, `retentionPolicy`) maps onto an `ObjectStore`, with the keys `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY` of
the Secret `lasuite-backup-s3`. To verify at `v0.8`: the plugin on `openshift-operators` (or its OLM bundle), a backup and WAL archive on a scratch cluster, a restore into a new cluster, and the retention.
The bucket, the IAM user and the Secret stay in place, empty, for that work. Scratch objects of the spike (cluster `lsn-tmp-t4-src` and its volume) were deleted.

## Cleanup

The test objects (`kc-ext-test`, `pg-ext-test`, their Secrets and volume) were deleted: none carries the label `lasuite.startx.fr/temporary`. The realms and the Keycloak of the platform were not touched.
