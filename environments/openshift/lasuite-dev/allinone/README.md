# The all-in-one Suite of the dev platform (namespace `lasuite-dev-allinone`)

WP-0013 L1, [ADR-0022](../../../../docs/adr/ADR-0022-single-sign-on-and-global-logout.md): **one `Suite` that serves Docs, Drive and Messages in one realm** (`allinone`), hosts
`docs-aio`, `drive-aio` and `messages-aio` under `apps.lsnsno.startx.fr`. It shows the single sign-on (silent login) and the global logout (OIDC back-channel logout) that the three
separate dev `Suite`s cannot show: Keycloak keeps one session per realm, and a `Suite` has one realm. 

**State: applied under the operator `v0.7.0-rc.1` on 2026-12-10** ([../v0.7-gate.md](../v0.7-gate.md), steps 3 to 5: three apps `Available`, single sign-on and global logout traced again, 204 from the three backends). The `Suite` creates and owns the three apps; nothing is applied but `00-suite.yaml`.

| File | What |
|---|---|
| [00-suite.yaml](00-suite.yaml) | the `Suite` `allinone`: the three apps with their hosts and the size of the lab, the realm `allinone`, the three buckets of the S3 set `aio`, suite release `2027.1.0-alpha.5` |

Retired at the v0.7 gate (they stay in the git history, `git log --diff-filter=D -- environments/openshift/lasuite-dev/allinone/`): `10-docs.yaml` (the hand `Docs`), `drive-overlay.yaml` and
`messages-overlay.yaml` (the Helm overlays), `secrets.sh` (`drive-secrets` and `messages-secrets`: the operator now generates `<app>-generated`). Everything the overlays carried comes from the operator and the
suite release (hosts, connections, the CA of the database, the STARTX backend images, the session engine, the media proxy); the Suite keeps only the size of the lab and `config.technicalDomain`
(`mail-aio.lsnsno.startx.fr`) of Messages. Inbound mail is off until `v0.9` (no `pymta`, no spam filter).

*The OpenSearch of this Messages is the shared one of the platform (`dev-opensearch`, `lasuite-dev`). The `Suite` writes the Secret `allinone-messages-search` (`url` with its own user, `ca.crt`, `indexPrefix`) once `SearchReady` is True, with a role limited to the indices `lasuite-dev-allinone_allinone_*`; nothing is made by hand.*

## Before applying

1. **The S3 set `aio`**, by the person with AWS access: `environments/openshift/s3/create-s3-set.sh aio` (the buckets `<lab-aio-docs-bucket>`, `-drive`, `-messages`, their CORS for the `*-aio` hosts,
   the managed policy on `<lab-app-iam-user>`) and the Secret `lasuite-s3` in this namespace. It exists and is never deleted: **never delete this namespace**.
2. **lsn-operator `v0.7`** on the SNO, and the cleanup of the hand installs of [../v0.7-gate.md](../v0.7-gate.md) (step 3: uninstall the Drive and Messages releases, delete the hand `Docs`).
   On `v0.7` a hand-made `Docs`, `Drive` or `Messages` of the same name gives `AppConflict`: the Suite never takes an object it did not create.
3. `KUBECONFIG=~/.kube/lsnsno.kubeconfig` for the shell only.

## Order

```bash
oc apply -f 00-suite.yaml        # the Suite creates the Docs, Drive and Messages resources, and the three apps come up
oc -n lasuite-dev-allinone get suite allinone -o jsonpath='{.status.apps}'   # URL, chart version and readiness of each app
```

