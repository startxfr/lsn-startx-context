# External S3 for the SNO (WP-0003)

An AWS S3 bucket in the same account and region as the SNO (`eu-north-1`), created by a **person** with their own AWS access.
This is the "external S3" of [ADR-0010](../../../docs/adr/ADR-0010-infrastructure-providers.md): ODF is not available on SNO, and
MinIO community is archived. **Nothing here is executed by Claude, and Claude never handles AWS keys.** The access key goes to the
team vault, never to a file in a repository, never to a chat.

Files (drafts, for review by lsn-main before they go to the user):

| File | What it is |
|---|---|
| `iam-policy.json` | identity policy of the one IAM user, limited to the bucket |
| `bucket-policy.json` | denies plain HTTP and TLS older than 1.2 |
| `cors.json` | CORS for browser uploads from the SNO apps domain |
| `encryption.json` | default encryption SSE-S3 (AES256) |
| `lifecycle.json` | aborts abandoned multipart uploads after 1 day, expires noncurrent versions after 7 days |

`__BUCKET__` is replaced by the bucket name at run time. The apps domain in `cors.json` (`apps.lsnsno.startx.fr`) is the one of this lab.

## What the apps need (read from the code of our forks, 2026-12-08)

| App | Flow | Consequence for the bucket |
|---|---|---|
| Docs | the browser posts attachments **to the backend**, which writes to S3; downloads go through the media auth proxy ([ADR-0013](../../../docs/adr/ADR-0013-media-auth-proxy.md)), which signs requests to S3 from the cluster | no browser-to-S3 call, **no CORS needed for Docs**; the cluster needs egress to `s3.eu-north-1.amazonaws.com:443` |
| Drive | the browser uploads **straight to S3** with a presigned `PUT` (`core/api/utils.py`, `generate_upload_policy`, signed `Content-Length`); downloads and previews go through the media proxy | **CORS with `PUT`** from the Drive origin; the presigned request carries `x-amz-acl` (see below) |
| Messages | imports: the browser uploads **straight to S3** with presigned `put_object` and multipart `upload_part`; exports are presigned `get_object` links | **CORS with `PUT`**, and `ExposeHeaders: ETag` (the browser must read each part's ETag to finish a multipart upload); multipart permissions in the IAM policy |

Consequences:

- **Block Public Access stays ON** and nothing is public. Presigned URLs are authenticated requests and work with Block Public Access.
  Downloads go through the apps (media proxy) or through presigned links.
- **CORS: `PUT` only.** `GET` is not listed: Messages export links are opened by navigation, which needs no CORS. If a frontend turns
  out to read them with `fetch`, add `GET` and test. `POST`, `DELETE` and `HEAD` are not needed by any flow we read. The origin is
  `https://*.apps.lsnsno.startx.fr` (S3 accepts one wildcard per origin); tighten it to the exact app hosts once they are fixed.
- **Upload ACL: set `AWS_S3_UPLOAD_ACL: default` on Drive.** Drive defaults to `private`, which adds an `x-amz-acl` header to the
  presigned `PUT`. The bucket has ACLs disabled (`BucketOwnerEnforced`, the AWS default, set explicitly below): AWS rejects most
  canned ACLs there but accepts `bucket-owner-full-control`, and setting `x-amz-acl` also needs `s3:PutObjectAcl`, which the IAM policy
  does not grant. `default` skips the header (the code comment of that setting says so) and is the recommendation. Any other value needs
  both a canned ACL that `BucketOwnerEnforced` accepts and `s3:PutObjectAcl` in the policy. Both points stay unverified until the first
  Drive upload test (WP-0005).
- **No bucket or CORS creation by the apps.** The IAM user has no `CreateBucket` nor `PutBucketCORS`: do not run Drive's
  `bucket_cors --set` command, and disable the Messages bootstrap jobs that create the bucket and the CORS (its analysis, M8).
- **Multipart:** `AbortMultipartUpload`, `ListMultipartUploadParts` and `ListBucketMultipartUploads` are in the policy for Messages
  and for boto3's multipart transfers; the lifecycle rule cleans up what is abandoned.
- **One bucket, one IAM user** for the three apps, as decided. The apps then share a key namespace and one credential. If isolation
  matters later, repeat the commands below once per app (the files only depend on `__BUCKET__`).

## Commands (for the person with AWS access)

Placeholders: `BUCKET` (globally unique, for example `lsnsno-<something>-media`), `PROFILE` (an AWS CLI profile with the rights to create
buckets and IAM users), `IAMUSER` (for example `lsnsno-s3`). Run from `environments/openshift/s3/`.

```bash
export AWS_PROFILE=PROFILE AWS_REGION=eu-north-1
BUCKET=...; IAMUSER=lsnsno-s3
J() { sed "s/__BUCKET__/$BUCKET/g" "$1"; }          # fill the bucket name in a JSON file

# 1. bucket, private, ACLs disabled
aws s3api create-bucket --bucket "$BUCKET" --region eu-north-1 --create-bucket-configuration LocationConstraint=eu-north-1
aws s3api put-public-access-block --bucket "$BUCKET" \
  --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
aws s3api put-bucket-ownership-controls --bucket "$BUCKET" --ownership-controls 'Rules=[{ObjectOwnership=BucketOwnerEnforced}]'

# 2. policy, encryption, CORS, lifecycle (versioning stays off for a lab: nothing to run)
aws s3api put-bucket-policy     --bucket "$BUCKET" --policy "$(J bucket-policy.json)"
aws s3api put-bucket-encryption --bucket "$BUCKET" --server-side-encryption-configuration file://encryption.json
aws s3api put-bucket-cors       --bucket "$BUCKET" --cors-configuration file://cors.json
aws s3api put-bucket-lifecycle-configuration --bucket "$BUCKET" --lifecycle-configuration file://lifecycle.json

# 3. the IAM user, limited to the bucket
aws iam create-user --user-name "$IAMUSER"
aws iam put-user-policy --user-name "$IAMUSER" --policy-name "$BUCKET-access" --policy-document "$(J iam-policy.json)"

# 4. the access key: copy the two values straight into the team vault.
#    Never redirect them to a file in a repository, never paste them in a chat or to an assistant.
aws iam create-access-key --user-name "$IAMUSER" --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text
```

### Check it (still by the person, with a profile that holds the app key)

`aws configure --profile lsnsno-app` **writes the app key to `~/.aws/credentials`** (and the region to `~/.aws/config`), in clear text on this
workstation. Use it only for these checks and **remove the profile afterwards** (last step below): the key must live in the team vault only.

```bash
aws s3api get-public-access-block --bucket "$BUCKET"                 # all four true
aws s3api get-bucket-encryption   --bucket "$BUCKET"                 # AES256
aws s3api get-bucket-cors         --bucket "$BUCKET"                 # one rule, PUT
echo test > /tmp/lsn-s3-test && aws s3 cp /tmp/lsn-s3-test "s3://$BUCKET/lsn-s3-test" --profile lsnsno-app
aws s3 cp "s3://$BUCKET/lsn-s3-test" - --profile lsnsno-app           # prints "test"
aws s3 rm "s3://$BUCKET/lsn-s3-test" --profile lsnsno-app
aws s3 ls "s3://$BUCKET" --profile lsnsno-app                         # works (ListBucket)
aws s3api list-buckets --profile lsnsno-app                           # must be denied: the user sees only this bucket
curl -s -o /dev/null -w '%{http_code}\n' "https://$BUCKET.s3.eu-north-1.amazonaws.com/lsn-s3-test"   # 403: nothing is public
# CORS preflight as the browser sends it (any host under the apps domain)
curl -si -X OPTIONS "https://$BUCKET.s3.eu-north-1.amazonaws.com/x" \
  -H "Origin: https://drive.apps.lsnsno.startx.fr" -H "Access-Control-Request-Method: PUT" | grep -i '^access-control'
# a presigned PUT like Drive's (signed Content-Length), then an upload with curl
python3 - <<PY
import boto3
s3 = boto3.Session(profile_name="lsnsno-app").client("s3", region_name="eu-north-1")
print(s3.generate_presigned_url("put_object", Params={"Bucket": "$BUCKET", "Key": "lsn-presign-test", "ContentLength": 5}, ExpiresIn=60))
PY
# then: curl -X PUT --data 'hello' '<the URL>'   (expect 200), and aws s3 rm the object afterwards
```

Finally remove the app key from the workstation: delete the `[lsnsno-app]` section from `~/.aws/credentials` and the `[profile lsnsno-app]`
section from `~/.aws/config` by hand (the AWS CLI has no command for it), then check with `aws configure list-profiles`. The key is
used from the vault, by whoever creates the Secret.

## From the credentials to the apps

The apps read these settings (names from our forks):

| Setting | Value |
|---|---|
| `AWS_S3_ENDPOINT_URL` | `https://s3.eu-north-1.amazonaws.com` |
| `AWS_S3_REGION_NAME` | `eu-north-1` |
| `AWS_S3_SIGNATURE_VERSION` | `s3v4` |
| `AWS_STORAGE_BUCKET_NAME` | the bucket |
| `AWS_S3_ACCESS_KEY_ID`, `AWS_S3_SECRET_ACCESS_KEY` | the access key, from a Secret |
| `AWS_S3_UPLOAD_ACL` (Drive) | `default` |
| `AWS_S3_DOMAIN_REPLACE` | unset: the backend and the browser reach S3 through the same domain |

The credentials become a Kubernetes Secret in the namespace of the platform. **Its name, namespace and keys are TBD**: they depend on
lsn-operator's connection-Secret contract ([ADR-0012](../../../docs/adr/ADR-0012-openshift-support-in-upstream-charts.md) and the
operator ADRs). To ask lsn-operator before anyone creates it. Do not create the Secret from a file in this repository.

Optional, later: a gateway VPC endpoint for S3 keeps this traffic off the NAT gateway (cost only; no change for the apps).
