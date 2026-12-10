# Messages on the dev platform (namespace `lasuite-dev-messages`)

The STARTX Messages chart, installed by hand until operator v0.7, on the Secrets the `Suite` `messages` writes (names fixed by lsn-operator: `<suite>-<app>-<connection>`), host
`messages-dev.apps.lsnsno.startx.fr`. It keeps what the operator does not provide: the spam filter (stock rspamd, Valkey and unbound by digest), and an
**NLB** for inbound mail on the Service of pymta. The search is on the **shared OpenSearch of the platform** (`dev-opensearch`, `lasuite-dev`) since the gate of v0.6 (2026-12-10): the chart reads the Secret `messages-messages-search` that the Suite writes (`url` with its user, `ca.crt`, `indexPrefix`), see the last section. The old chart-work lab, with the proofs of WP-0006, is in [../retired-test-beds/messages-test/](../retired-test-beds/messages-test/README.md).

| File | What |
|---|---|
| `10-opensearch.yaml` | **retired**: the former dedicated one-node OpenSearch (TLS, security plugin, the SCC `lsn-opensearch`) and its NetworkPolicy. Kept for the record: the objects were deleted from the cluster by the user on 2026-12-10 (see the last section) |
| `20-issuer.yaml` | a self-signed cert-manager Issuer for the STARTTLS certificate of pymta (test only) |
| `secrets.sh` | the random Secrets `messages-secrets`, and (retired with the dedicated OpenSearch) `opensearch-admin` and `messages-opensearch` |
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

