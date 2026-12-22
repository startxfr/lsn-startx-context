# The demo: La Suite numérique on an OpenShift 4.22 cluster (WP-0013 L2)

`make demo-deploy` puts **a platform `demo` with its own managed Keycloak and one Suite with Docs, Drive and Messages in one realm** on an OpenShift 4.22 cluster, so that the single sign-on (silent login) and
the global logout (OIDC back-channel logout) of [ADR-0022](../../../docs/adr/ADR-0022-single-sign-on-and-global-logout.md) can be shown. `make demo-destroy` removes it. Both are idempotent: run them again
after a failure. The guide for a person starting from an empty cluster is `docs/guides/demo-on-openshift.md` (L3, lsn-documentaliste), written from this folder.

| What | Name |
|---|---|
| platform (cluster-scoped `SuitePlatform`) | `demo`, namespace **`lasuite-demo`**: the RHBK operator (an `OperatorGroup` and a `Subscription`, Manual approval, pinned CSV), the managed Keycloak `demo-keycloak` and its database, and the shared OpenSearch `demo-opensearch` |
| Suite | `demo`, namespace **`lasuite-demo-suite`**: Docs, Drive and Messages (the Suite creates the three apps and the file scanner, operator `v0.8`), the realm **`demo`**, and the OpenSearch user and role of the Suite |
| hosts | `auth-demo`, `docs-demo`, `drive-demo`, `messages-demo` under the router wildcard domain of the cluster (read from `ingresses.config/cluster`, or `DOMAIN`) |
| S3 | the three buckets `<lab-demo-docs-bucket>`, `-drive`, `-messages` (`DEMO_PREFIX`, `REGION`), created once by the person with AWS access ([../s3/s3-sets.md](../s3/s3-sets.md), set `demo`); their Secret `lasuite-s3` is in `lasuite-demo-suite` |
| users | `admin` (the users and groups of the realm `demo` only: manage-users, view-users, query-users, query-groups and view-realm of `realm-management`) and `demo` (`demo@mail-demo.<domain>`, the mail domain of the Suite), made by `make demo-users`, which a person runs; passwords generated into `~/.config/lsn/secrets/lsn-demo.env` (mode 600, keys `DEMO_ADMIN_PASSWORD`, `DEMO_USER_PASSWORD`) on first use; and a Messages mailbox, made by Messages at the first sign-in (autojoin of the mail domain; `make demo-mailbox` only repairs it) |

## Before the first run

