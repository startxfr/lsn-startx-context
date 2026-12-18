#!/usr/bin/env bash
# Create the S3 bucket and the IAM user for the database backups of the dev platform (the Keycloak
# database first), and store the access key as the Secret `lasuite-backup-s3` in `lasuite-dev`.
#
# FOR THE PERSON WITH AWS ACCESS, run on your own workstation. Claude never runs it and never sees
# the key: the access key goes from `aws` straight into `oc` through a pipe. It is never printed,
# never written to a file, never in a process list. Console version of the same steps: backup-bucket.md.
#
# Usage:
#   AWS_PROFILE=<profile that may create buckets and IAM users> ./create-backup-bucket.sh [options]
#     --check     only read what exists (bucket settings, IAM user, policy, Secret) and report; changes nothing
#     --rotate    replace the access key of an existing user (the new key is stored in the Secret first,
#                 the old ones are deleted after); without it an existing Secret is left alone
#     --dry-run   print the commands that would run, run none
#     --no-secret create the bucket and the user, but do not create the Secret (use the console guide for it)
# Environment (defaults in brackets):
#   AWS_PROFILE   AWS CLI profile (the default profile)      NAMESPACE [lasuite-dev]      SECRET [lasuite-backup-s3]
#   BUCKET, IAMUSER, REGION: no default. Give them in the environment or in ~/.config/lsn/s3-lab.env (template: s3-lab.env.template, see lab-env.sh).
#   The names are never printed: the output shows <BUCKET> and <IAMUSER>.
#   KUBECONFIG    always ~/.kube/lsnsno.kubeconfig; an exported KUBECONFIG is ignored; never ~/.kube/config
set -euo pipefail

NAMESPACE=${NAMESPACE:-lasuite-dev}
SECRET=${SECRET:-lasuite-backup-s3}
export KUBECONFIG=$HOME/.kube/lsnsno.kubeconfig   # always the lab: an exported KUBECONFIG (another cluster in the same shell) is ignored
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

CHECK=0 ROTATE=0 DRY=0 NOSECRET=0
for a in "$@"; do
  case $a in
    --check) CHECK=1 ;; --rotate) ROTATE=1 ;; --dry-run) DRY=1 ;; --no-secret) NOSECRET=1 ;;
    -h|--help) sed -n '2,19p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option: $a (see --help)" >&2; exit 2 ;;
  esac
done

source "$HERE/lab-env.sh"
lsn_lab_want BUCKET; lsn_lab_want IAMUSER; lsn_lab_want REGION
export AWS_REGION=$REGION AWS_DEFAULT_REGION=$REGION
lsn_lab_identity
lsn_lab_mask_start BUCKET IAMUSER REGION ACCOUNT CALLER_ARN

say() { printf '\033[1m== %s\033[0m\n' "$*"; }
ok()  { printf '   ok: %s\n' "$*"; }
run() { if [ "$DRY" = 1 ]; then printf '   [dry-run] %s\n' "$*"; else "$@"; fi; }
fill() { sed "s/__BUCKET__/$BUCKET/g" "$HERE/$1" | tr -d '\n'; }
need() { command -v "$1" >/dev/null || { echo "missing command: $1" >&2; exit 1; }; }
need aws; [ "$NOSECRET" = 1 ] || [ "$CHECK" = 1 ] || need oc
for f in backup-iam-policy.json bucket-policy.json encryption.json lifecycle.json; do
  [ -f "$HERE/$f" ] || { echo "missing $HERE/$f: run the script from a checkout of lsn-startx-context" >&2; exit 1; }
done

say "AWS identity (the account that will own the bucket)"
ok "AWS credentials work (the account id and the ARN are not printed)"
echo "   bucket   : $BUCKET ($REGION)"
echo "   IAM user : $IAMUSER"
echo "   Secret   : $NAMESPACE/$SECRET (cluster: $KUBECONFIG)"

bucket_exists() { aws s3api head-bucket --bucket "$BUCKET" >/dev/null 2>&1; }
user_exists()   { aws iam get-user --user-name "$IAMUSER" >/dev/null 2>&1; }
secret_exists() { oc -n "$NAMESPACE" get secret "$SECRET" >/dev/null 2>&1; }

if [ "$CHECK" = 1 ]; then
  say "Check (read only)"
  if bucket_exists; then ok "bucket exists"; else echo "   MISSING: bucket"; fi
  aws s3api get-public-access-block --bucket "$BUCKET" --query 'PublicAccessBlockConfiguration' --output text 2>&1 | sed 's/^/   public access block: /' || true
  aws s3api get-bucket-encryption --bucket "$BUCKET" --query 'ServerSideEncryptionConfiguration.Rules[0].ApplyServerSideEncryptionByDefault.SSEAlgorithm' --output text 2>&1 | sed 's/^/   encryption: /' || true
  aws s3api get-bucket-ownership-controls --bucket "$BUCKET" --query 'OwnershipControls.Rules[0].ObjectOwnership' --output text 2>&1 | sed 's/^/   ownership: /' || true
  BAD=0
  v=$(aws s3api get-bucket-versioning --bucket "$BUCKET" --query Status --output text 2>&1 || true)
  if [ "$v" = Enabled ]; then ok "versioning: Enabled"
  else echo "   FAIL: versioning is '${v:-not set}', it must be Enabled (run this script, or: aws s3api put-bucket-versioning --bucket $BUCKET --versioning-configuration Status=Enabled)"; BAD=1; fi
  want=$(sed -n 's/.*"NoncurrentDays": *\([0-9]*\).*/\1/p' "$HERE/lifecycle.json")
  have=$(aws s3api get-bucket-lifecycle-configuration --bucket "$BUCKET" --query "Rules[?ID=='expire-noncurrent-versions'].NoncurrentVersionExpiration.NoncurrentDays | [0]" --output text 2>&1 || true)
  if [ "$have" = "$want" ]; then ok "lifecycle: noncurrent versions expire after $have days"
  else echo "   WARN: noncurrent versions expire after '$have' days on the bucket, lifecycle.json says $want: aws s3api put-bucket-lifecycle-configuration --bucket $BUCKET --lifecycle-configuration file://lifecycle.json (from environments/openshift/s3)"; fi
  if user_exists; then
    ok "IAM user exists"; aws iam list-user-policies --user-name "$IAMUSER" --output text | sed 's/^/   inline policies: /'
    aws iam list-access-keys --user-name "$IAMUSER" --query 'AccessKeyMetadata[].[AccessKeyId,Status,CreateDate]' --output text | sed 's/^/   access key (id, status, date): /'
  else echo "   MISSING: IAM user"; fi
  if command -v oc >/dev/null && secret_exists; then
    ok "Secret exists; its keys:"; oc -n "$NAMESPACE" get secret "$SECRET" -o go-template='{{range $k,$v := .data}}   - {{$k}}{{"\n"}}{{end}}'
  else echo "   Secret not found (or oc not available)"; fi
  exit "$BAD"