- **A chart upgrade within five minutes of the previous run fails on the finished Jobs** (found on `lasuite-dev-allinone`, 2026-12-10). The Jobs `messages-backend-migrate` and `messages-backend-search-index` are ordinary
  resources with a fixed name and `ttlSecondsAfterFinished: 300`. While they still exist, an upgrade that changes their pod template (a new environment variable, a new chart) is refused: `Job.batch … is invalid:
  spec.template … field is immutable`, the release goes to `failed` and some workloads were already rolled. The way out, done here: `oc delete job messages-backend-migrate` and `messages-backend-search-index`
  (they are finished, the chart recreates them), then the same `helm upgrade`. After the five minutes the Jobs are gone and nothing happens, which is why the upgrade of `lasuite-dev-messages` the day before went through.
  **Rule until v0.7: before a hand `helm upgrade`, delete the finished Jobs of the release** (`oc -n lasuite-dev-messages delete job -l app.kubernetes.io/instance=messages --field-selector status.successful=1`; completed
  ones only, never a running Job). It stays valid until v0.7 recreates the dev Suites under the operator and the hand installs go away. Docs and Drive have the same fixed Job names, so the rule holds for them too
  (`-l app.kubernetes.io/instance=<release>`; the three charts set that label on their Jobs, checked on the cluster with a server dry run on 2026-12-10).
  **The charts keep fixed names on purpose** (decision of `lsn-main`, 2026-12-10): lsn-operator never patches a Job, it recreates it by render hash (see [WP-0006](../../../../docs/wp/WP-0006-messages-helm-chart.md#jobs-and-upgrades)),
  and a name with a hash of the pod template would widen the gap with upstream, change the operator goldens and drop the Argo CD `Replace=true,Force=true` semantics upstream relies on.

- **The OpenSearch operator (3.0.0) creates the bootstrap pod `opensearch-bootstrap-0` only at the first reconcile.** The cluster was applied before the ServiceAccount `opensearch` and its SCC grant existed:
  the StatefulSet could not create its pod, the bootstrap pod was never created afterwards, and `opensearch-nodes-0` waited for ever for the cluster manager `opensearch-bootstrap-0` ("cluster-manager not
  discovered yet", then a failed startup probe). Nothing in the status says so. The way out, while the cluster holds no data: `oc delete opensearchcluster opensearch`, delete the PVC
  `data-opensearch-nodes-0` and the Pending `opensearch-bootstrap-data`, apply `10-opensearch.yaml` again (pods Ready in about four minutes). Grant the SCC first, then apply.
- **The Celery beat dies silently when it starts before the schema exists.** In the chart the beat is a worker with the embedded scheduler (`python worker.py --queues=management`), started at the same time as
  the `migrate` Job. On a first install the scheduler process failed on `django_celery_beat_crontabschedule` (`UndefinedTable`), the worker around it stayed `Running` and Ready, and no periodic task ran (no
  `process-pending-reindex`, so a delivered mail was never indexed). `oc rollout restart deploy/messages-worker-beat` after the `migrate` Job fixes it. Chart `0.1.0-startx.6` fixes it: the beat has an init container
  `wait-for-migrations` that waits for `manage.py migrate --check` (`lsn-messages` `d54f45eb`). With startx.5, restart the beat by hand after the first install. Proven on the dev platform on 2026-12-09: upgraded from startx.5, the beat pod's init container ends after one try (schema already up to date) and the scheduler sends `process-pending-reindex`; the wait itself was run against a fake failing `migrate --check` under `dash`, not against a real empty database.
- **Upgrade with `helm upgrade ... --reset-then-reuse-values`, not `--reuse-values`.** `--reuse-values` keeps the old values of a whole map such as `workers` and drops the defaults a new chart version adds: the first upgrade to startx.6 rendered no `wait-for-migrations` init container until it was redone with `--reset-then-reuse-values` (Helm 3.14 or later). Delete the finished Jobs of the release first (rule above), and set the source range of the NLB with `--set-json` if the values do not hold it.

## Search on the shared OpenSearch (v0.6 gate, 2026-12-10)

lsn-operator v0.6.0-rc.1 declares an `opensearch` component on the platform `dev` (`dev-opensearch` in `lasuite-dev`, one node, 2 Gi) and, for each Suite with Messages, an
`OpenSearchUser`, `OpenSearchRole` and `OpenSearchUserRoleBinding` limited to the indices that start with `<namespace>_<suite>_`. The Suite is `SearchReady=True` and writes `messages-messages-search`:
`url` (`https://<user>:<password>@dev-opensearch.lasuite-dev.svc:9200`), `ca.crt` (that cluster only) and `indexPrefix` (`lasuite-dev-messages_messages_`).

The overlay points `opensearch.existingSecret` and `opensearch.caSecret` at it and sets `opensearch.indexPrefix` (the chart does not read the prefix from the Secret: keep both equal).
Done with `helm upgrade ... --reset-then-reuse-values -f messages-overlay.yaml` (revision 7; only the OpenSearch environment variables and the CA volume changed, checked against a server-side
dry run). The `search-index` Job created the index `lasuite-dev-messages_messages_messages`, then `manage.py search_reindex --all` reindexed the 5 threads (5 succeeded, 0 failed).
Proof for `docs1`: a probe mail delivered to `docs1@mail.lsnsno.startx.fr` through the in-cluster pymta was indexed by the beat, `search_threads` on the mailbox of `docs1` returns that thread for its
keyword (1 result), none for a word that is not there, and none for the same keyword in the other mailbox; the only index visible under the prefix is that one.

The dedicated OpenSearch (`OpenSearchCluster opensearch`, its NetworkPolicy, Secrets `messages-opensearch`, `opensearch-admin`, `opensearch-ca`, PVC `data-opensearch-nodes-0`, the RoleBinding
`use-scc-lsn-opensearch`) was used by nothing since the move to the shared one and **was deleted by the user on 2026-12-10**, in `lasuite-dev-messages` and in `lasuite-demo-suite`: the cluster, its NetworkPolicy, the PVC, the three Secrets, the Role, the RoleBinding and the ServiceAccount. Checked afterwards: the shared `dev-opensearch` and `demo-opensearch` are running, `SearchReady` is `True` on `messages`, `demo` and `allinone`, and each Messages backend reaches its index through its own Secret (`lasuite-dev-messages_messages_messages`: 12 documents; the demo and `allinone` indices: 0). **One object is left**: the Secret `opensearch-dashboards-password` in both namespaces, created by the OpenSearch operator for a Dashboards that nobody deploys and not removed with the cluster; it holds a password, it is unused, and the user decides when to delete it.
