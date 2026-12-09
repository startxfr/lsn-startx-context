# Messages on the dev platform (namespace `lasuite-dev-messages`)

The STARTX Messages chart, installed by hand until operator v0.8, on the Secrets the `Suite` `messages` writes (names fixed by lsn-operator: `<suite>-<app>-<connection>`), host
`messages-dev.apps.lsnsno.startx.fr`. It keeps what the operator does not provide: a **dedicated OpenSearch** (installed by hand, as before), the spam filter (stock rspamd, Valkey and unbound by digest), and an
**NLB** for inbound mail on the Service of pymta. The old chart-work lab, with the proofs of WP-0006, is in [../retired-test-beds/messages-test/](../retired-test-beds/messages-test/README.md).

| File | What |
|---|---|
| `10-opensearch.yaml` | a one-node OpenSearch (TLS, security plugin, the SCC `lsn-opensearch`), and a NetworkPolicy that limits it to its namespace and the operator |
| `20-issuer.yaml` | a self-signed cert-manager Issuer for the STARTTLS certificate of pymta (test only) |
| `secrets.sh` | the random Secrets `messages-secrets`, `opensearch-admin` and `messages-opensearch` (URL with the credentials) |
| `messages-overlay.yaml` | the overlay of the chart; the install command with the chart digest is at the top |

## Order

1. `oc apply -f 20-issuer.yaml -f 10-opensearch.yaml` and `./secrets.sh` (done on 2026-12-09). The OpenSearch pods wait for the ServiceAccount `opensearch`: the user grants it the SCC (step 2 of the
   morning checklist in [../README.md](../README.md)).
2. `messages-oidc` comes from `../keycloak/realms.sh`; `lasuite-s3` is copied by the user; the Suite writes `messages-messages-database` (`host`, `port`, `dbname`, `username`, `password`, `sslmode`, `ca.crt`),
   `messages-messages-cache` and `messages-messages-durable-cache` (`url`), `messages-messages-object-storage`.
3. Install the chart: the command at the top of `messages-overlay.yaml`, with the source range of the NLB set to the address you test from (never committed).
4. The checks: sign-in through the realm `messages`; an inbound mail through the NLB on port 8025 (a mailbox must exist: create the mail domain and a mailbox in a Django shell or in the admin), found by the
   search; an import `PUT` to the bucket and a multipart upload; a GTUBE mail stored as spam and a clean one not (rspamd).
