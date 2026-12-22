# S3 buckets for the all-in-one Suite (`aio`), the demo (`demo`) and the release gate (`gate`)

WP-0013 (L1 and L2) needs two more sets of three buckets, each with its IAM access and the Secret `lasuite-s3` in the namespace that uses it. Decided by the user on 2026-12-09.
Nothing here is run by Claude, and Claude never handles a key ([README](README.md)). Two ways, same result: the script `create-s3-set.sh`, or the AWS and OpenShift consoles (below).

| | `aio` (the all-in-one `Suite`, L1) | `demo` (the `make demo-deploy` platform, L2) |
|---|---|---|
| Buckets | `<lab-aio-docs-bucket>`, `-drive`, `-messages` | `<lab-demo-docs-bucket>`, `-drive`, `-messages` |
| Settings | as the dev buckets: private, ACLs disabled, SSE-S3, HTTPS and TLS 1.2 only, abandoned multipart uploads aborted after 1 day | the same |
| CORS (`PUT`, `ETag` exposed) | drive and messages only, for `https://drive-aio.apps.lsnsno.startx.fr` and `https://messages-aio.apps.lsnsno.startx.fr` | the same for `drive-demo` and `messages-demo` |
| IAM user | the existing `<lab-app-iam-user>` (its own new user from the rebuild of 2026-12-22, see below) | a new `<lab-demo-iam-user>` |
| IAM policy | one **managed** policy `<lab-aio-policy>` for the three buckets, attached to the user | one managed policy `<lab-demo-policy>`, attached to its user |
| Secret `lasuite-s3` | in `lasuite-dev-allinone`, with a new key of `<lab-app-iam-user>` (or copied from a namespace named in `COPY_FROM`: same user, same key) | in `lasuite-demo-suite` (the namespace of the Suite), with a new key of `<lab-demo-iam-user>` |
| Lifetime | kept with the lab | created once; `make demo-destroy` empties the buckets and never deletes them |

Why a managed policy, not three more inline ones: IAM inline policies of a user share a 2048-character limit (white space not counted). The three dev policies take about 1300 characters, a grouped policy
for three more buckets about 620, so the total (about 1900, before the policy names) would sit right at the limit and leave nothing for a fourth set. A managed policy has its own 6144-character limit, does
not count toward the 2048, and one user can carry ten of them. `demo` has its own user, because its key has another life (destroyed and recreated with the demo).

## The lab rebuild of 2026-12-22: new `aio` and `demo` sets

For the rebuild of the lab from `v0.11.2` ([v0.11.2-rebuild.md](../lasuite-dev/v0.11.2-rebuild.md)) the sets `aio` and `demo` get new names, never
published (user decision of 2026-12-18): new `AIO_` and `DEMO_` lines in `~/.config/lsn/s3-lab.env`. `aio` now gets its own IAM user, as
`demo` and `gate` do: the script creates the user when it does not exist, and reuses it when it does. The old buckets, users and policies are
retired by the user outside the rebuild: the scripts never delete a bucket.

## The set `gate` (release gate of `v0.11.0-rc.2`)

A third set, for the platform that the gate of a release candidate installs on the lab SNO: Docs and Messages need their buckets (Drive gets its bucket too, the script makes the three of a set).
Same settings as the two sets above, same script: `./create-s3-set.sh gate`.

| | `gate` |
|---|---|
| Buckets | `<lab-gate-prefix>-docs`, `-drive`, `-messages` |
| CORS (`PUT`, `ETag` exposed) | drive and messages only, for `https://drive-gate.<lab domain>` and `https://messages-gate.<lab domain>`; another host name word: `HOSTSUFFIX=<word>` |
| IAM user | a new `<lab-gate-iam-user>` (created), because its key has its own life: it is replaced or deleted with the gate platform |
| IAM policy | one managed policy `<lab-gate-policy>` for the three buckets, attached to its user |
| Secret `lasuite-s3` | in `lasuite-dev-gate`, with a new key of `<lab-gate-iam-user>` |
| Cluster | the lab SNO: `KUBECONFIG` is always `~/.kube/lsnsno.kubeconfig` (an exported one is ignored) and `DOMAIN` is the lab domain, as for `aio` |

