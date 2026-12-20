# External S3 for the SNO (WP-0003)

AWS S3 buckets in the same account and region as the SNO (the lab region), created by a **person** with their own AWS access.
This is the "external S3" of [ADR-0010](../../../docs/adr/ADR-0010-infrastructure-providers.md): ODF is not available on SNO, and
MinIO community is archived. **Nothing here is executed by Claude, and Claude never handles AWS keys.** The access key goes to the
user's local secret files outside any repository (mode 600, in a directory such as `~/.config/lsn/secrets/` with mode 700; no shared vault yet, to decide when more people join), never to a file in a repository, never to a chat.

**Names of the lab buckets, users and region.** This repository is public, so the scripts of this folder (`create-backup-bucket.sh`, `create-s3-set.sh`, `bucket-report.sh`) and `../demo/scripts/demo.sh` keep **no default** for a bucket, a prefix, an IAM user, a policy or the region. You give them in the environment, or in the local file `~/.config/lsn/s3-lab.env` that you create once from [s3-lab.env.template](s3-lab.env.template) (names only, never a key; mode 600, owned by you). [lab-env.sh](lab-env.sh) reads it (never sources it), checks the owner, the mode and a strict pattern for each value, stops by naming the variable that is missing or invalid, and filters the output of the script so that a value is shown as `<NAME>` and an AWS access key id as `<ACCESS_KEY_ID ...abcd>` (its last 4 characters). In this folder and in the pages around it, a name written as `<lab-...>` is such a placeholder. Tests with made-up names and stubs, nothing against AWS: `./lab-env-test.sh`.

Files (drafts, for review by lsn-main before they go to the user):

| File | What it is |
|---|---|
| `iam-policy.json` | identity policy of the one IAM user, for one bucket (one inline policy per bucket). `s3:GetBucketCORS` is in the bucket-level statement: it is read-only, and lsn-operator reads the CORS of the Drive and Messages buckets to check them (HeadBucket is covered by `s3:ListBucket`) |
| `bucket-policy.json` | denies plain HTTP and TLS older than 1.2 |
| `cors.json` | CORS for browser uploads from the SNO apps domain (Drive and Messages buckets only) |
| `encryption.json` | default encryption SSE-S3 (AES256) |
| `lifecycle.json` | aborts abandoned multipart uploads after 1 day, expires noncurrent versions after 30 days (it only acts on a versioned bucket: the backup bucket; the app-data buckets are not versioned) |

**Backup bucket (v0.5 plan, spike T4):** a fourth, separate bucket with its own IAM user and the Secret `lasuite-backup-s3`, for the database backups. Versioning is **enabled** on it (script and `--check`; user decision of 2026-12-12), and the lifecycle keeps noncurrent versions 30 days, as long as Barman's retention. On a bucket created before, apply the lifecycle with `aws s3api put-bucket-lifecycle-configuration --bucket <lab-backup-bucket> --lifecycle-configuration file://lifecycle.json` (from this folder; it holds both rules of the bucket). Object Lock (governance mode) is for production, decided with the retention of the backups, and is not set on the lab bucket. Script
[create-backup-bucket.sh](create-backup-bucket.sh), console guide and what it creates in [backup-bucket.md](backup-bucket.md), policy [backup-iam-policy.json](backup-iam-policy.json).

**All-in-one, demo and gate buckets (WP-0013, and the gate of `v0.11.0-rc.2`):** more sets of three buckets, each with its IAM access and its Secret `lasuite-s3`: script [create-s3-set.sh](create-s3-set.sh), what it creates and the console guide in [s3-sets.md](s3-sets.md).

`__BUCKET__` is replaced by the bucket name at run time. The apps domain in `cors.json` (`apps.lsnsno.startx.fr`) is the one of this lab.

## One bucket per app, one IAM user