The lab user `docs1` stays in the realm `allinone` (it is kept by `deletionPolicy: Retain`; if it is gone, make it with [../../scripts/realm-users.sh](../../scripts/realm-users.sh) `allinone`, which a person runs: the operator creates no user, and since `v0.11` it disables the initial admin of Keycloak), and the
Messages mailbox of `docs1` is created again after its first sign-in ([below](#the-lab-user-needs-a-mailbox), with the domain `mail-aio.lsnsno.startx.fr`).

## Record of the hand install (v0.6 gate, until v0.7)

What follows was run with Drive and Messages installed by hand from the overlays (kept in the git history); the traces hold for the apps themselves, whoever deploys them.

### Applied on 2026-12-10 (v0.6 gate, step 5)

Run on `v0.6.0-rc.1` with the suite release `2027.1.0-alpha.3` (`00-suite.yaml` and `10-docs.yaml` were still on `alpha.2`, on which Messages does not declare `opensearch-index-prefix` and the Suite
never becomes `SearchReady`; moved to `alpha.3` before applying).

- The `Suite`: `Available`, `ProviderAvailable`, `InfrastructureReady`, `SearchReady` and `IdentityReady` all `True`, `Progressing` and `Degraded` `False`. The Secrets `allinone-<app>-*` are there, with
  `allinone-messages-search` (the user `lasuite-dev-allinone.allinone` and its role on the indices `lasuite-dev-allinone_allinone_*` of `dev-opensearch`). `Docs`: `Available`.
- The realm `allinone` and its clients `docs`, `drive`, `messages` carry the owner tag `lasuite-dev-allinone/allinone` (O1) and the back-channel URL
  `https://<host>/api/v1.0/backchannel-logout/` with `backchannel.logout.session.required` (O2). Drive and Messages from the overlays (pinned chart digests of the checklist), all pods `Running`.
- The lab user `docs1` (`docs1@example.com`) created in the realm with `kcadm.sh` and the password of `lasuite-dev/lab-users`; its mailbox `docs1@mail-aio.lsnsno.startx.fr` created in the Django shell on the
  technical domain of this overlay (`mail-aio`, not the `mail` domain of `lasuite-dev-messages`).
- Messages search: the index `lasuite-dev-allinone_allinone_messages` exists; the role stops at its prefix (a read of `lasuite-dev-messages_*` is a 403).
- **Silent login, traced** (`curl`-like script, one password prompt): sign-in to Docs, then `GET /api/v1.0/authenticate/?silent=true` on Drive and on Messages with the same cookie jar: each goes to Keycloak with
  `prompt=none`, comes back with a `code` and a session, no login form, and `/api/v1.0/users/me/` answers 200 for `docs1@example.com` (401 before). The control, a fresh jar with no Keycloak cookie, comes back with
  `error=login_required` and no session. All three `/api/v1.0/config/` answer `FRONTEND_SILENT_LOGIN_ENABLED: true`.
- **Global logout, traced on 2026-12-10** (Drive `1.2.0-startx.5` and Messages `0.1.0-startx.10` charts: `OIDC_OP_URL` is exactly `https://auth-dev.apps.lsnsno.startx.fr/realms/allinone` on both; the `helm upgrade` of Messages
  needed the two finished Jobs `messages-backend-migrate` and `-search-index` deleted first: their pod template changed and a Job's is immutable). Two cookie jars for `docs1`, session A (sign-in at Drive, silent login
  at Messages and Docs) and session B (sign-in at Messages, silent login at Drive and Docs), then `GET /api/v1.0/logout/` at Drive with jar A, which goes through the end-session endpoint of Keycloak:

  | | Drive | Messages | Docs |
  |---|---|---|---|
  | answer of `POST /api/v1.0/backchannel-logout/` (backend log, sent by Keycloak) | **204**, "Back-channel logout successful for sub=…, sid=…" | **400**: `AttributeError: 'Settings' object has no attribute 'OIDC_OP_URL'` | **400**: "requires database-backed sessions. Current SESSION_ENGINE: …cache" |
  | session A afterwards | 401 | **200** (not ended) | 200 (not ended) |
  | session B afterwards | **401** | 200 | 200 |

  - **Drive works end to end**: the sign-out at Drive reached the back-channel of Drive. **Messages does not yet**: the STARTX backend `0.10.0-startx.3` has no `OIDC_OP_URL` setting at all (Docs and Drive define it), so the variable the chart sets is
    never read; fixed in lsn-messages `d91796e3` (setting and test), it needs the image to be rebuilt. **Docs does not**: the image `v6.1.1` ignores `SESSION_ENGINE`; it waits for the STARTX Docs backend image.
  - **Keycloak fans the logout out to every client of the session**: each of the three backends logged exactly one `POST` after the sign-out at Drive; only Drive accepted it.
  - **C5, read on Drive and Messages**: the logout token **carries `sid`** (the Drive log prints it). But every session row has `oidc_sid = None` while its ID token has a `sid` claim: django-lasuite stores
    `self._token_info.get("sid")`, the token endpoint response, which has no `sid` (the claim is in the ID token). Without a `sid` in the session the back-channel deletes **every session of the user in that app**:
    session B of Drive was ended by the logout of session A, while the Keycloak session of B was still alive (cookie present). So a sign-out on one device signs the user out of the app everywhere. The fix is one line in
    `lasuite/oidc_login/backends.py` (take `sid` from the verified ID token claims); not made: ADR-0022 allows a change to django-lasuite only for a fix that cannot be avoided, and any fork build rebuilds every app.

- **Messages re-pinned on 2026-12-10** to `messages-backend:0.10.0-startx.4` (`sha256:632e5b5765ad443f730f2646e2ca138773f880a5205ebb81917b6e774b1b7011`, built from lsn-messages `d91796e3`), chart unchanged
  (`helm upgrade`, revision 4; no Job was left to delete, the 300 s TTL had removed them). Trace again, two cookie jars for `docs1`, in both directions (A signs in at the first app, silent login at the two others; B signs in at the
  other app and gets the rest by silent login; then `GET /api/v1.0/logout/` with jar A):

  | | sign-out at Drive | sign-out at Messages |
  |---|---|---|
  | `POST /api/v1.0/backchannel-logout/` at Drive (sent by Keycloak) | **204** | **204** |
  | at Messages | **204** (was 400) | **204** |
  | at Docs | 400 (image `v6.1.1`, cache sessions) | 400 (same) |
  | `/users/me` of session A afterwards: Drive, Messages, Docs | 401, **401** (was 200), 200 | 401, 401, 200 |
  | `/users/me` of session B afterwards: Drive, Messages, Docs | 401, 401, 200 | 401, 401, 200 |

  - **Messages now ends its sessions** when the sign-out comes from either app: the `OIDC_OP_URL` setting is read, the `iss` of the logout token matches.
  - **Session B is still ended** (C5, as before): neither backend image carries the `sid` fix (lsn-django-lasuite `eea37d1`, no build), so a sign-out ends every session of the user in each app, though the Keycloak session of B is alive.
  - **Docs** waits for the suite release `alpha.4` (STARTX Docs backend `6.1.1-startx.1`, `cached_db` confirmed by the CI); not overridden by hand. The three-app proof is for then.

- **Suite and Docs moved to `2027.1.0-alpha.4` on 2026-12-10** (`00-suite.yaml`, `10-docs.yaml`, `oc apply`; the manifest `sha256:54fb9a3520d399932f893f8c1470aabbae8d20925366449d7724a976dcdbec1b`). The Docs backend is now `quay.io/startx_lsn/docs-backend:6.1.1-startx.1@sha256:bdbfe5fd3c0939389133f0e71119738df542c996b355fec5f47dcd4426bf6b07` with `SESSION_ENGINE=cached_db` and `OIDC_OP_URL=https://auth-dev.apps.lsnsno.startx.fr/realms/allinone`; `Docs` `Available`, `Progressing` and `Degraded` False. The Drive and Messages overlays needed no change (alpha.4 lists the same charts and backends). The Docs sessions were dropped once, as announced.
- **Three-app trace on alpha.4**, two cookie jars for `docs1` (A signs in at the app that logs out, silent login at the other two; B signs in at another app and gets the rest by silent login), then `GET /api/v1.0/logout/` with jar A, three times:

  | sign-out started at | Docs | Drive | Messages |
  |---|---|---|---|
  | Docs | `POST /api/v1.0/backchannel-logout/` **204** | **204** | **204** |
  | Drive | **204** | **204** | **204** |
  | Messages | **204** | **204** | **204** |

  After each of the three: `/users/me` of A and of B are 401 on Docs, Drive and Messages, and the cookie `KEYCLOAK_SESSION` of B is still in its jar. **C5 as before**: B is ended although only the Keycloak session of A was closed, in the three apps now (Docs included), because no image has the `sid` fix (lsn-django-lasuite `eea37d1`). The global logout works; its granularity is "the user", not "the device".
- **Operator `v0.6.0-rc.2`, same day** (CSV `lsn-operator.v0.6.0-rc.2`): the trace again with the logout started at Docs: back-channel **204** at Docs, Drive and Messages, `/users/me` 401 on the three apps for both sessions. The clients `docs`, `drive` and `messages` of the realm still have `backchannel.logout.url` (`https://<host>/api/v1.0/backchannel-logout/`) and `backchannel.logout.session.required=true`, and carry the owner tag `lasuite-dev-allinone/allinone`, like `serviceaccount-messages` and the realm.
- **Hand-made client and `extraClients`, traced on rc.2 (2026-12-10)** with `kcadm.sh` in `dev-keycloak-0` and `oc patch suite allinone` (the live Suite only; `00-suite.yaml` is unchanged):
  1. A client `manual-check` created by hand in the realm `allinone` (confidential, a redirect URI, back-channel URL and `backchannel.logout.session.required`), **no owner tag**. Snapshot of the attributes of every client without secrets, before and after.
  2. `spec.identity.extraClients` with an entry `test-extra` (root URL, redirect URI, back-channel URL): within 5 s the client `test-extra` exists with the owner tag `lasuite-dev-allinone/allinone`, a back-channel URL, `backchannel.logout.session.required=true`, a confidential client, and the Secret `allinone-test-extra-oidc` (keys `clientId`, `clientSecret`, `issuer`, `internalIssuer`, owned by the `Suite`). `manual-check` and the clients of the apps are **identical** to the snapshot, `manual-check` has no owner tag.
  3. A second reconcile (the entry's display name changed, so the generation changed) after changing the back-channel URL of **both** `test-extra` and `manual-check` by hand: the operator **put the URL of `test-extra` back** and **left `manual-check` as changed by hand**, still with no owner tag. A first control showed that an annotation on the Suite does not start a reconcile and that the operator does not look at Keycloak between two events (no repair within 2 minutes): drift is repaired at the next reconcile, not continuously.
  4. `extraClients` removed from the Suite: the client `test-extra` and the Secret `allinone-test-extra-oidc` were gone within 5 s. Then `manual-check` deleted by hand with `kcadm`: **no deletion was refused**. The realm is back to `docs`, `drive`, `messages`, `serviceaccount-messages` and the built-in clients; the Suite `Available` with every condition as before.
- **Browser check by the user, 2026-12-10** (`allinone` on alpha.3, Messages on `startx.4`): signing in at one app gives a session in the other two (silent login), and logging out of one app logs the user out of all three, as seen in the browser.
  **Caveat**: the traces above show that on alpha.3 the Docs back-channel still answers 400 and the Docs session survives a logout started elsewhere (`/users/me` 200). A browser can look logged out without the server having ended the
  session, so the browser check is not proof for Docs. The three-app trace on alpha.4 (STARTX Docs backend with `cached_db`) settles it.

## Kept from the retired dev test Suites

The per-app dev `Suite`s `docs`, `drive` and `messages` (`lasuite-dev-docs`, `-drive`, `-messages`, hosts `*-dev`, one realm each) were **retired on 2026-12-10** (user decision, after the v0.7 gate): `allinone` is the only test `Suite` of the dev platform. What was still useful in their READMEs is here; their manifests are in the git history (`git log --diff-filter=D -- environments/openshift/lasuite-dev/docs environments/openshift/lasuite-dev/drive environments/openshift/lasuite-dev/messages`).

### The lab user needs a mailbox

**Since 2026-12-22 it comes by itself:** [../../scripts/messages-autojoin.sh](../../scripts/messages-autojoin.sh) `allinone` makes the mail domain of this Suite
(`mail-aio.lsnsno.startx.fr`, its `technicalDomain`) with autojoin, and [../../scripts/realm-users.sh](../../scripts/realm-users.sh) `allinone` gives `docs1` the address
`docs1@mail-aio.lsnsno.startx.fr`, so Messages makes the mailbox at its sign-in. With autojoin the e-mail in Keycloak decides who gets a mailbox of the domain
(the realm admin can set e-mails): fine for the lab. The manual way below stays for the record and for a repair.

The lab user needs a mailbox (found at the v0.5 gate, 2026-12-09; to do again after a recreate: the mailboxes live in the database of the `Suite`). A sign-in alone gives "No access ... this account has not been configured to use the service": Messages creates the
user at the first sign-in (with the full name `Docs One`) but gives it no mailbox, and nothing in the identity chain does. Realms recreated by the operator do not change this. For the lab user
`docs1@example.com`, in a Django shell of the backend pod (`python manage.py shell`):
```python
from core import models as m
u = m.User.objects.get(email="docs1@example.com")           # exists after the first sign-in
d, _ = m.MailDomain.objects.get_or_create(name="mail-aio.lsnsno.startx.fr")   # the technical domain of this Suite (a recreated Suite has none)
mb, _ = m.Mailbox.objects.get_or_create(local_part="docs1", domain=d)
m.MailboxAccess.objects.get_or_create(mailbox=mb, user=u, defaults={"role": m.MailboxRoleChoices.ADMIN})
m.MailDomainAccess.objects.get_or_create(maildomain=d, user=u, defaults={"role": 1})   # domain admin, the only role
```
Done on 2026-12-10 for `docs1@mail-aio.lsnsno.startx.fr` (and for `docs1@mail.lsnsno.startx.fr` on the retired dev Suite `messages`). With `identity_sync` on, a mailbox created in the
app would also create its Keycloak user; here the user comes from the realm, so the mailbox is created by hand.

### Lessons of the hand install (v0.5 to v0.6, kept for the record)

These were found while the chart was installed by hand; the operator and the charts now cover them, except where said.

- **A chart upgrade within the TTL of the finished Jobs failed** (`Job.batch … spec.template … field is immutable`). Not an issue under the operator, which recreates a Job when its render changes, and the rule
  "delete the finished Jobs before a hand `helm upgrade`" went with the hand installs. The charts keep fixed Job names on purpose ([WP-0006](../../../../docs/wp/WP-0006-messages-helm-chart.md#jobs-and-upgrades)).
- **The Celery beat died silently when it started before the schema existed.** Fixed in the chart (`0.1.0-startx.6`, an init container `wait-for-migrations`).
- **`helm upgrade --reuse-values` dropped the defaults a new chart version adds** (use `--reset-then-reuse-values`). Not relevant under the operator, which renders from the values of the suite release.
- **The dedicated OpenSearch operator never created its bootstrap pod when the ServiceAccount was missing at the first reconcile.** Gone with the dedicated cluster (the shared OpenSearch of the platform and its SCC,
  ADR-0020, are the platform's, not the namespace's).

### Search on the shared OpenSearch (v0.6 gate, 2026-12-10, proven on the retired `lasuite-dev-messages`; `allinone` has the same wiring)

lsn-operator v0.6.0-rc.1 declares an `opensearch` component on the platform `dev` (`dev-opensearch` in `lasuite-dev`, one node, 2 Gi) and, for each Suite with Messages, an
`OpenSearchUser`, `OpenSearchRole` and `OpenSearchUserRoleBinding` limited to the indices that start with `<namespace>_<suite>_`. The Suite is `SearchReady=True` and writes `messages-messages-search`:
`url` (`https://<user>:<password>@dev-opensearch.lasuite-dev.svc:9200`), `ca.crt` (that cluster only) and `indexPrefix` (`lasuite-dev-messages_messages_`).

The operator points `opensearch.existingSecret` and `opensearch.caSecret` at it and sets `opensearch.indexPrefix` from the Secret (on the hand install the overlay did it, `helm upgrade ... --reset-then-reuse-values`, revision 7). The `search-index` Job created the index `lasuite-dev-messages_messages_messages`, then `manage.py search_reindex --all` reindexed the 5 threads (5 succeeded, 0 failed).
Proof for `docs1`: a probe mail delivered to `docs1@mail.lsnsno.startx.fr` through the in-cluster pymta (hand install, v0.6) was indexed by the beat, `search_threads` on the mailbox of `docs1` returns that thread for its
keyword (1 result), none for a word that is not there, and none for the same keyword in the other mailbox; the only index visible under the prefix is that one.

The dedicated OpenSearch (`OpenSearchCluster opensearch`, its NetworkPolicy, Secrets `messages-opensearch`, `opensearch-admin`, `opensearch-ca`, PVC `data-opensearch-nodes-0`, the RoleBinding
`use-scc-lsn-opensearch`) was used by nothing since the move to the shared one and **was deleted by the user on 2026-12-10**, in `lasuite-dev-messages` and in `lasuite-demo-suite`: the cluster, its NetworkPolicy, the PVC, the three Secrets, the Role, the RoleBinding and the ServiceAccount. Checked afterwards: the shared `dev-opensearch` and `demo-opensearch` are running, `SearchReady` is `True` on `messages`, `demo` and `allinone`, and each Messages backend reaches its index through its own Secret (`lasuite-dev-messages_messages_messages`: 12 documents; the demo and `allinone` indices: 0). **One object is left**: the Secret `opensearch-dashboards-password` in both namespaces, created by the OpenSearch operator for a Dashboards that nobody deploys and not removed with the cluster; it holds a password, it is unused, and the user decides when to delete it.

## What it proves (L4, with the user's browser)

1. Sign in to Docs; open Drive and Messages: no prompt, no click (silent login).
2. Sign out of Drive; Docs and Messages ask for a sign-in at their next request, within seconds (back-channel logout). The Keycloak event log shows the logout reaching the three clients.
3. Two browsers: what `sid` does with Keycloak (C5): without the `sid` fix of django-lasuite, a logout from one device ends every session of the user.
4. A client created by hand in the console is left alone by the operator; an `extraClients` entry is managed.

Not here: inbound mail of Messages (off until `v0.9`), NetworkPolicies (`v0.8`).