The three names are **required** as `GATE_PREFIX`, `GATE_IAMUSER` and `GATE_POLICY`, in the environment or in the local file `~/.config/lsn/s3-lab.env` (template: [s3-lab.env.template](s3-lab.env.template)). This holds for every set (`AIO_`, `DEMO_`, `GATE_`): the script never falls back to the plain `PREFIX`, `IAMUSER` or `POLICY`, because the plain `IAMUSER` of the file is the IAM user of the database backups (a set that used it would attach its policy to that user, put a new key of it in its Secret, and with `--rotate` delete the key that the backups use). A missing one stops the script and names it.
`REGION` is the one of the file. The names are never printed (`<PREFIX>`, `<IAMUSER>`, `<POLICY>`), and neither is a key. The older `lasuite-gate` plan of ADR-0021 (v0.4) stays abandoned: this set is new.

What you run, once, on your workstation (names only, never a key):

```bash
# 1. the names: add the three GATE_ lines to the file (the template shows them; the file stays outside every repository, mode 600)
[ -e ~/.config/lsn/s3-lab.env ] || { mkdir -p ~/.config/lsn && install -m 600 s3-lab.env.template ~/.config/lsn/s3-lab.env; }   # only if there is no file yet
${EDITOR:-vi} ~/.config/lsn/s3-lab.env                           # replace <lab-gate-prefix>, <lab-gate-iam-user>, <lab-gate-policy> by your names
cd environments/openshift/s3 && export AWS_PROFILE=<your profile>
# 2. what it would do
./create-s3-set.sh gate --dry-run
# 3. do it: buckets, CORS, user, managed policy, the key straight into the Secret lasuite-s3
./create-s3-set.sh gate
# 4. read-only report
./create-s3-set.sh gate --check
```

If the namespace `lasuite-dev-gate` does not exist yet when step 3 runs, the script stops after the buckets and the policy and tells you: create the namespace, then `./create-s3-set.sh gate --secret-only`.
Run again at any time: buckets and the policy are updated, an existing Secret is left alone, `--rotate` replaces the key. Tell `lsn-main` when the Secret exists.

## Option A: the script

From the root of the `lsn-startx-context` checkout, with an AWS CLI profile that may create buckets and IAM users and policies, and `oc` logged in to the SNO:

```bash
cd environments/openshift/s3
export AWS_PROFILE=<your profile>
./create-s3-set.sh aio  --dry-run     # prints what it would do, runs nothing
./create-s3-set.sh aio                # buckets, CORS, managed policy attached to <lab-app-iam-user>, Secret copied
./create-s3-set.sh demo               # buckets, CORS, user <lab-demo-iam-user>, managed policy, new key into the Secret
./create-s3-set.sh aio --check        # read-only report (also for demo and gate)
```

- The key goes from `aws` into `oc` through a pipe: not printed, not in a file, not in a process list. The script sets `KUBECONFIG=~/.kube/lsnsno.kubeconfig` itself.
- If the namespace of the Secret does not exist yet (`lasuite-dev-allinone` or `lasuite-demo-suite` come with the Suite or `make demo-deploy`), it tells you and stops after the buckets: run it again with `--secret-only` later.
- It can be run again: buckets and the policy are updated, an existing Secret is left alone. `--rotate` (demo) replaces the key; for `aio` the Secret holds a new key of `<lab-app-iam-user>` unless `COPY_FROM=<namespace>` names a namespace that holds the Secret to copy (`--new-key` forces a new key even then); `--no-secret` skips the Secret.
- Other names or domain: `DEMO_PREFIX=... DEMO_IAMUSER=... DEMO_POLICY=... DOMAIN=... NAMESPACE=... ./create-s3-set.sh demo`. The names of a set are always the qualified ones (`AIO_`, `DEMO_`, `GATE_`): the plain `IAMUSER` of the file is the user of the database backups, and a set never reads it.

## Option B: the consoles

Per bucket, follow steps 1 to 3 of [backup-bucket.md](backup-bucket.md) with the names above (create the bucket as private with ACLs disabled and SSE-S3, paste the bucket policy of
[bucket-policy.json](bucket-policy.json), add the lifecycle rule that aborts incomplete multipart uploads after 1 day), and **do not** add an expiry rule. Then, for the **drive and messages buckets only**, add CORS
(S3, the bucket, *Permissions*, *Cross-origin resource sharing*, *Edit*), with the origin of the set:

```json
[{"ID":"browser-uploads","AllowedOrigins":["https://drive-aio.apps.lsnsno.startx.fr"],"AllowedMethods":["PUT"],"AllowedHeaders":["*"],"ExposeHeaders":["ETag"],"MaxAgeSeconds":3000}]
```

(`messages-aio` for the messages bucket; `drive-demo` and `messages-demo` for the demo.) The docs bucket has no CORS: Docs uploads through its backend.