lsn-operator ([its ADR-0005](https://github.com/startxfr/lsn-operator), `ExternalComponent`) wants **one bucket per app**, or credentials able to
create them: Docs and Drive both write at the bucket root, and a shared bucket also shares lifecycle and CORS. So the SNO has **three
buckets, `docs`, `drive` and `messages`, and one IAM user** whose policy is attached once per bucket. (An earlier draft of this package
used a single bucket; lsn-main to confirm with the user, the files do not change, only the loop below.)

**From operator `v0.11`** (read in the lsn-operator guide at `473db86`, [Backups of the databases](https://github.com/startxfr/lsn-operator/blob/devel/docs/user-guide/upgrading.md#backups-of-the-databases), section "Where the operator may call"; the guide is not released yet):

- The `SuitePlatform` can list the S3 services that its `Suite`s may use in `spec.allowedS3Endpoints`. The list also limits the external `objectStorage` of the `Suite`s, so the buckets of this package are covered by it (`upgrading.md` lines 257 to 264).
- With no list, only AWS S3 is allowed for the backups. With a list, only what it names is allowed, **AWS included**: a platform that sets the list and whose `Suite`s use AWS S3 must name it (`upgrading.md` lines 257 to 260 give the form). The `SuitePlatform` shows the condition `S3EndpointsOpen` while a `Suite` uses an external S3 service and no list is set.
- A bucket that is not there counts as a failed check of the `Suite`: create the three buckets of this package before the `Suite` that uses them (`upgrading.md` line 311).
- What this lab's `SuitePlatform` does about the list is not read here: check it before the move to `v0.11` (see the draft checklist in [WP-0010](../../../docs/wp/WP-0010-release-roadmap.md#before-moving-the-sno-to-v011-draft)).

## What the apps need (read from the code of our forks, 2026-12-08)

| App | Flow | Consequence for its bucket |
|---|---|---|
| Docs | the browser posts attachments **to the backend**, which writes to S3; downloads go through the media auth proxy ([ADR-0013](../../../docs/adr/ADR-0013-media-auth-proxy.md)), which signs requests to S3 from the cluster | no browser-to-S3 call, **no CORS for the Docs bucket**; the cluster needs egress to `s3.eu-north-1.amazonaws.com:443` |
| Drive | the browser uploads **straight to S3** with a presigned `PUT` (`core/api/utils.py`, `generate_upload_policy`, signed `Content-Length`); downloads and previews go through the media proxy | **CORS with `PUT`** from the Drive origin; the presigned request carries `x-amz-acl` (see below) |
| Messages | imports: the browser uploads **straight to S3** with presigned `put_object` and multipart `upload_part`; exports are presigned `get_object` links | **CORS with `PUT`**, and `ExposeHeaders: ETag` (the browser must read each part's ETag to finish a multipart upload); multipart permissions in the IAM policy |

Consequences:

- **Block Public Access stays ON** and nothing is public. Presigned URLs are authenticated requests and work with Block Public Access.
  Downloads go through the apps (media proxy) or through presigned links.
- **CORS: `PUT` only**, on the Drive and Messages buckets. `GET` is not listed: Messages export links are opened by navigation, which
  needs no CORS. If a frontend turns out to read them with `fetch`, add `GET` and test. `POST`, `DELETE` and `HEAD` are not needed by any
  flow we read. The origin is `https://*.apps.lsnsno.startx.fr` (S3 accepts one wildcard per origin); tighten it to the exact app hosts
  once they are fixed.
- **Upload ACL: the Drive default `private` works, `default` is not needed.** Drive defaults to `AWS_S3_UPLOAD_ACL=private`, which adds an `x-amz-acl: private` header to the
  presigned `PUT`. The buckets have ACLs disabled (`BucketOwnerEnforced`, the AWS default, set explicitly below). The expectation written here first was that AWS would reject the header (it
  rejects most canned ACLs there) and that `s3:PutObjectAcl`, which the IAM policy does not grant, would be needed: **the first Drive test on the real bucket (2026-12-09,
  [WP-0005](../../../docs/wp/WP-0005-drive-chart-openshift.md#s3-on-the-real-aws-bucket-2026-12-09)) shows the PUT with `private` returning 200**, as does the PUT without ACL. So nothing
  to set: keep the Drive default, `default` stays a valid value for storages that reject the header. The setting belongs to the Drive app values, not to the S3 component.
- **No bucket or CORS creation by the apps.** The IAM user has no `CreateBucket` nor `PutBucketCORS`: do not run Drive's
  `bucket_cors --set` command, and disable the Messages bootstrap jobs that create the bucket and the CORS (its analysis, M8).
- **Multipart:** `AbortMultipartUpload`, `ListMultipartUploadParts` and `ListBucketMultipartUploads` are in the policy for Messages
  and for boto3's multipart transfers; the lifecycle rule cleans up what is abandoned.

## Commands (for the person with AWS access)

Placeholders: `PREFIX` (makes the bucket names globally unique, for example `lsnsno-<something>`; the buckets are `PREFIX-docs`,
`PREFIX-drive`, `PREFIX-messages`), `PROFILE` (an AWS CLI profile with the rights to create buckets and IAM users), `IAMUSER` (for example
`<lab-app-iam-user>`). Run from `environments/openshift/s3/`.

```bash
export AWS_PROFILE=PROFILE AWS_REGION=eu-north-1
PREFIX=...; IAMUSER=<lab-app-iam-user>
aws iam create-user --user-name "$IAMUSER"

for APP in docs drive messages; do
  BUCKET="$PREFIX-$APP"
  J() { sed "s/__BUCKET__/$BUCKET/g" "$1"; }          # fill the bucket name in a JSON file

  # 1. bucket, private, ACLs disabled
  aws s3api create-bucket --bucket "$BUCKET" --region eu-north-1 --create-bucket-configuration LocationConstraint=eu-north-1
  aws s3api put-public-access-block --bucket "$BUCKET" \
    --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
  aws s3api put-bucket-ownership-controls --bucket "$BUCKET" --ownership-controls 'Rules=[{ObjectOwnership=BucketOwnerEnforced}]'

  # 2. policy, encryption, lifecycle (versioning stays off for a lab: nothing to run)
  aws s3api put-bucket-policy     --bucket "$BUCKET" --policy "$(J bucket-policy.json)"
  aws s3api put-bucket-encryption --bucket "$BUCKET" --server-side-encryption-configuration file://encryption.json
  aws s3api put-bucket-lifecycle-configuration --bucket "$BUCKET" --lifecycle-configuration file://lifecycle.json

  # 3. CORS: only the buckets that browsers write to (not docs)
  if [ "$APP" != docs ]; then aws s3api put-bucket-cors --bucket "$BUCKET" --cors-configuration file://cors.json; fi

  # 4. the IAM user may use this bucket only
  aws iam put-user-policy --user-name "$IAMUSER" --policy-name "$BUCKET-access" --policy-document "$(J iam-policy.json)"
done

# 5. the access key: copy the two values straight into a local secret file (mode 600, outside any repository).
#    Never redirect them to a file in a repository, never paste them in a chat or to an assistant.
aws iam create-access-key --user-name "$IAMUSER" --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text
```

### Check it (still by the person, with a profile that holds the app key)

`aws configure --profile <lab-aws-profile>` **writes the app key to `~/.aws/credentials`** (and the region to `~/.aws/config`), in clear text on this
workstation. Use it only for these checks and **remove the profile afterwards** (last step below): the key must live in the local secret file only.

```bash
B="$PREFIX-drive"      # then repeat for docs and messages (no CORS on docs)
aws s3api get-public-access-block --bucket "$B"                       # all four true
aws s3api get-bucket-encryption   --bucket "$B"                       # AES256
aws s3api get-bucket-cors         --bucket "$B"                       # one rule, PUT (drive, messages)
echo test > /tmp/lsn-s3-test && aws s3 cp /tmp/lsn-s3-test "s3://$B/lsn-s3-test" --profile <lab-aws-profile>
aws s3 cp "s3://$B/lsn-s3-test" - --profile <lab-aws-profile>                 # prints "test"
aws s3 rm "s3://$B/lsn-s3-test" --profile <lab-aws-profile>
aws s3 ls "s3://$B" --profile <lab-aws-profile>                              # works (ListBucket)
aws s3 ls "s3://$PREFIX-docs" --profile <lab-aws-profile>                    # works too: the user has the three buckets
aws s3api list-buckets --profile <lab-aws-profile>                           # must be denied: the user sees only its buckets
curl -s -o /dev/null -w '%{http_code}\n' "https://$B.s3.eu-north-1.amazonaws.com/lsn-s3-test"   # 403: nothing is public
# CORS preflight as the browser sends it (any host under the apps domain)
curl -si -X OPTIONS "https://$B.s3.eu-north-1.amazonaws.com/x" \
  -H "Origin: https://drive.apps.lsnsno.startx.fr" -H "Access-Control-Request-Method: PUT" | grep -i '^access-control'
# a presigned PUT like Drive's (signed Content-Length), then an upload with curl
python3 - <<PY
import boto3
s3 = boto3.Session(profile_name="<lab-aws-profile>").client("s3", region_name="eu-north-1")
print(s3.generate_presigned_url("put_object", Params={"Bucket": "$B", "Key": "lsn-presign-test", "ContentLength": 5}, ExpiresIn=60))
PY
# then: curl -X PUT --data 'hello' '<the URL>'   (expect 200), and aws s3 rm the object afterwards
```

Finally remove the app key from the workstation: delete the `[<lab-aws-profile>]` section from `~/.aws/credentials` and the `[profile <lab-aws-profile>]`
section from `~/.aws/config` by hand (the AWS CLI has no command for it), then check with `aws configure list-profiles`. The key is
used from that local secret file, by whoever creates the Secret.

## From the credentials to the apps (contract validated with lsn-operator, 2026-12-08)

The shape is decided by lsn-operator (ADR-0005, `ExternalComponent`) and the key layout was validated by the user on 2026-12-08
(recorded in operator WP-0003, implementation target v0.4):

- The platform declares `components: [{kind: objectStorage, managed: false, external: {endpoint, settings, credentialsSecretRef}}]`.
  Non-secret values go in `settings`, **never in the Secret**; the Secret holds credentials only.
  - `endpoint`: `https://s3.eu-north-1.amazonaws.com`
  - `settings`: `region: eu-north-1`, `bucket.docs`, `bucket.drive`, `bucket.messages` (the three buckets) and optional `signatureVersion` (`s3v4`, the default).
    **No `addressingStyle`**: none of the apps has such a setting. With an explicit regional endpoint, Docs and Drive sign **path-style**
    (`https://s3.eu-north-1.amazonaws.com/<bucket>/<key>`, checked with Drive on the real bucket on 2026-12-09, see
    [WP-0005](../../../docs/wp/WP-0005-drive-chart-openshift.md#s3-on-the-real-aws-bucket-2026-12-09)), which AWS serves; the media proxy of the charts is path-style only, and `virtual` must not be implied.
- **The Secret** (name free, suggested `lasuite-s3`; in the platform namespace (`lasuite-dev` on the SNO) for a SuitePlatform default, or in the Suite namespace for a Suite override (the dev Suites use the latter: `lasuite-dev-docs`, `-drive`, `-messages`)): keys `AWS_ACCESS_KEY_ID` and
  `AWS_SECRET_ACCESS_KEY`, the same as an `ObjectBucketClaim` Secret, so managed (ODF) and external S3 converge on one layout.
- lsn-operator reads it and writes **its own per-app Secrets** with the app setting names (`AWS_S3_ENDPOINT_URL`, `AWS_S3_REGION_NAME`,
  `AWS_STORAGE_BUCKET_NAME`, ...) for the charts. So the app variable names are **not** the contract and nobody creates app Secrets by hand.
- The upload ACL (`AWS_S3_UPLOAD_ACL`) is an app setting. **The Drive default `private` works on these buckets** (ACLs disabled): the presigned PUT with `X-amz-acl: private` returns 200 (2026-12-09), so `default` is not needed.

Creating the Secret is a later step, once the buckets exist and the operator version that reads it (v0.4) is there; the existing bucket, if any, can be one of the three. A way that keeps the key out of shell history and
out of the process list (the key is read from the local secret file into the two variables, here shown with prompts):

```bash
read -rsp 'AWS_ACCESS_KEY_ID: ' AK; echo; read -rsp 'AWS_SECRET_ACCESS_KEY: ' SK; echo
oc create secret generic lasuite-s3 -n lasuite-dev-<app> --from-env-file=<(printf 'AWS_ACCESS_KEY_ID=%s\nAWS_SECRET_ACCESS_KEY=%s\n' "$AK" "$SK")
unset AK SK
```

Do not create the Secret from a file in this repository.

Limit to know: IAM inline user policies share a 2048-character aggregate limit. Three inline policies fit; a fourth app would not. If more
buckets come, switch to one customer-managed policy listing all the buckets. Optional, later: a gateway VPC endpoint for S3 keeps the traffic off the NAT gateway
(cost only; no change for the apps).

## The dev platform reuses these buckets (2026-12-09)

The "v0.4 gate buckets" proposal (three more buckets, a second IAM user, an exact-origin CORS) is **abandoned**: the Suites of the platform `dev` (namespaces `lasuite-dev-docs`, `lasuite-dev-drive`,
`lasuite-dev-messages`, hosts `docs-dev`, `drive-dev` and `messages-dev` under `apps.lsnsno.startx.fr`) use the three buckets above and the IAM user `<lab-app-iam-user>`. The CORS of the Drive and Messages buckets
(`https://*.apps.lsnsno.startx.fr`, `PUT`, `ExposeHeaders: ETag`) already covers the new hosts. The Secret `lasuite-s3` was copied by the user from `lasuite-prod` into the three namespaces. *(2026-12-10: the three per-app Suites and their namespaces were retired, only `lasuite-dev-allinone` remains, on the buckets of the set `aio`, [s3-sets.md](s3-sets.md); the three buckets above are not deleted.)*

**Check from the cluster** (a throwaway Job with the keys from the Secret, nothing printed, 2026-12-09): the three buckets exist (`HeadBucket` ok) and `ListBucket` is allowed on each, but **`s3:GetBucketCORS` is denied on all three**,
because the inline policies of `<lab-app-iam-user>` were written before that action was added to `iam-policy.json` (lsn-operator reads the CORS of the Drive and Messages buckets to check them).

**Morning step for the person with AWS access**: apply the policy of this folder again, once per bucket (it replaces the inline policy of the same name):

```bash
export AWS_PROFILE=PROFILE AWS_REGION=eu-north-1       # the profile that created the buckets
cd environments/openshift/s3
for APP in docs drive messages; do
  B="$DEV_PREFIX-$APP"   # DEV_PREFIX: the common prefix of the lab dev buckets, from the local file of the user
  aws iam put-user-policy --user-name <lab-app-iam-user> --policy-name "$B-access" --policy-document "$(sed "s/__BUCKET__/$B/g" iam-policy.json)"
done
aws iam list-user-policies --user-name <lab-app-iam-user>     # three policies, one per bucket
```

Then the check passes: from a pod, `aws s3api get-bucket-cors --bucket <lab-dev-drive-bucket>` answers the rule instead of `AccessDenied`.
