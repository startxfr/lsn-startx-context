# Messages on the dev platform (namespace `lasuite-dev-messages`)

The STARTX Messages chart, installed by hand until operator v0.7, on the Secrets the `Suite` `messages` writes (names fixed by lsn-operator: `<suite>-<app>-<connection>`), host
`messages-dev.apps.lsnsno.startx.fr`. It keeps what the operator does not provide: a **dedicated OpenSearch** (installed by hand, as before), the spam filter (stock rspamd, Valkey and unbound by digest), and an
**NLB** for inbound mail on the Service of pymta. The old chart-work lab, with the proofs of WP-0006, is in [../retired-test-beds/messages-test/](../retired-test-beds/messages-test/README.md).

| File | What |
|---|---|
| `10-opensearch.yaml` | a one-node OpenSearch (TLS, security plugin, the SCC `lsn-opensearch`), and a NetworkPolicy that limits it to its namespace and the operator |
| `20-issuer.yaml` | a self-signed cert-manager Issuer for the STARTTLS certificate of pymta (test only) |
| `secrets.sh` | the random Secrets `messages-secrets`, `opensearch-admin` and `messages-opensearch` (URL with the credentials) |
| `messages-overlay.yaml` | the overlay of the chart; the install command with the chart digest is at the top |

## Order

1. The user grants the SCC to the ServiceAccount `opensearch` (step 2 of the checklist in [../README.md](../README.md)), **then** `oc apply -f 20-issuer.yaml -f 10-opensearch.yaml` and `./secrets.sh`
   (done on 2026-12-09, in the wrong order: see the first pitfall below).
2. `messages-messages-oidc` is written by the Suite; `lasuite-s3` is copied by the user; the Suite writes `messages-messages-database` (`host`, `port`, `dbname`, `username`, `password`, `sslmode`, `ca.crt`),
   `messages-messages-cache` and `messages-messages-durable-cache` (`url`), `messages-messages-object-storage`.
3. Install the chart: the command at the top of `messages-overlay.yaml`, with the source range of the NLB set to the address you test from (never committed).
4. The checks: sign-in through the realm `messages`; an inbound mail through the NLB on port 8025 (a mailbox must exist: create the mail domain and a mailbox in a Django shell or in the admin), found by the
   search; an import `PUT` to the bucket and a multipart upload; a GTUBE mail stored as spam and a clean one not (rspamd).

5. **The lab user needs a mailbox** (found at the v0.5 gate, 2026-12-09). A sign-in alone gives "No access ... this account has not been configured to use the service": Messages creates the
   user at the first sign-in (with the full name `Docs One`) but gives it no mailbox, and nothing in the identity chain does. Realms recreated by the operator do not change this. For the lab user
   `docs1@example.com`, in a Django shell of the backend pod (`python manage.py shell`):
   ```python
   from core import models as m
   u = m.User.objects.get(email="docs1@example.com")           # exists after the first sign-in
   d = m.MailDomain.objects.get(name="mail.lsnsno.startx.fr")   # the lab inbound domain
   mb, _ = m.Mailbox.objects.get_or_create(local_part="docs1", domain=d)
   m.MailboxAccess.objects.get_or_create(mailbox=mb, user=u, defaults={"role": m.MailboxRoleChoices.ADMIN})
   m.MailDomainAccess.objects.get_or_create(maildomain=d, user=u, defaults={"role": 1})   # domain admin, the only role
   ```
   Done on 2026-12-09 for `docs1@mail.lsnsno.startx.fr`. The existing mailbox `test@mail.lsnsno.startx.fr` (inbound mail tests) has no access link. With `identity_sync` on, a mailbox created in the
   app would also create its Keycloak user; here the user comes from the realm, so the mailbox is created by hand.

## Pitfalls found on the dev platform

- **The OpenSearch operator (3.0.0) creates the bootstrap pod `opensearch-bootstrap-0` only at the first reconcile.** The cluster was applied before the ServiceAccount `opensearch` and its SCC grant existed:
  the StatefulSet could not create its pod, the bootstrap pod was never created afterwards, and `opensearch-nodes-0` waited for ever for the cluster manager `opensearch-bootstrap-0` ("cluster-manager not
  discovered yet", then a failed startup probe). Nothing in the status says so. The way out, while the cluster holds no data: `oc delete opensearchcluster opensearch`, delete the PVC
  `data-opensearch-nodes-0` and the Pending `opensearch-bootstrap-data`, apply `10-opensearch.yaml` again (pods Ready in about four minutes). Grant the SCC first, then apply.
- **The Celery beat dies silently when it starts before the schema exists.** In the chart the beat is a worker with the embedded scheduler (`python worker.py --queues=management`), started at the same time as
  the `migrate` Job. On a first install the scheduler process failed on `django_celery_beat_crontabschedule` (`UndefinedTable`), the worker around it stayed `Running` and Ready, and no periodic task ran (no
  `process-pending-reindex`, so a delivered mail was never indexed). `oc rollout restart deploy/messages-worker-beat` after the `migrate` Job fixes it. Chart `0.1.0-startx.6` fixes it: the beat has an init container
  `wait-for-migrations` that waits for `manage.py migrate --check` (`lsn-messages` `d54f45eb`). With startx.5, restart the beat by hand after the first install. Proven on the dev platform on 2026-12-09: upgraded from startx.5, the beat pod's init container ends after one try (schema already up to date) and the scheduler sends `process-pending-reindex`; the wait itself was run against a fake failing `migrate --check` under `dash`, not against a real empty database.
- **Upgrade with `helm upgrade ... --reset-then-reuse-values`, not `--reuse-values`.** `--reuse-values` keeps the old values of a whole map such as `workers` and drops the defaults a new chart version adds: the first upgrade to startx.6 rendered no `wait-for-migrations` init container until it was redone with `--reset-then-reuse-values` (Helm 3.14 or later). Delete the old Jobs of the release first, and set the source range of the NLB with `--set-json` if the values do not hold it.