fi

say "1. Bucket: private, ACLs disabled, encrypted, TLS 1.2 only"
if bucket_exists; then ok "bucket $BUCKET already exists, settings are applied again"
else run aws s3api create-bucket --bucket "$BUCKET" --region "$REGION" --create-bucket-configuration "LocationConstraint=$REGION"; fi
run aws s3api put-public-access-block --bucket "$BUCKET" \
  --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
run aws s3api put-bucket-ownership-controls --bucket "$BUCKET" --ownership-controls 'Rules=[{ObjectOwnership=BucketOwnerEnforced}]'
run aws s3api put-bucket-policy --bucket "$BUCKET" --policy "$(fill bucket-policy.json)"
run aws s3api put-bucket-encryption --bucket "$BUCKET" --server-side-encryption-configuration "file://$HERE/encryption.json"
# Versioning is ON (user decision of 2026-12-12): the safety net against a deleted or overwritten backup. The backup IAM user has no s3:DeleteObjectVersion
# (backup-iam-policy.json), so a leaked key can only add delete markers; the lifecycle expires noncurrent versions after 30 days, as long as the retention of
# Barman (30d), which must outlast the time to notice a deletion. Object Lock (governance mode) is for production and is decided with the retention of the
# backups (it would block Barman's own deletes until the lock expires): not set on the lab bucket. Nothing is public.
run aws s3api put-bucket-versioning --bucket "$BUCKET" --versioning-configuration Status=Enabled
run aws s3api put-bucket-lifecycle-configuration --bucket "$BUCKET" --lifecycle-configuration "file://$HERE/lifecycle.json"

say "2. IAM user with one policy, for this bucket only"
if user_exists; then ok "user $IAMUSER already exists"; else run aws iam create-user --user-name "$IAMUSER"; fi
run aws iam put-user-policy --user-name "$IAMUSER" --policy-name "$BUCKET-access" --policy-document "$(fill backup-iam-policy.json)"

if [ "$NOSECRET" = 1 ]; then
  say "3. Secret skipped (--no-secret): create it with the console guide, backup-bucket.md, step 5"; exit 0
fi

say "3. Access key, straight into the Secret $NAMESPACE/$SECRET"
if [ "$DRY" = 1 ]; then
  echo "   [dry-run] aws iam create-access-key ... | oc create secret generic $SECRET -n $NAMESPACE --from-env-file=<(AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY)"
  exit 0
fi
if secret_exists && [ "$ROTATE" = 0 ]; then
  ok "Secret $SECRET already exists: left alone (use --rotate to replace the key)"; exit 0
fi
OLD_KEYS=$(aws iam list-access-keys --user-name "$IAMUSER" --query 'AccessKeyMetadata[].AccessKeyId' --output text)
if [ "$(wc -w <<<"$OLD_KEYS")" -ge 2 ] && [ "$ROTATE" = 0 ]; then
  echo "   $IAMUSER already has two access keys (the AWS limit) but no Secret: run again with --rotate" >&2; exit 1
fi
if [ "$(wc -w <<<"$OLD_KEYS")" -ge 2 ]; then
  # drop the oldest to make room; the Secret keeps working until it is replaced below
  OLDEST=$(aws iam list-access-keys --user-name "$IAMUSER" --query 'sort_by(AccessKeyMetadata,&CreateDate)[0].AccessKeyId' --output text)
  aws iam delete-access-key --user-name "$IAMUSER" --access-key-id "$OLDEST"
  OLD_KEYS=${OLD_KEYS//$OLDEST/}
fi
# the key travels through the pipe only: read into two variables, handed to oc by a process substitution
aws iam create-access-key --user-name "$IAMUSER" --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text \
  | { read -r AK SK
      if secret_exists; then oc -n "$NAMESPACE" delete secret "$SECRET" >/dev/null; fi
      oc -n "$NAMESPACE" create secret generic "$SECRET" \
        --from-env-file=<(printf 'AWS_ACCESS_KEY_ID=%s\nAWS_SECRET_ACCESS_KEY=%s\n' "$AK" "$SK")
      unset AK SK; }
oc -n "$NAMESPACE" label secret "$SECRET" lasuite.startx.fr/purpose=database-backup --overwrite >/dev/null
for k in $OLD_KEYS; do aws iam delete-access-key --user-name "$IAMUSER" --access-key-id "$k"; ok "old access key $k deleted"; done

say "Done"
echo "   Tell lsn-main (or lsn-assist) that $NAMESPACE/$SECRET exists. Next: ./create-backup-bucket.sh --check"
