# Install Messages on OpenShift with the STARTX chart

This guide installs La Suite territoriale Messages on OpenShift 4.22 under the default `restricted-v2` SCC.
It uses the STARTX Helm chart `oci://quay.io/startx_lsn/charts/messages`. Every step was run on the STARTX
single-node lab (SNO) on 2026-12-09. The test log is in [WP-0006](../wp/WP-0006-messages-helm-chart.md), and
the test bed files were in `environments/openshift/lasuite-dev/messages` (retired on 2026-12-10; the live equivalent is [environments/openshift/lasuite-dev/allinone](../../environments/openshift/lasuite-dev/allinone/)).

> **With lsn-operator, a `Suite` deploys Messages itself** (from operator `v0.7`: the operator renders this chart; see its
> [deploying apps guide](https://github.com/startxfr/lsn-operator/blob/main/docs/user-guide/deploying-apps.md)). This guide stays for a hand
> installation without the operator. The OpenSearch shared per platform that the operator runs since `v0.6` is described in its
> [infrastructure guide](https://github.com/startxfr/lsn-operator/blob/main/docs/user-guide/infrastructure.md#opensearch).

The guide is written for a platform engineer who knows `oc` and Helm. Names such as `messages.example.com` are
placeholders: replace them with your own.

## What you get

The chart installs these components:

- the web application (Caddy and the single page application);
- the Django backend;
- one Celery beat and three worker pools: `default`, `imports` and `reindex`;
- the bootstrap Jobs: `migrate` and `search-index`;
- the inbound SMTP server (pymta), behind a `LoadBalancer` Service;
- optionally, a spam filter: stock rspamd, with its own Valkey and unbound.

The chart does **not** install PostgreSQL, Valkey, OpenSearch, the S3 bucket or the identity provider. You
provide them first, then give their connection details to the chart through values and existing Secrets.
Where lsn-operator manages the platform, it provides PostgreSQL, Valkey and the S3 Secret per `Suite`: the
SNO dev platform works that way ([environments/openshift/lasuite-dev/allinone](../../environments/openshift/lasuite-dev/allinone/README.md)),
and steps 1, 2 and 4 below then become "read the Secrets of the Suite". The values blocks stay the same.

## Before you start

| Need | Notes |
|---|---|
| OpenShift 4.22 | Every pod of the chart runs under `restricted-v2`. Only OpenSearch needs a SCC of its own (step 3). |
| cert-manager | For the STARTTLS certificate of pymta. |
| A `LoadBalancer` implementation | A cloud load balancer, or MetalLB on bare metal, for inbound mail on port 25. |
| DNS you control | The public host of the application, the MX name, and later the DKIM, SPF and DMARC records. |
| An authenticated SMTP relay | For outbound mail: `host:port` (587 with STARTTLS), a user name and a password. The chart only configures `relay` mode. Without a relay, the application falls back to its own default, direct delivery to the recipients' mail servers, which needs outbound port 25 and addresses with a good reputation and which the chart neither configures nor supports. |
| A Keycloak realm | Red Hat build of Keycloak or Keycloak, with a confidential client for Messages (step 5). |

Use one namespace for the release and its data services. This guide calls it `messages`; on the lab it is
`lasuite-dev-messages` ([ADR-0021](../adr/ADR-0021-dev-environment-naming.md)).

```bash
oc new-project messages
```

## 1. PostgreSQL

Any PostgreSQL works. In the examples it is a CloudNativePG cluster named `pg`, which creates the Secret `pg-app`
with the keys `username` and `password`. (On the dev platform of the SNO the cluster belongs to the `Suite`: the
Secret is `messages-messages-database`, with `host`, `port`, `dbname`, `username`, `password`, `sslmode` and `ca.crt`,
and the connection is checked with `PGSSLMODE=verify-full` and `PGSSLROOTCERT` on the mounted `ca.crt`, set in
the top-level `envVars`.) The chart reads:

```yaml
database:
  host: pg-rw
  name: messages
  existingSecret: pg-app
  userKey: username
  passwordKey: password
```

## 2. Valkey

One Valkey (or Redis) instance serves the cache, the sessions and the Celery broker. Turn on append-only
persistence (AOF) so that queued tasks survive a restart. (The `Suite` of the SNO dev platform has two: one
without persistence for the cache and the sessions, `messages-messages-cache`, and one with the append-only
file for the tasks, `messages-messages-durable-cache`; the chart takes them through `redis.existingSecret` and
`celery.broker.existingSecret`, each with the key `url`.)

```yaml
redis:
  url: "redis://valkey:6379"
```

If the URL carries a password, put it in a Secret and set `redis.existingSecret` instead. To move the Celery
broker to a durable Valkey of its own, set `celery.broker.url`. This setting is specific to Messages.

## 3. OpenSearch

Messages indexes mail in OpenSearch. On OpenShift, use the community opensearch-k8s-operator, installed with
Helm (it has no OLM package). The OpenSearch plan is in
[environments/openshift/opensearch](../../environments/openshift/opensearch/README.md). In short:

1. **Node setting.** OpenSearch needs `vm.max_map_count >= 262144`. Label the node and apply the `Tuned`
   profile of `tuned.yaml`. No MachineConfig and no reboot are needed.
2. **Operator.** Install the operator chart with `SKIP_INIT_CONTAINER=true` (`operator-values.yaml`).
   Without it, the operator adds a root init container that `restricted-v2` refuses.
3. **SCC.** The official image only runs as UID 1000, so it needs the dedicated SCC `lsn-opensearch` of
   [ADR-0020](../adr/ADR-0020-opensearch-dedicated-scc.md) (`scc.yaml`, cluster-scoped, applied once).
   A cluster administrator then grants it in your namespace to one ServiceAccount, `opensearch`, and to
   nothing else:

   ```bash
   sed 's/__NAMESPACE__/messages/g' rbac-per-namespace.yaml | oc apply -f -
   oc auth can-i use securitycontextconstraints/lsn-opensearch -n messages --as=system:serviceaccount:messages:opensearch   # yes
   oc auth can-i use securitycontextconstraints/lsn-opensearch -n messages --as=system:serviceaccount:messages:default      # no
   ```

4. **Cluster.** Create an `OpenSearchCluster` with TLS and an admin Secret, as in
   `10-opensearch.yaml` (retired at the v0.7 gate, in the git history). It sets
   `serviceAccount: opensearch`, the pod security context to 1000, and `setVMMaxMapCount: false`. Add a
   NetworkPolicy that limits access to the namespace and the operator. One node with a 1 GiB heap uses
   about 2 GiB of memory.

The chart needs two Secrets for OpenSearch:

- `opensearch.existingSecret`: the URL with the credentials, `https://admin:<password>@opensearch.messages.svc:9200`,
  under the key `url`.
- `opensearch.caSecret`: the CA Secret written by the operator, `<cluster name>-ca` (`opensearch-ca` for a
  cluster named `opensearch`). The chart mounts **only** its `ca.crt`. The same Secret also holds the CA
  private key, `ca.key`, which must never reach the application pods.

```yaml
opensearch:
  enabled: true
  existingSecret: messages-opensearch
  caSecret: opensearch-ca
  indexPrefix: ""          # for example "tenant1_", for several tenants on one cluster (STARTX backend image only)
```

## 4. S3 bucket

Messages stores imports, exports, blobs and media in S3. The four storages can share one bucket: their keys
do not collide. The browser uploads imports **straight to the bucket**, so the bucket needs CORS:

- `AllowedMethods: ["PUT"]`, for the application origin `https://messages.example.com`;
- `ExposeHeaders: ["ETag"]`. Without it, the browser cannot read the ETag of each part and cannot finish a
  multipart upload.

Keep Block Public Access on: presigned URLs work with it. The chart never creates the bucket or its CORS. On
AWS, the application user should not have the right to do so either. The bucket, IAM policy and CORS files
used on the lab are in [environments/openshift/s3](../../environments/openshift/s3/README.md).

Create the credentials Secret from your local secret file, without echoing the keys or writing them to the
shell history:

```bash
read -rsp 'AWS_ACCESS_KEY_ID: ' AK; echo; read -rsp 'AWS_SECRET_ACCESS_KEY: ' SK; echo
oc create secret generic messages-s3 -n messages \
  --from-env-file=<(printf 'AWS_ACCESS_KEY_ID=%s\nAWS_SECRET_ACCESS_KEY=%s\n' "$AK" "$SK")
unset AK SK
```

```yaml
s3:
  endpoint: https://s3.eu-north-1.amazonaws.com
  region: eu-north-1
  bucket: my-messages-bucket
  existingSecret: messages-s3
```

## 5. Keycloak client

Create a confidential client `messages` in your realm, with the standard flow only:

| Setting | Value |
|---|---|
| Client authentication | on (confidential), standard flow only |
| Valid redirect URIs | `https://messages.example.com/api/v1.0/callback/` and `https://messages.example.com/api/v1.0/logout-callback/` |
| Post logout redirect URIs | `https://messages.example.com/*` |
| Web origins | `https://messages.example.com` |
| Default client scopes | `web-origins`, `acr`, `profile`, `roles`, `basic`, `email` |

Store the client ID and secret in a Secret with the keys `clientId` and `clientSecret`.

The backend calls the token, JWKS and userinfo endpoints itself. If the pods cannot reach or trust the public
address of Keycloak, give them the in-cluster address in `internalIssuer`:

```yaml
oidc:
  preset: keycloak
  issuer: https://keycloak.example.com/realms/my-realm                              # as the browser reaches it
  internalIssuer: http://keycloak-service.keycloak.svc:8080/realms/my-realm         # as the pods reach it
  existingSecret: messages-oidc
```

`oidc.createUser` is `true` in the chart. The application default is `false`, and with it a first login is
rejected.

## 6. Application Secrets

One Secret holds the three application secrets:

| Key | Role |
|---|---|
| `DJANGO_SECRET_KEY` | Django signing key. |
| `MDA_API_SECRET` | Shared by pymta and the backend: pymta signs its calls to the backend with it. |
| `SALT_KEY` | Encrypts the DKIM private keys stored in PostgreSQL. |

The chart never generates them. Create them once with random values, without printing them:

```bash
rnd() { openssl rand -hex "$1" | tr -d '\n'; }
oc create secret generic messages-secrets -n messages \
  --from-file=DJANGO_SECRET_KEY=<(rnd 32) --from-file=MDA_API_SECRET=<(rnd 16) --from-file=SALT_KEY=<(rnd 32)
```

> **Keep `SALT_KEY` safe and never change it.** If you lose it, you lose every DKIM key. To rotate it, list
> the new and old values separated by a comma.

```yaml
secrets:
  existingSecret: messages-secrets
```

`secrets.existingSecret` gives `MDA_API_SECRET` to pymta as well as to the backend. If you pass the secrets
through `envVars` instead, pymta does not get it (see [Traps](#traps)).

## 7. pymta certificate

pymta offers STARTTLS with a certificate from cert-manager. It reads the certificate **once, at start**: after a
renewal it keeps the old one until it restarts. The chart puts a hash of the certificate in a pod annotation, so
the next `helm upgrade` after a renewal rolls the pods; a renewal alone does not. Restart the Deployment, or use a
reloader, if you cannot wait for the next upgrade. Point `pymta.tls.issuerRef` at an `Issuer` or
`ClusterIssuer` that can sign the MX name. A real MX needs a certificate from a public CA. The lab used a
self-signed `Issuer` (`20-issuer.yaml` (retired at the v0.7 gate, in the git history)), which is
for tests only.

## 8. Install the chart

Pin the chart and the images **by digest**. The frontend and the backend must come from the same commit.

| Artifact | Where |
|---|---|
| Chart | `oci://quay.io/startx_lsn/charts/messages`, published as `<chart version>-startx.<n>` (for example `0.1.0-startx.4`; the chart version is not the application version) |
| Backend | `quay.io/startx_lsn/messages-backend`, which adds the OpenSearch index prefix and the multipart upload fix (see [Traps](#traps)) |
| Frontend and pymta | the upstream `ghcr.io/suitenumerique/messages-frontend` and `messages-mta-in-py` images |

This guide does not copy versions or digests, because they change with every release. The current chart
version is in the chart README (`lsn-messages/src/helm/messages/README.md`), and the image digests proven
together on the lab are in
`messages-overlay.yaml` (retired at the v0.7 gate, in the git history).

A minimal values file, with the blocks of the previous steps:

```yaml
openshift: true                       # Route, no fixed UID, restricted security contexts, HOME=/tmp
host: messages.example.com
ingress:
  enabled: true                       # renders a Route on OpenShift
config:
  technicalDomain: mail.example.com   # the MX and SPF records live under it

backend:
  image: {repository: quay.io/startx_lsn/messages-backend, tag: <version>, digest: "sha256:..."}
frontend:
  image: {repository: ghcr.io/suitenumerique/messages-frontend, tag: main, digest: "sha256:..."}

secrets: {existingSecret: messages-secrets}
database: {host: pg-rw, name: messages, existingSecret: pg-app, userKey: username, passwordKey: password}
redis: {url: "redis://valkey:6379"}
opensearch: {enabled: true, existingSecret: messages-opensearch, caSecret: opensearch-ca}
s3: {endpoint: https://s3.eu-north-1.amazonaws.com, region: eu-north-1, bucket: my-messages-bucket, existingSecret: messages-s3}
oidc:
  preset: keycloak
  issuer: https://keycloak.example.com/realms/my-realm
  internalIssuer: http://keycloak-service.keycloak.svc:8080/realms/my-realm
  existingSecret: messages-oidc

pymta:
  hostname: mx1.mail.example.com
  image: {repository: ghcr.io/suitenumerique/messages-mta-in-py, tag: main, digest: "sha256:..."}
  tls:
    enabled: true
    issuerRef: {name: my-issuer, kind: ClusterIssuer}
```

Install:

```bash
helm upgrade --install messages oci://quay.io/startx_lsn/charts/messages@sha256:<chart digest> \
  -n messages -f my-values.yaml
```

Check:

- All pods are `Running`, and their SCC is `restricted-v2`:
  `oc get pods -n messages -o custom-columns=NAME:.metadata.name,SCC:.metadata.annotations.openshift\\.io/scc`.
- The `migrate` and `search-index` Jobs have completed.
- `https://messages.example.com/` and `/api/v1.0/config/` answer 200.
- `/api/v1.0/authenticate/` redirects to your realm. A test user can log in.

## 9. Inbound mail

pymta listens on 2525 in the pod. The chart exposes it as a `LoadBalancer` Service on port 25 with
`externalTrafficPolicy: Local`, so pymta sees the real client address. The PROXY protocol is not used.

- **On AWS**, add the annotation `service.beta.kubernetes.io/aws-load-balancer-type: nlb` in
  `pymta.service.annotations`.
- **On bare metal**, use the MetalLB pool annotation of your cluster.
- To limit who can connect while you test, set `pymta.service.loadBalancerSourceRanges` at install time with
  `--set-json`. Do not commit your own address.

Point the MX name (`mx1.mail.example.com`) at the address of the load balancer. pymta calls the backend
Service in plain HTTP. The backend exempts those routes from the HTTPS redirect, so nothing more is needed.

**Size pymta's memory** from `pymta.maxConcurrentData` and `config.maxIncomingEmailSize`. Peak memory is
`concurrent messages × maximum size × 2.2 + 64 MiB`. For example, 40 messages of 35 MiB need about 3.1 GiB.
The lab ran 4 concurrent messages with a 768 MiB limit.

**Check:** connect to the load balancer on port 25 (`openssl s_client -starttls smtp`). The greeting shows the
MX name and STARTTLS works. A message to an existing mailbox appears in the inbox, and a message to an unknown
address gets `550 5.1.1 No such recipient`.

On the lab, inbound mail was proven through an AWS NLB on port **8025**, because the network of the
workstation filters outbound port 25. Port 25 itself still has to be checked from outside.

## 10. Outbound mail through a relay

The chart configures `relay` mode only: with no relay set it sets no outbound variable, and the application
uses its own default, direct delivery, which the chart does not support (see "Before you start"). Put the three relay settings in one Secret, so that no values file
names the relay:

```bash
read -rp 'relay host:port (587, STARTTLS): ' RH; read -rp 'username: ' RU; read -rsp 'password: ' RP; echo
oc create secret generic messages-smtp-relay -n messages \
  --from-env-file=<(printf 'host=%s\nusername=%s\npassword=%s\n' "$RH" "$RU" "$RP")
unset RH RU RP
```

```yaml
smtp:
  mode: relay
  tlsSecurityLevel: secure       # mandatory STARTTLS, certificate chain and host name checked
  relay:
    existingSecret: messages-smtp-relay
    hostKey: host
    usernameKey: username
    passwordKey: password
```

The sender domain must also be verified on the relay side.

## 11. Mail domain DNS: DKIM, SPF, DMARC

Messages signs outbound mail with DKIM. It generates one key per mail domain, stores it in PostgreSQL
encrypted with `SALT_KEY`, and uses the selector `stmessages` by default (`MESSAGES_DKIM_DEFAULT_SELECTOR`).

Messages lists the records it expects for each mail domain: MX, SPF, DMARC, and DKIM
(`stmessages._domainkey.<domain>`). Read them from one of these places:

- the API: `GET /api/v1.0/maildomains/<uuid>/`, as a domain administrator;
- a Django shell in a backend pod: `MailDomain.objects.get(name="example.com").get_expected_dns_records()`.

After you publish the records, check them from a backend pod:

```bash
oc exec -n messages deploy/messages-backend -- python manage.py dns_check --domain example.com
```

The Deployment is named `<fullname>-backend`. The fullname is the release name if it contains `messages`,
and `<release>-messages` otherwise: with the release `messages`, the Deployment is `messages-backend`.

**Check:** send a mail to an external mailbox you own. Its headers show `dkim=pass` for your domain. On the
lab, the receiver reported `dkim=pass` and `dmarc=pass`. The relay also signed with the same domain, so check
that the `s=stmessages` signature is in the message.

## 12. Spam filter (optional)

Set `mpa.enabled: true` to run stock `rspamd/rspamd` with its own Valkey (bayes and history) and its own unbound
resolver. All three run under `restricted-v2`, with an arbitrary user ID, a read-only root filesystem and no
capability. The chart writes `SPAM_CONFIG` for the backend. Pin the three images by digest, as in the
overlay. unbound has no version tag, only `latest`, so pinning by digest matters even more there. The chart
includes no antivirus.

> **The Valkey of the spam filter has no password.** It relies on a NetworkPolicy to keep other pods out,
> and the chart does not write that NetworkPolicy yet (planned with lsn-operator v0.8). Until then, keep the
> namespace to Messages, or add a NetworkPolicy of your own.

- rspamd's configuration is a ConfigMap mounted in `/etc/rspamd/local.d`. Add or replace files with
  `mpa.config`.
- Greylisting is **off** by default. With greylisting on, rspamd soft-rejects the first mail from a sender, and
  Messages holds that mail back for its deferral time.
- An rspamd `reject` marks the mail as spam: Messages stores it, it does not drop it.

**Check:** send a mail containing the GTUBE test string. It is stored with `is_spam` true, while a clean mail
is stored with `is_spam` false.

## Traps

These came up while running the chart on the lab:

| Symptom | Cause and fix |
|---|---|
| Workers cannot reach the database, or a secret is missing in a worker, while the backend works. | A pod reads only its own environment. `backend.envVars` reaches the backend Deployment only. Put values that the backend **and** the workers or Jobs need in the **top-level `envVars`**. The chart README has the table of which list reaches which pod. |
| pymta rejects every message, or the backend refuses pymta's calls. | pymta does not read the top-level `envVars`. It needs `MDA_API_SECRET` too: use `secrets.existingSecret`, which the chart wires into both, or repeat the secret in `pymta.envVars`. |
| The backend liveness probe fails on `/__lbheartbeat__/` (404). | The backend has no such endpoint. `/__heartbeat__/` checks the database, so the chart uses it for readiness and startup, and a TCP probe for liveness. A database outage does not restart the pods. Keep these probes. |
| `helm upgrade` fails on a Job with "field is immutable". | A Job's pod template cannot change. Delete the previous Jobs of the release before the upgrade, or let Argo CD or the operator replace them. |
| unbound crashes when it tries to bind port 53. | Binding a port below 1024 needs a capability that `restricted-v2` does not give. unbound listens on 5353 and its Service answers on 53. A TCP probe on a port name declared for both UDP and TCP is not resolved either, so the chart probes the port number. |
| Large imports fail with a 404 on the first part, while small imports work. | AWS multipart upload IDs contain dots, and the upstream route pattern refuses them. The fix is in the STARTX backend image (from `0.10.0-startx.1`). |
| `indexPrefix` has no effect. | The upstream images do not have the `OPENSEARCH_INDEX_PREFIX` setting. Use the STARTX backend image. |
| The `search-index` Job fails with a TLS error. | `opensearch.caSecret` is missing, or points to a Secret without `ca.crt`. |
| The first login fails after the Keycloak redirect. | `OIDC_CREATE_USER` is false: keep `oidc.createUser: true`. Also check the redirect URIs of step 5. |
| OpenSearch pods are refused by the SCC, or fail with `Permission denied`. | The ServiceAccount `opensearch` is not granted `lsn-opensearch`, the cluster spec does not use that ServiceAccount, or the operator still adds its root init container (`SKIP_INIT_CONTAINER`). |

## Not covered yet

- NetworkPolicies for the Messages components. pymta sends its signed, short-lived token to the backend in
  clear inside the cluster, and the Valkey of the spam filter has no password: NetworkPolicies are the
  planned answer (lsn-operator v0.8).
- The Keycloak `identity_sync` settings. They go through `envVars` and have not been tested.
- An antivirus for the spam filter.
- Inbound mail on port 25 from the Internet: it was proven on port 8025 only.
- An installation managed by lsn-operator. This guide installs the chart by hand.

## References

- [WP-0006](../wp/WP-0006-messages-helm-chart.md): audit (N1 to N14) and test log.
- [WP-0009](../wp/WP-0009-messages-configurable-search-index.md): OpenSearch index prefix.
- [ADR-0012](../adr/ADR-0012-openshift-support-in-upstream-charts.md): common values contract of the charts.
- [ADR-0020](../adr/ADR-0020-opensearch-dedicated-scc.md): OpenSearch SCC.
- The chart README: `lsn-messages/src/helm/messages/README.md`.
