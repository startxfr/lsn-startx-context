# Messages on the dev platform (namespace `lasuite-dev-messages`)

Since operator **v0.7** the `Suite` `messages` creates and owns the Messages resource and deploys the STARTX Messages chart itself, on the Secrets it writes (names fixed by lsn-operator:
`<suite>-<app>-<connection>`), host `messages-dev.apps.lsnsno.startx.fr`, realm `messages`. Nothing is installed by hand. The search is on the **shared OpenSearch of the platform**
(`dev-opensearch`, `lasuite-dev`): the operator wires the Secret `messages-messages-search` that the Suite writes (`url` with its user, `ca.crt`, `indexPrefix`), see the last section.
**Inbound mail is off until `v0.9`**: the operator turns off `pymta`, the spam filter and the NLB; they come back with the platform LoadBalancer.

| File | What |
|---|---|
| [00-suite.yaml](00-suite.yaml) | the `Suite` `messages`: the app with its host, the size of the lab and `config.technicalDomain`, the realm `messages`, the bucket `startx-lsnsno-messages`, suite release `2027.1.0-alpha.5` |

Retired at the v0.7 gate ([../v0.7-gate.md](../v0.7-gate.md); they stay in the git history, `git log --diff-filter=D -- environments/openshift/lasuite-dev/messages/`): `messages-overlay.yaml` (the Helm overlay),
`secrets.sh` (`messages-secrets`, and the secrets of the dedicated OpenSearch: the operator now generates `messages-generated`), `20-issuer.yaml` (the self-signed Issuer of the pymta STARTTLS certificate, test only)
and `10-opensearch.yaml` (the dedicated one-node OpenSearch, deleted by the user on 2026-12-10).

## Order

1. `lasuite-s3` is copied by the user into the namespace (it is never deleted: **never delete this namespace**), and the cleanup of [../v0.7-gate.md](../v0.7-gate.md) is done.
2. `oc apply -f 00-suite.yaml`. The Suite writes `messages-messages-oidc`, `-database` (`host`, `port`, `dbname`, `username`, `password`, `sslmode`, `ca.crt`), `-cache`, `-durable-cache`,
   `-object-storage` and `-search`, then creates the `Messages` resource. `oc -n lasuite-dev-messages get suite messages -o jsonpath='{.status.apps}'` gives the URL, the chart version and the readiness.
3. The checks: sign-in through the realm `messages`; the mailbox below; an import `PUT` to the bucket and a multipart upload; the search.

### The lab user needs a mailbox

The lab user needs a mailbox (found at the v0.5 gate, 2026-12-09; to do again after a recreate: the mailboxes live in the database of the `Suite`). A sign-in alone gives "No access ... this account has not been configured to use the service": Messages creates the
user at the first sign-in (with the full name `Docs One`) but gives it no mailbox, and nothing in the identity chain does. Realms recreated by the operator do not change this. For the lab user
`docs1@example.com`, in a Django shell of the backend pod (`python manage.py shell`):
```python
from core import models as m
u = m.User.objects.get(email="docs1@example.com")           # exists after the first sign-in
d, _ = m.MailDomain.objects.get_or_create(name="mail.lsnsno.startx.fr")   # the lab inbound domain (a recreated Suite has none)
mb, _ = m.Mailbox.objects.get_or_create(local_part="docs1", domain=d)
m.MailboxAccess.objects.get_or_create(mailbox=mb, user=u, defaults={"role": m.MailboxRoleChoices.ADMIN})
m.MailDomainAccess.objects.get_or_create(maildomain=d, user=u, defaults={"role": 1})   # domain admin, the only role
```
Done on 2026-12-09 for `docs1@mail.lsnsno.startx.fr`. The existing mailbox `test@mail.lsnsno.startx.fr` (inbound mail tests) has no access link. With `identity_sync` on, a mailbox created in the
app would also create its Keycloak user; here the user comes from the realm, so the mailbox is created by hand.

## Lessons of the hand install (v0.5 to v0.6, kept for the record)

These were found while the chart was installed by hand; the operator and the charts now cover them, except where said.

- **A chart upgrade within the TTL of the finished Jobs failed** (`Job.batch … spec.template … field is immutable`). Not an issue under the operator, which recreates a Job when its render changes, and the rule
  "delete the finished Jobs before a hand `helm upgrade`" went with the hand installs. The charts keep fixed Job names on purpose ([WP-0006](../../../docs/wp/WP-0006-messages-helm-chart.md#jobs-and-upgrades)).
- **The Celery beat died silently when it started before the schema existed.** Fixed in the chart (`0.1.0-startx.6`, an init container `wait-for-migrations`).
- **`helm upgrade --reuse-values` dropped the defaults a new chart version adds** (use `--reset-then-reuse-values`). Not relevant under the operator, which renders from the values of the suite release.
- **The dedicated OpenSearch operator never created its bootstrap pod when the ServiceAccount was missing at the first reconcile.** Gone with the dedicated cluster (the shared OpenSearch of the platform and its SCC,
  ADR-0020, are the platform's, not the namespace's).

## Search on the shared OpenSearch (v0.6 gate, 2026-12-10)

lsn-operator v0.6.0-rc.1 declares an `opensearch` component on the platform `dev` (`dev-opensearch` in `lasuite-dev`, one node, 2 Gi) and, for each Suite with Messages, an
`OpenSearchUser`, `OpenSearchRole` and `OpenSearchUserRoleBinding` limited to the indices that start with `<namespace>_<suite>_`. The Suite is `SearchReady=True` and writes `messages-messages-search`:
`url` (`https://<user>:<password>@dev-opensearch.lasuite-dev.svc:9200`), `ca.crt` (that cluster only) and `indexPrefix` (`lasuite-dev-messages_messages_`).

The operator points `opensearch.existingSecret` and `opensearch.caSecret` at it and sets `opensearch.indexPrefix` from the Secret (on the hand install the overlay did it, `helm upgrade ... --reset-then-reuse-values`, revision 7). The `search-index` Job created the index `lasuite-dev-messages_messages_messages`, then `manage.py search_reindex --all` reindexed the 5 threads (5 succeeded, 0 failed).
Proof for `docs1`: a probe mail delivered to `docs1@mail.lsnsno.startx.fr` through the in-cluster pymta (hand install, v0.6) was indexed by the beat, `search_threads` on the mailbox of `docs1` returns that thread for its
keyword (1 result), none for a word that is not there, and none for the same keyword in the other mailbox; the only index visible under the prefix is that one.

The dedicated OpenSearch (`OpenSearchCluster opensearch`, its NetworkPolicy, Secrets `messages-opensearch`, `opensearch-admin`, `opensearch-ca`, PVC `data-opensearch-nodes-0`, the RoleBinding
`use-scc-lsn-opensearch`) was used by nothing since the move to the shared one and **was deleted by the user on 2026-12-10**, in `lasuite-dev-messages` and in `lasuite-demo-suite`: the cluster, its NetworkPolicy, the PVC, the three Secrets, the Role, the RoleBinding and the ServiceAccount. Checked afterwards: the shared `dev-opensearch` and `demo-opensearch` are running, `SearchReady` is `True` on `messages`, `demo` and `allinone`, and each Messages backend reaches its index through its own Secret (`lasuite-dev-messages_messages_messages`: 12 documents; the demo and `allinone` indices: 0). **One object is left**: the Secret `opensearch-dashboards-password` in both namespaces, created by the OpenSearch operator for a Dashboards that nobody deploys and not removed with the cluster; it holds a password, it is unused, and the user decides when to delete it.