**The IAM policy** (IAM, *Policies*, *Create policy*, *JSON*): name `<lab-aio-policy>` (or `-demo-`), with the three bucket names of the set:

```json
{"Version":"2012-10-17","Statement":[
 {"Sid":"ListTheBuckets","Effect":"Allow",
  "Action":["s3:ListBucket","s3:GetBucketLocation","s3:ListBucketMultipartUploads","s3:GetBucketCORS"],
  "Resource":["arn:aws:s3:::PREFIX-docs","arn:aws:s3:::PREFIX-drive","arn:aws:s3:::PREFIX-messages"]},
 {"Sid":"ObjectsOfTheBuckets","Effect":"Allow",
  "Action":["s3:GetObject","s3:PutObject","s3:DeleteObject","s3:AbortMultipartUpload","s3:ListMultipartUploadParts"],
  "Resource":["arn:aws:s3:::PREFIX-docs/*","arn:aws:s3:::PREFIX-drive/*","arn:aws:s3:::PREFIX-messages/*"]}]}
```

(`PREFIX` is `<lab-aio-prefix>` or `<lab-demo-prefix>`.) Then:

- **aio:** IAM, *Users*, `<lab-app-iam-user>`, *Add permissions*, *Attach policies directly*, tick `<lab-aio-policy>`. Nothing else changes for the user, its key is unchanged.
- **demo:** IAM, *Users*, *Create user* `<lab-demo-iam-user>` (no console access), attach `<lab-demo-policy>`, then *Security credentials*, *Create access key*, use case **Application running outside AWS**. Do not download the `.csv`.

**The Secret `lasuite-s3`** (keys `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`), with `KUBECONFIG=~/.kube/lsnsno.kubeconfig`:

- **aio**, copy an existing one, if a namespace still holds it (no key is typed or shown; `<namespace>` is that namespace):

  ```bash
  oc -n <namespace> get secret lasuite-s3 -o json \
    | python3 -c 'import json,sys; s=json.load(sys.stdin); print(json.dumps({"apiVersion":"v1","kind":"Secret","metadata":{"name":"lasuite-s3","namespace":"lasuite-dev-allinone"},"type":s.get("type","Opaque"),"data":s["data"]}))' \
    | oc apply -f -
  ```

  Otherwise create a new access key of `<lab-app-iam-user>` (IAM, *Users*, `<lab-app-iam-user>`, *Security credentials*, *Create access key*; a user has two keys at most) and store it as for the demo below, in `lasuite-dev-allinone`.

- **demo**, with the new key on screen, in the OpenShift console (project `lasuite-demo-suite`, *Workloads*, *Secrets*, *Create*, *Key/value secret*, name `lasuite-s3`), or with prompts:

  ```bash
  read -rsp 'AWS_ACCESS_KEY_ID: ' AK; echo; read -rsp 'AWS_SECRET_ACCESS_KEY: ' SK; echo
  oc -n lasuite-demo-suite create secret generic lasuite-s3 --from-env-file=<(printf 'AWS_ACCESS_KEY_ID=%s\nAWS_SECRET_ACCESS_KEY=%s\n' "$AK" "$SK")
  unset AK SK
  ```

## Checks and afterwards

- `./create-s3-set.sh aio --check` (or `demo`, or `gate`): for each bucket *public access block* four times `True`, *encryption* `AES256`, *ownership* `BucketOwnerEnforced`, the CORS origin on drive and messages, the attached policy, the user's
  key (id, status, date), and the names of the Secret's keys (never the values).
- Tell `lsn-main` when a Secret exists. For `aio`, lsn-assist then runs L1; for `demo`, `make demo-deploy` (L2) reads the Secret.
- **Another cluster** (the demo guide, L3): the same buckets, CORS, policy, user and Secret anywhere with an S3 endpoint; only the names, the region (`REGION`) and the origins (`DOMAIN`) change.
- **Clean-up** of a set: empty each bucket (S3 console, *Empty*), delete it, delete the managed policy after detaching it, delete the user and its key (demo), and the Secret. `make demo-destroy` never does it for you.

## What the lab buckets hold (read only)

`bucket-report.sh` lists, for each lab bucket (the three dev buckets of the retired Suites, the sets `aio` and `demo`, the backup bucket), whether it exists, its versioning, its number of objects and its size. It changes and deletes nothing;
run it with `AWS_PROFILE=<profile> ./bucket-report.sh`, on your workstation (Claude never runs it).