1. **The cluster**: OpenShift 4.22, `cluster-admin`, a default `StorageClass`, the router wildcard domain; `KUBECONFIG` pointing at it (the script refuses to guess and refuses `~/.kube/config`).
2. **The operators and the SCC, once**: lsn-operator **`v0.8` or later** (its `CatalogSource` and `Subscription`; `make demo-preflight` reads the installed CSV and says if it is older; a demo made with `v0.6` is moved in place, see [Upgrade an existing demo](#upgrade-a-demo-made-with-operator-v06)), CloudNativePG, cert-manager, the OpenSearch operator, and the SCC `lsn-opensearch` of ADR-0020 ([../opensearch/](../opensearch/README.md)). The RHBK operator is
   installed by the demo itself, in `lasuite-demo`.
3. **The S3 buckets and their Secret**, by the person with AWS access: `AWS_PROFILE=... ../s3/create-s3-set.sh demo` (buckets, CORS, IAM user and policy; it creates the Secret `lasuite-s3` in `lasuite-demo-suite` if that namespace
   exists, else run `NAMESPACE=lasuite-demo-suite ../s3/create-s3-set.sh demo --secret-only` after the first `make demo-deploy` has created the namespace, then run `make demo-deploy` again).
4. **The suite release `2027.1.0-alpha.12`** (the default of `SUITE_VERSION`, with the file scanner enabled in `manifests/20-suite.yaml`) carries the charts and the STARTX images of Docs, Drive and Messages; there is nothing else to pin or to install by hand, and `helm` is not needed.

```bash
export KUBECONFIG=~/.kube/lsnsno.kubeconfig        # the demo cluster
make demo-preflight                                # read only: the prerequisites above
make DRY_RUN=yes demo-deploy                       # print and validate, change nothing
make demo-deploy                                   # asks for confirmation; CONFIRM=yes to skip
make demo-status
make demo-destroy                                  # asks for confirmation; CONFIRM=yes to skip
```

## What `make demo-deploy` does, in order

1. Creates the two namespaces, the `OperatorGroup` and the `Subscription` of the RHBK operator in `lasuite-demo`, **approves the one InstallPlan of the pinned CSV** (any other plan is left for you) and waits for the CSV.
2. Checks that the Secret `lasuite-s3` is in `lasuite-demo-suite`, and stops with the command to run if not.
3. Applies the RBAC of the OpenSearch ServiceAccount in `lasuite-demo` (**before** the platform asks for the cluster, ADR-0020), then the `SuitePlatform` `demo` (its managed Keycloak and its `opensearch` component, one node of 500m CPU and 2 Gi) and waits for `IdentityReady` (the database, then Keycloak, then the `lsn-operator` client).
4. Applies the `Suite`, which creates `Docs`, `Drive` and `Messages` itself with their Secrets (connections, OIDC, generated keys); waits for the realm and its clients, for `SearchReady` and for the apps (`AppsReady`, then `Available`) (the operator runs `demo-opensearch`, gives the Suite its user and role, and writes the Secret `demo-messages-search`, read by the Messages overlay).
5. Does **not** make the users of the realm: since lsn-operator `v0.11` the operator disables the initial admin of Keycloak once its own client works, so the `kcadm.sh` step of earlier versions failed (and the script ended with exit 0, found at the lab rebuild of 2026-12-22). It prints the next steps instead: `make demo-users` ([../scripts/realm-users.sh](../scripts/realm-users.sh) `demo`: the admin of the realm and the user `demo`, with the client of the operator, inside the Keycloak pod; a person runs it, never an agent), the first sign-in to Messages, then `make demo-mailbox`.
6. Makes the Messages mail domain of the Suite (`mail-demo.<domain>`) with autojoin ([../scripts/messages-autojoin.sh](../scripts/messages-autojoin.sh) `demo`, a Django shell in `messages-backend`, no credential): Messages then gives `demo` its mailbox at its first sign-in.

## Safety

- **It touches only** the two namespaces (with the RHBK `Subscription`, `CSV` and `OperatorGroup` of the first) and the cluster-scoped `SuitePlatform` `demo`. `make demo-destroy` deletes the Suite (its `deletionPolicy: Delete` removes the
  realm, and its apps go with it), the `SuitePlatform`, the Subscription, CSV and OperatorGroup, then the namespaces. It refuses names that look like another environment, and a platform namespace owned by another platform.
- **It never deletes an S3 bucket.** The objects of the three buckets are removed only with `EMPTY_BUCKETS=yes` (`aws s3 rm --recursive`, with your AWS profile). The IAM user and the policy are not touched, but the Secret `lasuite-s3` lives in `lasuite-demo-suite` and goes with that namespace: after a destroy, the person with AWS access recreates it (`NAMESPACE=lasuite-demo-suite ../s3/create-s3-set.sh demo --secret-only`).
- **No secret** is printed or written into the repository. The generated lab password is the only secret kept, in `~/.config/lsn/secrets/lsn-demo.env`; `make demo-destroy` leaves it.
- **The demo needs `cluster-admin`**: it creates an OLM subscription and namespaces and approves an InstallPlan. Read `scripts/demo.sh` first; `--dry-run` shows every command.

## Upgrade a demo made with operator v0.6

A demo made by the version of this folder for operator `v0.6` has its Drive and Messages installed by hand (Helm releases `drive` and `messages` in `lasuite-demo-suite`) and a `Docs` resource applied by hand. A `Suite` of `v0.7` never takes an object that it did not create (`AppConflict`), so move them in this order. Needs the person with `cluster-admin`; the lab data of the demo is not kept.

1. **Remove the hand installs**, with `KUBECONFIG` on the demo cluster:
   ```bash
   helm -n lasuite-demo-suite uninstall drive
   helm -n lasuite-demo-suite uninstall messages
   oc -n lasuite-demo-suite delete docs docs
   oc -n lasuite-demo-suite delete secret drive-secrets messages-secrets --ignore-not-found     # the operator generates its own
   ```
   The `Suite`, its PostgreSQL, Valkey, the realm and the S3 Secret `lasuite-s3` stay. The three apps are down until step 3.
2. **Upgrade lsn-operator to `v0.7` or later** (the OLM upgrade of the lab, by lsn-main). `make demo-preflight` reads the installed version.
3. **Run `make demo-deploy` again.** It is idempotent: it applies the `Suite` on `2027.1.0-alpha.12` (the default of `SUITE_VERSION`) with the three apps enabled, the Suite creates `Docs`, `Drive` and `Messages` itself, and the script waits for `AppsReady` and `Available`. The lab user and its password are kept.

Expect that the Django keys and the Messages salt key are new (the operator generates them), so the sessions of the old install end and anything that the old Messages stored with its salt key cannot be read: the demo holds nothing that matters. Messages has **no inbound mail** until operator `v0.9`. A first Drive upload also checks the default of `AWS_S3_UPLOAD_ACL` on the demo bucket: it is confirmed by the `v0.7` gate ([v0.7-gate.md](../lasuite-dev/v0.7-gate.md)), not yet here.

## What was tested

**The version of this folder for operator `v0.8`** (the Suite creates its apps and its file scanner, suite release `2027.1.0-alpha.8`, `fileScanner` enabled, commit `d72bc4b`) **was run in place on 2026-12-10**, with operator `v0.8.0-rc.1` (the `v0.8.0` upgrade of the SNO came after). The move ran `CONFIRM=yes make demo-deploy` after a dry run and an `oc diff` that showed only the `Suite`, from 21:04:31Z to 21:06:14Z UTC: the `FileScanner` became `Available` at 21:05:11Z, and the demo `Suite` `Available` and `AppsReady`. Docs rolled twice and Drive once; the count depends on the timing. The upload checks passed (`clean.pdf` "is safe" at 21:51:41Z, `eicar.txt` "is suspicious" at 21:52:11Z), the webhook refuses unsigned calls (F8), and disabling the scanner and enabling it again keeps the keys Secret (F9). F7 and F10 were not run: the gap is accepted for `v0.8.0`. Details: [v0.8-gate.md](../lasuite-dev/v0.8-gate.md), steps 2 and 6.

**The version of this folder for operator `v0.7`** (the Suite creates its apps, suite release `2027.1.0-alpha.5`) **has run once, in place, not as a clean install** (2026-12-10, operator `v0.7.0-rc.1`): the user ran the v0.6-to-v0.7 cleanup in `lasuite-demo-suite` (`helm uninstall` of `drive` and `messages`, the hand `Docs` and the two old Secrets); lsn-main then ran `CONFIRM=yes make demo-deploy` with the folder for `v0.7` (`56d0adf`), exit 0. Preflight said "lsn-operator v0.7.0 (v0.7.0 or later: the Suite creates its apps)"; `lasuite-s3` was kept; the lab user was ready; the script found "the Messages mailbox of the demo user is there" (the database was retained). The `Suite` `demo` is on `2027.1.0-alpha.5` with every condition `True`, `AppsReady` included; `status.apps` lists Docs `6.1.1-startx.12`, Drive `1.2.0-startx.6` and Messages `0.1.0-startx.11`, all ready. Docs, Drive and Messages are owned by the `Suite`, with the values Secrets `docs-values`, `drive-values` and `messages-values`. `DRIVE_BASE_URL` is `https://drive-demo.apps.lsnsno.startx.fr` in `messages-backend`. `docs-demo`, `drive-demo` and `messages-demo` answer 200 and `auth-demo` 302. The sessions ended once, because the generated keys changed. A clean install of this version has not run yet. Everything after this paragraph was run with the version of this folder for operator `v0.6`.

**Clean install, 2026-12-10** (operator `v0.6.0`, suite release `2027.1.0-alpha.4`, on the STARTX SNO lab):

1. `make demo-destroy`, exit 0: both namespaces and the RHBK operator are removed; the buckets are kept. The Secret `lasuite-s3` went with `lasuite-demo-suite`, as written above.
2. `make demo-deploy` stopped at the S3 Secret, as designed.
3. The user ran `create-s3-set.sh demo --secret-only`. It needed a fresh `oc login` first: the 24 h `kube:admin` token had expired, and the script then reported the namespace as missing (fixed in `f5c0fc8`: it stops on an unreadable cluster). **Check `oc whoami` before you run it.** The script rotates the IAM key: the oldest of the two keys of the user was deleted.
4. `make demo-deploy` again, exit 0. The platform `demo` runs on a new RHBK (InstallPlan `install-hg7m7`); the `Suite` `demo` is on `2027.1.0-alpha.4` with every condition `True` (`SearchReady` included); all pods are ready; `docs-demo`, `drive-demo` and `messages-demo` answer 200 and `auth-demo` answers 302.

Checked on it: the Keycloak pod is `demo-keycloak-0`, Running in `lasuite-demo`, and the Secret `demo-messages-search` in `lasuite-demo-suite` has the keys `ca.crt`, `indexPrefix` and `url`.

The first sign-in to Messages followed: the user signed in to `messages-demo` as `demo@example.com` and got *No access*, as expected, with the single sign-on with Docs still holding; `make demo-mailbox` then answered "ok: the Messages mailbox of the demo user is there". Nothing is left to do on this install.

**In place, before that** (the same day, `CONFIRM=yes make demo-deploy`, exit 0, over the demo of the earlier version, suite release `2027.1.0-alpha.2` with its own OpenSearch):

- On `2027.1.0-alpha.3`, with the version of this folder for operator `v0.6` (the shared OpenSearch run by the operator): every condition `True` (`SearchReady` included), `demo-opensearch` running in `lasuite-demo` (one node, health yellow, as expected for one node), Messages reading `demo-messages-search` with `OPENSEARCH_INDEX_PREFIX=lasuite-demo-suite_demo_`, all pods ready.
- Then on `2027.1.0-alpha.4` after `31d953c` (default charts Drive `1.2.0-startx.5` and Messages `0.1.0-startx.10`, with `OIDC_OP_URL`): the Helm releases at revision 3 and deployed, without deleting a Job; `docs-backend`, `drive-backend` and `messages-backend` run `SESSION_ENGINE=cached_db` and `OIDC_OP_URL=https://auth-demo.<domain>/realms/demo`; the script reported "the Messages mailbox of the demo user is there".
- To move a demo of the earlier version in place, run `make demo-deploy` again (it is idempotent and upgrades the Suite, the platform and the Messages release), then retire the old OpenSearch by hand in `lasuite-demo-suite` (the `OpenSearchCluster` `opensearch`, the `NetworkPolicy` `opensearch-in-cluster-only`, its volume claim, the Secrets `opensearch-admin`, `messages-opensearch` and `opensearch-ca`, and the ServiceAccount `opensearch`, the Role `use-scc-lsn-opensearch` and the RoleBinding `use-scc-lsn-opensearch` that the old RBAC left there). Not `make demo-destroy` first unless the person with AWS access is there to recreate the Secret `lasuite-s3`.

**Global logout** is proven on the all-in-one Suite of the lab with the same releases ([v0.6-gate.md](../lasuite-dev/v0.6-gate.md), step 7), and **the demo has its own trace** (2026-12-10, operator `v0.6.0-rc.2`, `alpha.4`, on the earlier in-place install): two cookie jars for the user `demo` (the password piped from `DEMO_USER_PASSWORD`, never printed), session A signed in at Docs with a silent login at Drive and Messages, session B signed in at Drive with a silent login at Messages and Docs, all `/users/me` 200 with no form; then the logout started at Docs: the back-channel answers **204** at Docs, Drive and Messages and `/users/me` is 401 on the three apps for both sessions (C5, as on `allinone`: session B is ended although its Keycloak session is alive). The clients `docs`, `drive` and `messages` of the realm `demo` carry the owner tag `lasuite-demo-suite/demo` and the back-channel URL with `backchannel.logout.session.required=true`. **The Keycloak event log was not read**: the events of the realm `demo` are not enabled (`eventsEnabled` false, `adminEventsEnabled` false, listener `jboss-logging` only) and were not turned on; the proof is the `POST` and its 204 in the three backend logs. That trace was not repeated on the clean install.

It needs lsn-operator `v0.8` or later and the suite release `2027.1.0-alpha.8` or later (the preflight checks the operator).
