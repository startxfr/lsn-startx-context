# The S3 bucket for the database backups (U1 of the v0.5 plan, spike T4)

> **Status (2026-12-09): the bucket, the user and the Secret exist and wait for `v0.10`.** The operator side is lsn-operator [WP-0007](https://github.com/startxfr/lsn-operator/blob/main/docs/wp/WP-0007-suite-upgrades.md). The backup of the Keycloak database was deferred with the other CloudNativePG backups (user decision); the spike findings (the in-tree Barman support is deprecated and fails with the standard image, the plugin is a prerequisite) are in [keycloak-v0.5-lab-findings.md](../../../docs/analysis/openshift-readiness/keycloak-v0.5-lab-findings.md#4-t4-the-s3-backup-of-the-keycloak-database-spike-stopped-2026-12-09).

What the Keycloak database backup needs from the person with AWS access: **one private bucket, one IAM user that can use that bucket and nothing else, and its access key stored
as a Secret in the cluster**. Nothing here is run by Claude, and Claude never handles the key ([README](README.md)). Two ways, same result: the script (a few minutes), or the AWS and OpenShift
consoles (the GUI guide below).

| Object | Name (change it with the variables of the script) | Why |
|---|---|---|
| bucket | `startx-lsnsno-backup`, region `eu-north-1` (the SNO's) | private, ACLs disabled, encrypted (SSE-S3), HTTPS and TLS 1.2 only. The Keycloak database first, other databases later; on `v0.10` one folder per cluster, see [From `v0.11`](#from-v011-a-bucket-for-each-database) |
| IAM user | `lsnsno-kc-backup`, no console access | its single inline policy names this bucket only ([backup-iam-policy.json](backup-iam-policy.json)); it is not `lsnsno-s3` because that user already carries three bucket policies and IAM inline policies share a 2048-character limit, and a backup key should not open the app buckets |
| Secret | `lasuite-backup-s3` in the namespace `lasuite-dev` | the keys `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`, the layout that `spec.identity.keycloak.database.backup.credentialsSecretRef` of lsn-operator expects. The bucket and the region are not secret: they are written in the backup settings, not here |

## Option A: the script

From the root of the `lsn-startx-context` checkout, with an AWS CLI profile that may create buckets and IAM users, and `oc` logged in to the SNO:

```bash
cd environments/openshift/s3
export AWS_PROFILE=<your profile>
./create-backup-bucket.sh --dry-run     # prints what it would do, runs nothing
./create-backup-bucket.sh               # bucket, IAM user and policy, access key into the Secret
./create-backup-bucket.sh --check       # read-only report: bucket settings, user, policy, key id and date, Secret keys
```

- The access key goes from `aws` into `oc` through a pipe: it is not printed, not written to a file, not in a process list. The script sets `KUBECONFIG=~/.kube/lsnsno.kubeconfig` itself.
- It can be run again: an existing bucket and user are updated, an existing Secret is left alone. `--rotate` creates a new key, stores it, then deletes the old one. `--no-secret` skips the Secret (do step 5 below).
- Another bucket or user name: `BUCKET=... IAMUSER=... ./create-backup-bucket.sh`.

## Option B: the consoles

Console labels move a little between AWS releases; the settings matter, not the exact wording.

**1. Create the bucket** (AWS console, S3, *Create bucket*)

- *General purpose*, name `startx-lsnsno-backup`, region **Europe (Stockholm) eu-north-1**.
- *Object Ownership*: **ACLs disabled (recommended)**.
- *Block Public Access*: **Block all public access** (the four boxes ticked).
- *Bucket Versioning*: **Enable** (the lab bucket was created with it off; the user enabled it on 2026-12-12, see the second lifecycle rule of step 3). *Default encryption*: **SSE-S3**, bucket key disabled. Create the bucket.

**2. Bucket policy** (the bucket, *Permissions*, *Bucket policy*, *Edit*): paste this and replace `BUCKET` twice, or copy [bucket-policy.json](bucket-policy.json) and replace `__BUCKET__`.
It refuses plain HTTP and TLS older than 1.2.

```json
{"Version":"2012-10-17","Statement":[
 {"Sid":"DenyInsecureTransport","Effect":"Deny","Principal":"*","Action":"s3:*",
  "Resource":["arn:aws:s3:::BUCKET","arn:aws:s3:::BUCKET/*"],"Condition":{"Bool":{"aws:SecureTransport":"false"}}},
 {"Sid":"DenyOldTls","Effect":"Deny","Principal":"*","Action":"s3:*",
  "Resource":["arn:aws:s3:::BUCKET","arn:aws:s3:::BUCKET/*"],"Condition":{"NumericLessThan":{"s3:TlsVersion":"1.2"}}}]}
```

**3. Lifecycle rule** (the bucket, *Management*, *Create lifecycle rule*): name `abort-incomplete-multipart-uploads`, apply to all objects, action **Delete incomplete multipart uploads after 1 day**.
With versioning enabled, add a second rule `expire-noncurrent-versions` (apply to all objects, action **Expire noncurrent versions after 30 days**, as in [lifecycle.json](lifecycle.json)). Decision of lsn-security, 2026-12-12: a deleted or replaced object version is kept for 30 days, then lost, in line with the default Barman retention policy of 30 days. The user applied this 30-day lifecycle to the lab bucket on 2026-12-12 (`put-bucket-lifecycle-configuration` succeeded). In production, Object Lock in governance mode is the answer lsn-security recommends; it is not set on the lab bucket (to decide).
Do **not** add an expiry rule for the backups themselves: the backup tool deletes expired backups by its own retention policy, and a bucket rule would break the WAL chain.

**4. IAM user and policy** (IAM, *Users*, *Create user*)

- User name `lsnsno-kc-backup`, **no** console access, no group, no managed policy. A second user, for the upgrade test only (prefix `upgrade-test/`), was created the same way on 2026-12-12; its name and key stay in the user's local secrets, not here.
- Open the user, *Add permissions*, *Create inline policy*, *JSON*, paste the policy below with `BUCKET` replaced (or [backup-iam-policy.json](backup-iam-policy.json)), name it `startx-lsnsno-backup-access`.

```json
{"Version":"2012-10-17","Statement":[
 {"Sid":"ListTheBucket","Effect":"Allow",
  "Action":["s3:ListBucket","s3:GetBucketLocation","s3:ListBucketMultipartUploads"],"Resource":"arn:aws:s3:::BUCKET"},
 {"Sid":"ObjectsOfTheBucket","Effect":"Allow",
  "Action":["s3:GetObject","s3:PutObject","s3:DeleteObject","s3:AbortMultipartUpload","s3:ListMultipartUploadParts"],
  "Resource":"arn:aws:s3:::BUCKET/*"}]}
```

**5. Access key and Secret**

- IAM, the user, *Security credentials*, *Create access key*, use case **Application running outside AWS**. Do **not** download the `.csv` and do not paste the key in a chat or a file of a repository.
- Create the Secret **while the key is on screen**, in the OpenShift console (project `lasuite-dev`, *Workloads*, *Secrets*, *Create*, *Key/value secret*): name `lasuite-backup-s3`, key `AWS_ACCESS_KEY_ID` with the
  access key ID, key `AWS_SECRET_ACCESS_KEY` with the secret access key. Or in a terminal, with prompts so that the values stay out of the shell history and the process list:

  ```bash
  export KUBECONFIG=~/.kube/lsnsno.kubeconfig
  read -rsp 'AWS_ACCESS_KEY_ID: ' AK; echo; read -rsp 'AWS_SECRET_ACCESS_KEY: ' SK; echo
  oc -n lasuite-dev create secret generic lasuite-backup-s3 --from-env-file=<(printf 'AWS_ACCESS_KEY_ID=%s\nAWS_SECRET_ACCESS_KEY=%s\n' "$AK" "$SK")
  unset AK SK
  ```

- Close the AWS page: the secret access key cannot be shown again (create a new key if you missed it).

## A key limited to a prefix cannot archive

Barman's bucket check (`HeadBucket`) needs `s3:ListBucket` on the whole bucket, with no `s3:prefix` condition. A key limited to one prefix (such as `upgrade-test/`) therefore cannot archive WAL: `ContinuousArchiving` stays `False` with a `403`. Observed on the lab upgrade test on 2026-12-12, for about 9 hours.

- **Lab**: the upgrade-test key got a separate, unconditioned `s3:ListBucket` statement, `BarmanHeadBucketLabUpgradeTest`, for the gate only. The user decided it on 2026-12-13 (option A, on the advice of lsn-security). It is time-boxed: it is removed with the key at the end of the gate.
- **Production**: one bucket per `Suite` for the database backups, not a prefix in a shared bucket, because each key can list the names of all the backups in a shared bucket. The rule is the amendment of 2026-12-13 to lsn-operator [ADR-0024](https://github.com/startxfr/lsn-operator/blob/main/docs/adr/ADR-0024-per-suite-isolation-of-external-data.md) (one bucket per `Suite` for the backups of the databases) and task D5 of lsn-operator [WP-0013](https://github.com/startxfr/lsn-operator/blob/main/docs/wp/WP-0013-security-audit-hardening-plan.md).

## From `v0.11`: a bucket for each database

Read [Backups of the databases](https://github.com/startxfr/lsn-operator/blob/devel/docs/user-guide/upgrading.md#backups-of-the-databases) of the operator guide first; this section only says what changes for this note. It describes the guide at lsn-operator `473db86`, before `v0.11` is released.

- **A new database names a bucket and nothing else.** `destinationPath` is `s3://<bucket>` with no path, and the operator adds nothing to it. A destination with a path is refused (the condition is `InfrastructureReady`, `IdentityReady` for the Keycloak database), and no PostgreSQL cluster is applied. The folder of the cluster is then inside the bucket: `<name>-postgresql/` for a `Suite`, `<platform>-keycloak-db/` for the Keycloak database (guide, `upgrading.md` lines 393 to 395). The shared lab backup bucket of this note therefore serves a database that already runs on `v0.10` and nothing new.
- **The key is the isolation.** The operator does not look at who else uses a bucket (second amendment of 2026-12-13 to lsn-operator ADR-0024). It checks that the key of `credentialsSecretRef` opens the bucket, when the database is new and when its destination, its endpoint or the Secret changes; the failure reads `BackupBucketUnreachable`. One key per bucket is made by the cluster admin: the policy of the guide (`upgrading.md` lines 219 to 227) names that bucket only. [backup-iam-policy.json](backup-iam-policy.json) names the bucket the same way and adds four actions that the guide does not list (`s3:GetBucketLocation`, `s3:ListBucketMultipartUploads`, `s3:AbortMultipartUpload`, `s3:ListMultipartUploadParts`); whether the plugin needs them is not verified.
- **Create the bucket before the `Suite`.** A bucket that is not there counts as a failed check, and the `Suite` waits before it asks again; the guide gives the wait and the budget of failed checks of a namespace (`upgrading.md` lines 311 and 317).
- **A database that backs up under a prefix today keeps running** and keeps writing there. It shows the condition `BackupBucketShared` with the reason `BackupPrefix` until its backups are moved to a bucket of its own; the steps (create the bucket and the key, copy the tree, change `destinationPath` and the Secret, take a new backup, delete the old tree) are in the guide (`upgrading.md` lines 383 to 404).

## Checks

- With the script: `./create-backup-bucket.sh --check`. By hand: the bucket shows *Block all public access: On*, *Object Ownership: Bucket owner enforced*, *Default encryption: SSE-S3*; the user has one inline
  policy and one active key; `oc -n lasuite-dev get secret lasuite-backup-s3 -o go-template='{{range $k,$v := .data}}{{$k}} {{end}}'` lists the two key names (never the values).
- Then tell `lsn-main` that the Secret exists. lsn-assist runs the spike T4 from the cluster side: a throwaway Job with that Secret checks that the bucket answers (nothing printed), then a backup and a
  restore on a scratch CNPG cluster named as temporary and deleted afterwards.

## Afterwards

- **Rotation**: `./create-backup-bucket.sh --rotate`, or create a second key in the console, update the Secret, delete the old key.
- **Cost and clean-up**: a few megabytes of backups cost nothing noticeable. To remove everything after the spike: empty and delete the bucket, delete the inline policy, the access key and the user, and
  `oc -n lasuite-dev delete secret lasuite-backup-s3`.
