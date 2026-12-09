# External S3 for the SNO (WP-0003)

AWS S3 buckets in the same account and region as the SNO (`eu-north-1`), created by a **person** with their own AWS access.
This is the "external S3" of [ADR-0010](../../../docs/adr/ADR-0010-infrastructure-providers.md): ODF is not available on SNO, and
MinIO community is archived. **Nothing here is executed by Claude, and Claude never handles AWS keys.** The access key goes to the
user's local secret files outside any repository (mode 600, in a directory such as `~/.config/lsn/secrets/` with mode 700; no shared vault yet, to decide when more people join), never to a file in a repository, never to a chat.

Files (drafts, for review by lsn-main before they go to the user):

| File | What it is |
|---|---|
| `iam-policy.json` | identity policy of the one IAM user, for one bucket (one inline policy per bucket). `s3:GetBucketCORS` is in the bucket-level statement: it is read-only, and lsn-operator reads the CORS of the Drive and Messages buckets to check them (HeadBucket is covered by `s3:ListBucket`) |
| `bucket-policy.json` | denies plain HTTP and TLS older than 1.2 |
| `cors.json` | CORS for browser uploads from the SNO apps domain (Drive and Messages buckets only) |
| `encryption.json` | default encryption SSE-S3 (AES256) |
| `lifecycle.json` | aborts abandoned multipart uploads after 1 day, expires noncurrent versions after 7 days |
| `cors-gate.json` | CORS for the v0.4 gate buckets: one exact origin (`__ORIGIN__`), see [v0.4 gate buckets](#v04-gate-buckets) |

`__BUCKET__` is replaced by the bucket name at run time. The apps domain in `cors.json` (`apps.lsnsno.startx.fr`) is the one of this lab.

## One bucket per app, one IAM user

lsn-operator ([its ADR-0005](https://github.com/startxfr/lsn-operator), `ExternalComponent`) wants **one bucket per app**, or credentials able to
create them: Docs and Drive both write at the bucket root, and a shared bucket also shares lifecycle and CORS. So the SNO has **three
buckets, `docs`, `drive` and `messages`, and one IAM user** whose policy is attached once per bucket. (An earlier draft of this package
used a single bucket; lsn-main to confirm with the user, the files do not change, only the loop below.)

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
`lsnsno-s3`). Run from `environments/openshift/s3/`.

```bash
export AWS_PROFILE=PROFILE AWS_REGION=eu-north-1
PREFIX=...; IAMUSER=lsnsno-s3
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

`aws configure --profile lsnsno-app` **writes the app key to `~/.aws/credentials`** (and the region to `~/.aws/config`), in clear text on this
workstation. Use it only for these checks and **remove the profile afterwards** (last step below): the key must live in the local secret file only.

```bash
B="$PREFIX-drive"      # then repeat for docs and messages (no CORS on docs)
aws s3api get-public-access-block --bucket "$B"                       # all four true
aws s3api get-bucket-encryption   --bucket "$B"                       # AES256
aws s3api get-bucket-cors         --bucket "$B"                       # one rule, PUT (drive, messages)
echo test > /tmp/lsn-s3-test && aws s3 cp /tmp/lsn-s3-test "s3://$B/lsn-s3-test" --profile lsnsno-app
aws s3 cp "s3://$B/lsn-s3-test" - --profile lsnsno-app                 # prints "test"
aws s3 rm "s3://$B/lsn-s3-test" --profile lsnsno-app
aws s3 ls "s3://$B" --profile lsnsno-app                              # works (ListBucket)
aws s3 ls "s3://$PREFIX-docs" --profile lsnsno-app                    # works too: the user has the three buckets
aws s3api list-buckets --profile lsnsno-app                           # must be denied: the user sees only its buckets
curl -s -o /dev/null -w '%{http_code}\n' "https://$B.s3.eu-north-1.amazonaws.com/lsn-s3-test"   # 403: nothing is public
# CORS preflight as the browser sends it (any host under the apps domain)
curl -si -X OPTIONS "https://$B.s3.eu-north-1.amazonaws.com/x" \
  -H "Origin: https://drive.apps.lsnsno.startx.fr" -H "Access-Control-Request-Method: PUT" | grep -i '^access-control'
# a presigned PUT like Drive's (signed Content-Length), then an upload with curl
python3 - <<PY
import boto3
s3 = boto3.Session(profile_name="lsnsno-app").client("s3", region_name="eu-north-1")
print(s3.generate_presigned_url("put_object", Params={"Bucket": "$B", "Key": "lsn-presign-test", "ContentLength": 5}, ExpiresIn=60))
PY
# then: curl -X PUT --data 'hello' '<the URL>'   (expect 200), and aws s3 rm the object afterwards
```

Finally remove the app key from the workstation: delete the `[lsnsno-app]` section from `~/.aws/credentials` and the `[profile lsnsno-app]`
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
- **The Secret** (name free, suggested `lasuite-s3`; in the platform namespace, `lasuite-prod` on the SNO, for a SuitePlatform default, or in the Suite namespace for a Suite override): keys `AWS_ACCESS_KEY_ID` and
  `AWS_SECRET_ACCESS_KEY`, the same as an `ObjectBucketClaim` Secret, so managed (ODF) and external S3 converge on one layout.
- lsn-operator reads it and writes **its own per-app Secrets** with the app setting names (`AWS_S3_ENDPOINT_URL`, `AWS_S3_REGION_NAME`,
  `AWS_STORAGE_BUCKET_NAME`, ...) for the charts. So the app variable names are **not** the contract and nobody creates app Secrets by hand.
- The upload ACL (`AWS_S3_UPLOAD_ACL`) is an app setting. **The Drive default `private` works on these buckets** (ACLs disabled): the presigned PUT with `X-amz-acl: private` returns 200 (2026-12-09), so `default` is not needed.

Creating the Secret is a later step, once the buckets exist and the operator version that reads it (v0.4) is there; the existing bucket, if any, can be one of the three. A way that keeps the key out of shell history and
out of the process list (the key is read from the local secret file into the two variables, here shown with prompts):

```bash
read -rsp 'AWS_ACCESS_KEY_ID: ' AK; echo; read -rsp 'AWS_SECRET_ACCESS_KEY: ' SK; echo
oc create secret generic lasuite-s3 -n lasuite-prod --from-env-file=<(printf 'AWS_ACCESS_KEY_ID=%s\nAWS_SECRET_ACCESS_KEY=%s\n' "$AK" "$SK")
unset AK SK
```

Do not create the Secret from a file in this repository.

Limit to know: IAM inline user policies share a 2048-character aggregate limit. Three inline policies fit; a fourth app would not. If more
buckets come, switch to one customer-managed policy listing all the buckets. Optional, later: a gateway VPC endpoint for S3 keeps the traffic off the NAT gateway
(cost only; no change for the apps).

## v0.4 gate buckets

For the SNO gate of `lsn-operator` `v0.4` (2026-12-30): the operator is tested from the STARTX catalog against **its own test namespace** under the
`SuitePlatform` `prod`, with **dedicated buckets and a dedicated IAM user**, separate from the lab buckets above (which stay for the test beds of Docs, Drive and Messages).
The customer side (the person with AWS access) creates the buckets, the user, the policy and the CORS; lsn-operator only checks that they are there. lsn-operator and lsn-assist
never see the access key. Same rules as above: nothing here is executed by Claude, nothing goes to a repository or a chat.

**Names, to agree with lsn-operator before the commands run** (proposals; each is one variable in the commands below, so changing one changes nothing else):

| What | Proposal |
|---|---|
| Region | `eu-north-1` |
| Buckets | `startx-lsnsno-gate-docs`, `startx-lsnsno-gate-drive`, `startx-lsnsno-gate-messages` |
| IAM user | `lsnsno-gate-s3` (a user of its own: the gate key is never the lab key) |
| Test namespace | `lasuite-gate` (a `Suite` namespace of the `SuitePlatform` `prod`, so the Secret is a Suite override, see the contract above) |
| Hostnames | `drive-gate.apps.lsnsno.startx.fr`, `messages-gate.apps.lsnsno.startx.fr` (Docs has no browser call to S3, so no origin for it) |
| Secret | `lasuite-s3` in the test namespace, keys `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY` |

What changes compared with the lab package: the IAM policy is the same file (`iam-policy.json`, one inline policy per bucket, the three buckets only, so nothing of the lab buckets
is reachable with the gate key), and the CORS gives **the exact app origin** of each bucket (`cors-gate.json`) instead of the wildcard of the apps domain. If the hostnames
differ, only `DRIVE_HOST` and `MESSAGES_HOST` change.

### Commands (for the person with AWS access), from `environments/openshift/s3/`

```bash
export AWS_PROFILE=PROFILE AWS_REGION=eu-north-1       # PROFILE: a profile allowed to create buckets and IAM users
GATE=startx-lsnsno-gate; IAMUSER=lsnsno-gate-s3
DRIVE_HOST=drive-gate.apps.lsnsno.startx.fr; MESSAGES_HOST=messages-gate.apps.lsnsno.startx.fr
aws iam create-user --user-name "$IAMUSER"

for APP in docs drive messages; do
  BUCKET="$GATE-$APP"
  J() { sed "s/__BUCKET__/$BUCKET/g" "$1"; }

  # 1. bucket, private, ACLs disabled
  aws s3api create-bucket --bucket "$BUCKET" --region eu-north-1 --create-bucket-configuration LocationConstraint=eu-north-1
  aws s3api put-public-access-block --bucket "$BUCKET" \
    --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
  aws s3api put-bucket-ownership-controls --bucket "$BUCKET" --ownership-controls 'Rules=[{ObjectOwnership=BucketOwnerEnforced}]'

  # 2. policy, encryption, lifecycle
  aws s3api put-bucket-policy     --bucket "$BUCKET" --policy "$(J bucket-policy.json)"
  aws s3api put-bucket-encryption --bucket "$BUCKET" --server-side-encryption-configuration file://encryption.json
  aws s3api put-bucket-lifecycle-configuration --bucket "$BUCKET" --lifecycle-configuration file://lifecycle.json

  # 3. CORS on the buckets the browser writes to, with the exact origin of the app (none on docs)
  case "$APP" in
    drive)    ORIGIN="https://$DRIVE_HOST" ;;
    messages) ORIGIN="https://$MESSAGES_HOST" ;;
    *)        ORIGIN="" ;;
  esac
  if [ -n "$ORIGIN" ]; then
    aws s3api put-bucket-cors --bucket "$BUCKET" --cors-configuration "$(sed "s#__ORIGIN__#$ORIGIN#" cors-gate.json)"
  fi

  # 4. the gate user may use this bucket only
  aws iam put-user-policy --user-name "$IAMUSER" --policy-name "$BUCKET-access" --policy-document "$(J iam-policy.json)"
