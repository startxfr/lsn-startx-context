# The upgrade test Suite of the v0.10 gate (V3, V4, V5)

Lab material for the items V3 (an upgrade between two suite releases), V4 (the downgrade is refused) and V5 (a backup to a real bucket, then an upgrade) of
[../v0.10-gate.md](../v0.10-gate.md). A **Docs-only** `Suite` `upgrade` in its own namespace `lasuite-dev-upgrade`, on the platform `dev`, created on suite release
`2027.1.0-alpha.10`, moved to `alpha.11` under operator `v0.10.0-rc.1`, then deleted. The two lab `Suite`s (`allinone`, `demo`) stay on `alpha.11` and are not touched.
It mirrors the CI job of lsn-operator (`test/e2e/backup_test.go`, `test/e2e/testdata/backup/`); the behaviour is in
[upgrading.md](https://github.com/startxfr/lsn-operator/blob/main/docs/user-guide/upgrading.md).

**This material is a record of operator `v0.10`.** The `Suite` backs up under a path in a shared bucket, which the operator completed with the namespace and the name of the `Suite`. From `v0.11` a destination with a path is
refused for a new database: it names a bucket of its own and nothing else ([Backups of the databases](https://github.com/startxfr/lsn-operator/blob/devel/docs/user-guide/upgrading.md#backups-of-the-databases)). A run on `v0.11` needs such a bucket and a key limited to it; do not apply `10-suite.yaml` as it stands.

**Nothing here is applied by Claude.** Every cluster write below is a user action, announced to lsn-main before it is made (several sessions work on the lab), with
`KUBECONFIG=~/.kube/lsnsno.kubeconfig` in the shell only. No Secret value is in this folder: the commands pipe a Secret from one namespace to another and print nothing.

| File | What |
|---|---|
| [00-namespace.yaml](00-namespace.yaml) | the namespace `lasuite-dev-upgrade` |
| [10-suite.yaml](10-suite.yaml) | the `Suite` `upgrade`: Docs only, release `alpha.10`, PostgreSQL by CloudNativePG with `backup` to `s3://<lab-backup-bucket>/upgrade-test`, Docs media in the existing bucket `<lab-aio-docs-bucket>` |
| [20-barman-plugin.sh](20-barman-plugin.sh) | the Barman Cloud plugin `v0.16.0` pinned (SHA-256 of the upstream manifest, images by digest) and moved to the namespace of the CloudNativePG operator; `render`, `check`, `apply --yes`, `undo --yes` |
| [30-observe.sh](30-observe.sh) | read-only view of the test `Suite` (versions, gate, backup, archiving, apps, pods); `--watch` repeats it |

## Before: what the user provides (nothing is created by these files)

1. **The plugin** on the SNO (step 1). cert-manager is there already (Red Hat operator `1.21.0`).
2. **The backup bucket** `<lab-backup-bucket>` ([../../s3/backup-bucket.md](../../s3/backup-bucket.md); `create-backup-bucket.sh --check` reports it) **and a dedicated IAM user limited to the prefix
   `upgrade-test/`** (user decision of 2026-12-12, relayed by lsn-main), made by the person with AWS access: the policy is [iam-policy-upgrade-test.json](iam-policy-upgrade-test.json) (replace `__BUCKET__`).
   It is **not** `<lab-backup-iam-user>`, the Keycloak backup user. The operator adds `lasuite-dev-upgrade/upgrade-postgresql` after the prefix. **Untested, and expect a first failure**: the plugin may test the bucket with `HeadBucket`, which `s3:ListBucket` authorises
   without any prefix, so the prefix condition would deny it (`403`). If so, add a statement that allows `s3:ListBucket` on the whole bucket with no condition (see the finding below): the key can then list the object *names* of
   the bucket (the file names of the Keycloak backups), never read, write or delete them outside `upgrade-test/`. Record it and adjust the policy. `s3:ListBucketMultipartUploads` has its own statement with no
   `s3:prefix` condition, because that condition key may not be supported for it (check the IAM reference for the action when adjusting); versions cannot be erased, as `s3:DeleteObjectVersion` is not granted.
3. **Two Secrets in `lasuite-dev-upgrade`** (step 3): `upgrade-backup-s3` (keys `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`: the key of that dedicated user, created from the local secrets folder with
   `--from-file`, never `--from-literal`) and `lasuite-s3` (the Docs media bucket, copied by a pipe).

**Finding, 2026-12-13 (2e): the failure happened, and the policy now has a second `ListBucket` statement.** The Suite was applied on 2026-12-12 at 19:05:57Z. The Docs Suite was `Available`, but the cluster `upgrade-postgresql`
had `ContinuousArchiving=False` and the sidecar logged `Permission denied when accessing bucket '<lab-backup-bucket>' ... Forbidden` (`barman-cloud-check-wal-archive`, exit 4): Barman checks the bucket with a
call that needs `s3:ListBucket` with no `s3:prefix`, which `ListOnlyThePrefix` denies. IAM cannot tell that call from an unprefixed listing, so any policy that lets the check through lets the key list every object name of the
bucket. User decision 2026-12-13 (option A, chosen with lsn-main, on the recommendation of lsn-security), to be applied by the user with `policy-update` (applied on 2026-12-13 at about 04:18Z, commit 1d35a8b; ContinuousArchiving turned True at 04:19Z and the first WAL files were archived), for this lab test only: a separate statement `BarmanHeadBucketLabUpgradeTest` (`s3:ListBucket` on the bucket, no condition); the other statements are unchanged,
and read, write and delete stay limited to `upgrade-test/*`. **Time box:** the statement goes away with the dedicated access key at the end of the gate (`upgrade-test-aws.sh delete --yes`). The user applies it with
`upgrade-test-aws.sh policy-update --yes` (no new key, the Secret stays valid). **For production:** a prefix in a shared bucket does not isolate Suites, since each key lists the names of every backup; use one bucket per database,
with a key limited to it (lsn-operator ADR-0024, second amendment; WP-0013 D5).

**End of the time box, 2026-12-13 at about 05:15Z:** the user ran `upgrade-test-aws.sh delete --yes` after the Suite and the namespace were deleted (about 05:11Z and 05:14Z): the access key, the inline policy (with `BarmanHeadBucketLabUpgradeTest`) and the IAM user `<lab-upgrade-test-iam-user>` are gone, and the local key files too. The statement was in force from about 04:18Z to about 05:15Z. The objects under `upgrade-test/` of the bucket stay (about 250 MB) until the user removes them; the Barman plugin stays installed.

Decisions that stay with the user and lsn-main, written here so that they are not missed:

- **The Docs media bucket is the existing `<lab-aio-docs-bucket>`** (set `aio`), reached with the same key as `allinone`. The test uploads nothing, and no step deletes an object. If you prefer
  a bucket of its own, change `bucket.docs` and the Secret: it needs the person with AWS access.
- **Versioning of the bucket**: [../../s3/backup-bucket.md](../../s3/backup-bucket.md) says *disabled*, the gate page says *enabled*. One of the two is out of date: read it first, without changing anything
  (`aws s3api get-bucket-versioning --bucket <lab-backup-bucket>`, or `create-backup-bucket.sh --check`), then correct the page or the guide, and have it enabled before V5 (the safety net against a leaked key).

## Order

Take a BEFORE trace of the lab first (read-only), and the AFTER trace after each step marked with a trace:

```bash
export KUBECONFIG=~/.kube/lsnsno.kubeconfig
T=environments/openshift/lasuite-dev/scripts/trace.sh
NS="lasuite-dev lasuite-dev-allinone lasuite-demo lasuite-demo-suite lasuite-dev-upgrade"
$T --label before-upgrade-test --namespaces "$NS"
```

| Step | What | Who | Cluster write |
|---|---|---|---|
| 0 | `20-barman-plugin.sh check` and `render` (the second reads GitHub, writes `~/.local/state/lsn-gate/barman-plugin-v0.16.0.yaml`): read it, see the changes it prints | anyone | no |
| 1 | the plugin: `20-barman-plugin.sh apply --yes` (retries while the cert-manager webhook starts, then waits for `deployment/barman-cloud` in `openshift-operators`); then `check`: the CRD `objectstores.barmancloud.cnpg.io`, the Service with the label `cnpg.io/pluginName` | **user** | yes |
| 2 | the namespace: `oc apply -f 00-namespace.yaml` | **user** | yes |
| 3 | the two Secrets (see below): `upgrade-backup-s3` from the key file of the dedicated user, `lasuite-s3` by a pipe; nothing printed | **user** | yes |
| 4 | the test Suite on `alpha.10`: `oc apply -f 10-suite.yaml`; `30-observe.sh --watch`: Docs `Available`, `status.version` `2027.1.0-alpha.10`, an `ObjectStore` `upgrade-postgresql-backup`, the cluster `ContinuousArchiving=True` (**V5, first half**); read the prefix `upgrade-test/` in the bucket (the person with AWS access) | **user** | yes |
| 5 | the move: `oc -n lasuite-dev-upgrade patch suite upgrade --type merge -p '{"spec":{"version":"2027.1.0-alpha.11"}}'`; watch: `UpgradeBackupPending`, the `Backup` `upgrade-pre-2027.1.0-alpha.11` `completed`, then `AppsReady` says `upgrading to 2027.1.0-alpha.11: Docs`, and `status.version` changes **only at the end** (**V3**, **V5**). Expected for a Docs-only Suite: no pod rolls (alpha.11 changes Drive only; *to check*). Trace: `$T --label after-upgrade-test-move --namespaces "$NS" --wait` then `$T compare` | **user** | yes |
| 6 | the refusal: patch `spec.version` back to `2027.1.0-alpha.10`; expected `ReleaseResolved=False` `DowngradeRefused`, a Warning event, nothing rolls, `Available` stays True (**V4**); then put `alpha.11` back | **user** | yes |
| 7 | read the result: `oc -n lasuite-dev-upgrade get events --field-selector type=Warning`, the `Backup`, the bucket (completed backup and WAL files under `upgrade-test/`) | anyone | no |
| 8 | the end: `oc -n lasuite-dev-upgrade delete suite upgrade`, wait, `oc delete -f 00-namespace.yaml`. The realm `upgrade` goes with the Suite; no bucket and no object is deleted, so the backup files stay under `upgrade-test/` until someone removes them (the person with AWS access) | **user** | yes |
| 9 | the plugin stays for V5 and V6; `20-barman-plugin.sh undo --yes` removes it (it refuses while an `ObjectStore` exists or when it cannot tell, because deleting the CRD deletes them) | **user** | yes |

Step 3, the two Secrets. Nothing is printed, written or kept in the shell history. Never `apply` a Secret here: it would write the whole Secret, data included, in the annotation
`kubectl.kubernetes.io/last-applied-configuration`, readable by anyone who can read the metadata of Secrets. Use `create`, which fails if the Secret exists (delete it first).

```bash
# the backup key: the dedicated user for upgrade-test/; the two key files are made by the user in the local secrets folder (mode 600), one value per file
oc -n lasuite-dev-upgrade create secret generic upgrade-backup-s3 \
  --from-file=AWS_ACCESS_KEY_ID=$HOME/.config/lsn/secrets/<file with the key id> \
  --from-file=AWS_SECRET_ACCESS_KEY=$HOME/.config/lsn/secrets/<file with the secret key>
oc -n lasuite-dev-upgrade label secret upgrade-backup-s3 lsn.startx.fr/purpose=upgrade-test

# the Docs media key: copied from allinone, from type and data only (no labels, no annotations, no owner); `create`, never `apply`
oc -n lasuite-dev-allinone get secret lasuite-s3 -o json \
  | python3 -I -c 'import json,sys; s=json.load(sys.stdin); json.dump({"apiVersion":"v1","kind":"Secret","type":s.get("type","Opaque"),"data":s["data"],"metadata":{"name":"lasuite-s3","labels":{"lsn.startx.fr/purpose":"upgrade-test"}}},sys.stdout)' \
  | oc -n lasuite-dev-upgrade create -f -
oc -n lasuite-dev-upgrade get secret upgrade-backup-s3 lasuite-s3     # names and ages only; never use -o yaml here
```

## Traces to take (all read-only)

- BEFORE the plugin (step 1): `trace.sh --label before-upgrade-test`; AFTER it, `--wait`: nothing else of the lab may change (CloudNativePG keeps its pod in `openshift-operators`; one new Deployment `barman-cloud`).
- BEFORE and AFTER step 5 on the five namespaces above. The lab `Suite`s are in the trace to show they did not move.
- `30-observe.sh` output at each step (paste it in the gate page, with the times in UTC).

## What to watch, and what would be a finding

- **The plugin Pod does not start** (step 1): the SCC refused it. The script drops `runAsUser: 10001`/`runAsGroup: 10001` of the container so that the `restricted-v2` SCC assigns a UID; if it is still
  refused, `oc -n openshift-operators describe replicaset -l app=barman-cloud` names the SCC; the fallback is `oc adm policy add-scc-to-user nonroot-v2 -z plugin-barman-cloud -n openshift-operators`
  (a cluster-wide permission: review with lsn-security before). The sidecar that the plugin adds to the PostgreSQL pods of the `Suite` runs under the SCC of `lasuite-dev-upgrade`: watch that the
  cluster Pods start (step 4).
- **`ProviderMissing`** on the Suite or the platform: the CRD is not there, or cert-manager is absent (`20-barman-plugin.sh check`).
- **`UpgradeBackupFailed`**: read the message (bad key, bucket, endpoint), fix it, delete the failed `Backup` `upgrade-pre-2027.1.0-alpha.11`; the Suite takes another (that is V7).
- **An app that rolls at step 5**: record which one and why (the release diff of `alpha.10` and `alpha.11` lists what changes).
- **Docs on the realm `upgrade`**: nobody signs in during the test (no user exists in this realm); an HTTP check of the route `docs-upg.apps.lsnsno.startx.fr` is enough.

## Accepted risks (lsn-security review of the plugin, 2026-12-12)

- The upstream `ClusterRole` `plugin-barman-cloud` gives cluster-wide `get`, `list`, `create` and `delete` on Secrets, and `create` on roles and rolebindings, to a Deployment that runs in
  `openshift-operators`, a namespace shared by every OLM operator. That is upstream's need (the plugin manages the certificates and the credentials of the clusters it serves): no change here,
  written down. Remove the plugin (step 9) when V5 and V6 are done.
- The plugin Pod runs without the fixed UID `10001` (the SCC assigns one) and with the log level `info` instead of `debug`: two of the counted changes of `20-barman-plugin.sh`.
- The self-signed `Issuer` and the mTLS certificates between CloudNativePG and the plugin are the upstream design, internal to the cluster.
- The copies of the two Secrets live as long as the namespace: delete it the same day (step 8).

## Undo

Steps 8 and 9 undo everything except the objects of the bucket. If the test stops half way: delete the Suite (it may stay `Progressing`; the namespace goes with it), keep the plugin.

## Closure of the test (2026-12-13)

- The `Suite` `upgrade` and its namespace were deleted on 2026-12-13 (about 05:11Z and 05:14Z), after V7; the copies of the two Secrets went with the namespace.
- The access key, the inline policy (with the statement `BarmanHeadBucketLabUpgradeTest`) and the IAM user of `upgrade-test/` were deleted by `upgrade-test-aws.sh delete --yes` at about 05:15Z; the local key files were removed.
- The 16 objects under `upgrade-test/` were deleted by the user: the two base backups (`20261213T042524` and `20261213T050329`), the WAL files 01 to 0A and their two `.backup` files. The bucket has versioning enabled, so these are delete markers: the old versions stay as noncurrent versions for 30 days, by the lifecycle rule `expire-noncurrent-versions`. Nothing outside the prefix was touched.
- AWS side closed for this test: no key, no user, no policy, and no visible object.
- The Barman Cloud plugin `v0.16.0` stays on the SNO, with its CRD and no `ObjectStore`, until V6 is done; then its step 9 removes it.