done

# 5. the access key: copy the two values straight into a local secret file (mode 600, outside any repository).
#    Never redirect them to a file in a repository, never paste them in a chat or to an assistant.
aws iam create-access-key --user-name "$IAMUSER" --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text
```

Check what was created, without the key (the profile with the rights to create is enough):

```bash
for APP in docs drive messages; do
  B="$GATE-$APP"; echo "== $B"
  aws s3api get-public-access-block --bucket "$B" --query PublicAccessBlockConfiguration     # all four true
  aws s3api get-bucket-encryption   --bucket "$B" --query 'ServerSideEncryptionConfiguration.Rules[0].ApplyServerSideEncryptionByDefault.SSEAlgorithm'   # AES256
  aws s3api get-bucket-cors         --bucket "$B" --query 'CORSRules[].[AllowedOrigins,AllowedMethods]' 2>&1 | tail -3   # drive, messages: one origin, PUT; docs: NoSuchCORSConfiguration
done
aws iam list-user-policies --user-name "$IAMUSER"                                             # three policies, one per bucket
# a preflight as the browser sends it: the right origin is allowed, another is refused
curl -si -X OPTIONS "https://$GATE-drive.s3.eu-north-1.amazonaws.com/x" -H "Origin: https://$DRIVE_HOST" -H "Access-Control-Request-Method: PUT" | grep -i '^access-control\|^HTTP'
curl -si -X OPTIONS "https://$GATE-drive.s3.eu-north-1.amazonaws.com/x" -H "Origin: https://other.example.com" -H "Access-Control-Request-Method: PUT" | grep -i '^HTTP'   # 403
```

The checks with the key itself (upload, download, `list-buckets` denied, presigned PUT) are the ones of the lab package above, with the `$GATE-<app>` buckets and a temporary profile that is
removed afterwards.

### The credentials Secret, in the test namespace

Once the namespace exists (created with the `SuitePlatform` `prod`, not by hand) and the key is in the person's local secret file, with the same prompt method as above (the key never goes to the shell
history, the process list or a file of a repository):

```bash
read -rsp 'AWS_ACCESS_KEY_ID: ' AK; echo; read -rsp 'AWS_SECRET_ACCESS_KEY: ' SK; echo
oc create secret generic lasuite-s3 -n lasuite-gate --from-env-file=<(printf 'AWS_ACCESS_KEY_ID=%s\nAWS_SECRET_ACCESS_KEY=%s\n' "$AK" "$SK")
unset AK SK
```

What lsn-operator receives, and nothing else: the region (`eu-north-1`), the endpoint (`https://s3.eu-north-1.amazonaws.com`), the three bucket names, the Secret name and namespace
(`lasuite-s3`, `lasuite-gate`), and the app hostnames. The gate then checks that the operator reads the Secret and writes its per-app Secrets from these `settings`, as in the contract above.
