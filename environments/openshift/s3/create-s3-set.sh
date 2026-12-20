#!/usr/bin/env bash
# Create a named SET of three S3 buckets (docs, drive, messages) with their IAM access and the Secret `lasuite-s3` of the namespace that uses them.
# Sets: `aio` (the all-in-one Suite of the dev platform), `demo` (the demo platform) and `gate` (the platform of the release gate on the lab SNO). Same bucket settings as the dev buckets of README.md.
#
# FOR THE PERSON WITH AWS ACCESS, run on your own workstation. Claude never runs it and never sees a key: an access key goes from `aws` into `oc`
# through a pipe (never printed, never written to a file, never in a process list). Console version: s3-sets.md.
#
# Usage:
#   AWS_PROFILE=<profile that may create buckets and IAM policies> ./create-s3-set.sh aio|demo|gate [options]
#     --check        read only: buckets, settings, policy, user, Secret; changes nothing
#     --dry-run      print the commands that would run, run none
#     --secret-only  do not touch AWS buckets or IAM: only (re)create the Secret in the namespace (use it once the namespace exists)
#     --no-secret    buckets and IAM only
#     --rotate       replace the access key of the user (new key stored first, old keys deleted after): for `demo` and `gate`, and for `aio` when the shared IAM user already has two keys (AWS allows two) -
#                    then the OLDEST key of that shared user is deleted, check first what still uses it
#     --new-key      aio only: create a new key even when COPY_FROM is set
# What each set is:
#   aio   buckets PREFIX-{docs,drive,messages}; the IAM user IAMUSER (the existing one of the dev buckets, it must exist) with ONE managed
#         policy POLICY (the three inline policies of the dev buckets leave no room for three more under the 2048-character limit);
#         CORS (PUT) for https://drive-aio.<DOMAIN> and https://messages-aio.<DOMAIN>; Secret `lasuite-s3` in `lasuite-dev-allinone`, with a NEW access key of
#         that user (the default since 2026-12-10, when the namespace that held the old Secret was retired: a user has two keys at most, see --rotate). With COPY_FROM=<namespace>
#         set, the Secret is COPIED from the one of that namespace instead (the same user, so the same key); --new-key forces a new key even then.
#   demo  buckets PREFIX-{docs,drive,messages}; its own IAM user IAMUSER (created) with the managed policy POLICY; CORS for https://drive-demo.<DOMAIN>
#         and https://messages-demo.<DOMAIN>; Secret `lasuite-s3` in `lasuite-demo-suite` with a NEW key of that user.
#   gate  buckets PREFIX-{docs,drive,messages}; its own IAM user IAMUSER (created) with the managed policy POLICY; CORS for https://drive-gate.<DOMAIN>
#         and https://messages-gate.<DOMAIN> (HOSTSUFFIX=<word> replaces `gate` in those host names); Secret `lasuite-s3` in `lasuite-dev-gate` with a NEW key of
#         that user. It is on the lab SNO, like `aio`: KUBECONFIG is always ~/.kube/lsnsno.kubeconfig and DOMAIN defaults to the lab domain.
# Environment: PREFIX, IAMUSER, POLICY and REGION have NO default: give them in the environment or in ~/.config/lsn/s3-lab.env (template: s3-lab.env.template, see lab-env.sh);
#   for a set the QUALIFIED names are required (AIO_PREFIX, DEMO_IAMUSER, GATE_POLICY, ...): the plain PREFIX, IAMUSER and POLICY are never read for a set (the plain IAMUSER is the backup user).
#   REGION is the one name that falls back (AIO_REGION, then REGION). The names are never printed: the output shows <PREFIX>, <IAMUSER>, <POLICY>, <REGION>.
#   DOMAIN [apps.lsnsno.startx.fr, on the lab cluster only]  KUBECONFIG [`aio` and `gate`: always ~/.kube/lsnsno.kubeconfig, an exported one is ignored; `demo`: the cluster of the demo, set explicitly]
#   NAMESPACE and COPY_FROM (namespace to copy the aio Secret from, [none: a new key]) can be overridden.
#   S3 bucket names are global to AWS: for `demo` on any other cluster, DOMAIN (the router wildcard domain of the cluster) and KUBECONFIG must be set explicitly, and the script prints the plan and asks for
#   confirmation (CONFIRM=yes to skip). `demo` uses the lab domain only when KUBECONFIG points at the lab cluster (https://api.lsnsno.startx.fr:6443).
set -Eeuo pipefail
trap 'echo "FAILED (exit $?) at line $LINENO: $BASH_COMMAND" >&2' ERR

SET=${1:-}; [ $# -gt 0 ] && shift || true
CHECK=0 DRY=0 SECRETONLY=0 NOSECRET=0 ROTATE=0 NEWKEY=0
for a in "$@"; do
  case $a in
    --check) CHECK=1 ;; --dry-run) DRY=1 ;; --secret-only) SECRETONLY=1 ;; --no-secret) NOSECRET=1 ;; --rotate) ROTATE=1 ;; --new-key) NEWKEY=1 ;;
    -h|--help) sed -n '2,34p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option: $a (see --help)" >&2; exit 2 ;;
  esac
done
case $SET in
  aio)  CREATEUSER=0; NAMESPACE=${NAMESPACE:-lasuite-dev-allinone}; HOSTSUFFIX=aio ;;
  demo) CREATEUSER=1; NAMESPACE=${NAMESPACE:-lasuite-demo-suite};   HOSTSUFFIX=demo ;;
  gate) CREATEUSER=1; NAMESPACE=${NAMESPACE:-lasuite-dev-gate};     HOSTSUFFIX=${HOSTSUFFIX:-gate}
        [[ $HOSTSUFFIX =~ ^[a-z0-9]([a-z0-9-]{0,30}[a-z0-9])?$ ]] || { echo "HOSTSUFFIX is not a host name word (lower case letters, digits, hyphens)" >&2; exit 2; } ;;
  *) echo "usage: $0 aio|demo|gate [--check|--dry-run|--secret-only|--no-secret|--rotate|--new-key]" >&2; exit 2 ;;
esac
COPY_FROM=${COPY_FROM:-}
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
source "$HERE/lab-env.sh"
lsn_lab_want_set PREFIX "$SET"; lsn_lab_want_set IAMUSER "$SET"; lsn_lab_want_set POLICY "$SET"; lsn_lab_want REGION "$SET"
lsn_lab_identity
lsn_lab_mask_start PREFIX IAMUSER POLICY REGION ACCOUNT CALLER_ARN
LAB_SERVER=https://api.lsnsno.startx.fr:6443
if [ "$SET" = demo ]; then
  # the demo set: the lab defaults only on the lab cluster; anywhere else the names must be given
  lab=no
  if [ -n "${KUBECONFIG:-}" ] && command -v oc >/dev/null 2>&1 && [ "$(KUBECONFIG=$KUBECONFIG oc whoami --show-server 2>/dev/null)" = "$LAB_SERVER" ]; then lab=yes; fi
  if [ -z "${DOMAIN:-}" ]; then
    if [ "$lab" = yes ]; then DOMAIN=apps.lsnsno.startx.fr
    else
      echo "The set 'demo' needs DOMAIN, because this cluster is not the STARTX lab (or KUBECONFIG is not set):" >&2
      echo "  DOMAIN  the router wildcard domain of the cluster, for the CORS origins (oc get ingresses.config/cluster -o jsonpath='{.spec.domain}')" >&2
      echo "  KUBECONFIG  the cluster of the demo, for the Secret" >&2
      echo "Example:  DOMAIN=apps.example.com KUBECONFIG=~/.kube/demo AWS_PROFILE=... $0 demo" >&2; exit 2
    fi
  fi
else
  DOMAIN=${DOMAIN:-apps.lsnsno.startx.fr}
fi
SECRET=lasuite-s3
APPS=(docs drive messages)
export AWS_REGION=$REGION AWS_DEFAULT_REGION=$REGION
if [ "$SET" = aio ] || [ "$SET" = gate ]; then export KUBECONFIG=$HOME/.kube/lsnsno.kubeconfig; fi   # aio and gate are the lab: an exported KUBECONFIG (another cluster) is ignored

say() { printf '\033[1m== %s\033[0m\n' "$*"; }
ok()  { printf '   ok: %s\n' "$*"; }
run() { if [ "$DRY" = 1 ]; then printf '   [dry-run] %s\n' "$*"; else "$@"; fi; }
done_ok() { [ "$DRY" = 1 ] || ok "$*"; }
runq() { if [ "$DRY" = 1 ]; then printf '   [dry-run] %s\n' "$*"; else "$@" >/dev/null; fi; }
need() { command -v "$1" >/dev/null || { echo "missing command: $1" >&2; exit 1; }; }
bucket() { echo "$PREFIX-$1"; }
fill() { sed "s/__BUCKET__/$1/g" "$HERE/$2" | tr -d '\n'; }
cors_for() { # the exact browser origins of the set, PUT only, ETag exposed (the multipart uploads of Messages read it)
  printf '{"CORSRules":[{"ID":"browser-uploads-from-the-%s-apps","AllowedOrigins":["https://%s-%s.%s"],"AllowedMethods":["PUT"],"AllowedHeaders":["*"],"ExposeHeaders":["ETag"],"MaxAgeSeconds":3000}]}' "$SET" "$1" "$HOSTSUFFIX" "$DOMAIN"
}
policy_doc() { # one policy for the three buckets of the set
  local l="" o=""
  for a in "${APPS[@]}"; do l="$l${l:+,}\"arn:aws:s3:::$(bucket $a)\""; o="$o${o:+,}\"arn:aws:s3:::$(bucket $a)/*\""; done
  printf '{"Version":"2012-10-17","Statement":[{"Sid":"ListTheBuckets","Effect":"Allow","Action":["s3:ListBucket","s3:GetBucketLocation","s3:ListBucketMultipartUploads","s3:GetBucketCORS"],"Resource":[%s]},{"Sid":"ObjectsOfTheBuckets","Effect":"Allow","Action":["s3:GetObject","s3:PutObject","s3:DeleteObject","s3:AbortMultipartUpload","s3:ListMultipartUploadParts"],"Resource":[%s]}]}' "$l" "$o"
}
# oc_found <oc get arguments>: 0 when the object exists, 1 only when the API answers NotFound. Any other answer (an expired token, no route to the
# cluster, Forbidden) stops the script: "I could not ask" must never be read as "it does not exist".
oc_found() { local err
  if err=$(oc get "$@" 2>&1 >/dev/null); then return 0; fi
  case $err in *NotFound*) return 1 ;; esac
  echo "oc get $*: $err" >&2; echo "   the cluster did not answer the question (this is not 'missing'): check oc login, then run again" >&2; exit 1; }
# the Secrets are in the cluster of KUBECONFIG, and the script must know it can read it before it changes anything in AWS
cluster_login() { local server
  server=$(oc whoami --show-server 2>/dev/null || true)
  oc whoami --request-timeout=20s >/dev/null 2>&1 || { echo "not logged in to ${server:-the cluster of KUBECONFIG}: run oc login, then run again" >&2; exit 1; }; }
secret_exists() { oc_found -n "$NAMESPACE" secret "$SECRET"; }
bucket_exists() { aws s3api head-bucket --bucket "$1" >/dev/null 2>&1; }
user_exists()   { aws iam get-user --user-name "$IAMUSER" >/dev/null 2>&1; }

need aws; [ "$CHECK" = 1 ] || [ "$NOSECRET" = 1 ] || need oc
if [ "$SET" = demo ] && [ "$NOSECRET" = 0 ] && [ -z "${KUBECONFIG:-}" ]; then echo "set KUBECONFIG to the cluster of the demo (the Secret goes there), or use --no-secret" >&2; exit 2; fi
# the personal ~/.kube/config holds the customer clusters: never the one that the Secret is written to (nor part of a KUBECONFIG list)
if [ "$SET" = demo ] && [ -n "${KUBECONFIG:-}" ]; then
  personal=$(readlink -f "$HOME/.kube/config" 2>/dev/null || echo "$HOME/.kube/config"); IFS=: read -ra kcs <<<"$KUBECONFIG"
  for p in "${kcs[@]}"; do
    [ "$(readlink -f "$p" 2>/dev/null || echo "$p")" != "$personal" ] || { echo "REFUSED: KUBECONFIG is, or includes, the personal ~/.kube/config (customer clusters): set it to the kubeconfig of the demo cluster only" >&2; exit 2; }
  done
fi
for f in bucket-policy.json encryption.json lifecycle.json iam-policy.json; do [ -f "$HERE/$f" ] || { echo "missing $HERE/$f: run from a checkout of lsn-startx-context" >&2; exit 1; }; done
if [ "$NOSECRET" = 0 ] && command -v oc >/dev/null && [ -n "${KUBECONFIG:-}" ]; then cluster_login; fi   # before the first AWS action

if [ "$SET" = demo ] && [ "$CHECK" = 0 ] && [ "$DRY" = 0 ]; then
  echo "About to create, for the set 'demo':"
  echo "   buckets  $PREFIX-docs, $PREFIX-drive, $PREFIX-messages  ($REGION)   CORS origins  https://drive-demo.$DOMAIN and https://messages-demo.$DOMAIN"
  echo "   IAM user $IAMUSER with the managed policy $POLICY, Secret lasuite-s3 in $NAMESPACE of $( [ -n "${KUBECONFIG:-}" ] && oc whoami --show-server 2>/dev/null || echo 'no cluster (--no-secret)')"
  if [ "${CONFIRM:-}" != yes ]; then lsn_lab_prompt "Type 'yes' to continue: "; read -r answer; [ "$answer" = yes ] || { echo "not confirmed" >&2; exit 1; }; fi
fi
say "Set '$SET': buckets $(for a in "${APPS[@]}"; do printf '%s ' "$(bucket $a)"; done)"
ok "AWS credentials work (the account id and the ARN are not printed)"
echo "   IAM user : $IAMUSER   managed policy: $POLICY   Secret: $NAMESPACE/$SECRET   cluster: $( [ -n "${KUBECONFIG:-}" ] && command -v oc >/dev/null && oc whoami --show-server 2>/dev/null || echo 'none (--no-secret)')"

if [ "$CHECK" = 1 ]; then
  say "Check (read only)"
  for a in "${APPS[@]}"; do b=$(bucket $a)
    if bucket_exists "$b"; then ok "$b exists"; else echo "   MISSING: $b"; continue; fi
    printf '   %s: public access block %s, encryption %s, ownership %s' "$b" \
      "$(aws s3api get-public-access-block --bucket "$b" --query 'PublicAccessBlockConfiguration.[BlockPublicAcls,IgnorePublicAcls,BlockPublicPolicy,RestrictPublicBuckets]' --output text 2>&1 | tr '\t' ',')" \
      "$(aws s3api get-bucket-encryption --bucket "$b" --query 'ServerSideEncryptionConfiguration.Rules[0].ApplyServerSideEncryptionByDefault.SSEAlgorithm' --output text 2>&1)" \
      "$(aws s3api get-bucket-ownership-controls --bucket "$b" --query 'OwnershipControls.Rules[0].ObjectOwnership' --output text 2>&1)"
    if [ "$a" = docs ]; then echo ", no CORS expected"; else printf ', CORS origins %s\n' "$(aws s3api get-bucket-cors --bucket "$b" --query 'CORSRules[].AllowedOrigins[]' --output text 2>&1)"; fi
  done
  if user_exists; then ok "IAM user $IAMUSER exists"; aws iam list-attached-user-policies --user-name "$IAMUSER" --query 'AttachedPolicies[].PolicyName' --output text | sed 's/^/   attached policies: /'
    aws iam list-access-keys --user-name "$IAMUSER" --query 'AccessKeyMetadata[].[AccessKeyId,Status,CreateDate]' --output text | sed 's/^/   access key (id, status, date): /'
  else echo "   MISSING: IAM user $IAMUSER"; fi
  if command -v oc >/dev/null && secret_exists; then ok "Secret exists; keys:"; oc -n "$NAMESPACE" get secret "$SECRET" -o go-template='{{range $k,$v := .data}}   - {{$k}}{{"\n"}}{{end}}'; else echo "   Secret $NAMESPACE/$SECRET not found (or oc not available)"; fi
  exit 0
fi

if [ "$SECRETONLY" = 0 ]; then
  say "1. Buckets: private, ACLs disabled, encrypted, TLS 1.2 only, abandoned multipart uploads aborted; CORS on drive and messages"
  for a in "${APPS[@]}"; do b=$(bucket $a)
    if bucket_exists "$b"; then ok "$b already exists, settings applied again"
    else runq aws s3api create-bucket --bucket "$b" --region "$REGION" --create-bucket-configuration "LocationConstraint=$REGION"; done_ok "created bucket $b ($REGION)"; fi
    run aws s3api put-public-access-block --bucket "$b" --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
    run aws s3api put-bucket-ownership-controls --bucket "$b" --ownership-controls 'Rules=[{ObjectOwnership=BucketOwnerEnforced}]'
    run aws s3api put-bucket-policy --bucket "$b" --policy "$(fill "$b" bucket-policy.json)"
    run aws s3api put-bucket-encryption --bucket "$b" --server-side-encryption-configuration "file://$HERE/encryption.json"
    runq aws s3api put-bucket-lifecycle-configuration --bucket "$b" --lifecycle-configuration "file://$HERE/lifecycle.json"
    done_ok "$b: public access blocked, ACLs disabled, TLS-only policy, SSE-S3, lifecycle"
    if [ "$a" != docs ]; then run aws s3api put-bucket-cors --bucket "$b" --cors-configuration "$(cors_for "$a")"; done_ok "$b: CORS (PUT) for https://$a-$HOSTSUFFIX.$DOMAIN"; fi
    # read back: a bucket that is not there is a failure, not a silence
    [ "$DRY" = 1 ] || bucket_exists "$b" || { echo "   the bucket $b does not answer after its creation: stop" >&2; exit 1; }
  done

  say "2. IAM: one managed policy for the three buckets, attached to $IAMUSER"
  if user_exists; then ok "user $IAMUSER exists"
  elif [ "$CREATEUSER" = 1 ]; then runq aws iam create-user --user-name "$IAMUSER"; done_ok "created IAM user $IAMUSER"
  elif [ "$DRY" = 1 ]; then echo "   [dry-run] the IAM user $IAMUSER must exist (it holds the dev buckets)"
  else echo "   the IAM user $IAMUSER must exist (it holds the dev buckets): stop" >&2; exit 1; fi
  ARN="arn:aws:iam::$ACCOUNT:policy/$POLICY"
  if aws iam get-policy --policy-arn "$ARN" >/dev/null 2>&1; then
    ok "policy $POLICY exists: new default version"
    if [ "$DRY" = 0 ]; then
      n=$(aws iam list-policy-versions --policy-arn "$ARN" --query 'length(Versions)' --output text)
      if [ "$n" -ge 5 ]; then aws iam delete-policy-version --policy-arn "$ARN" --version-id "$(aws iam list-policy-versions --policy-arn "$ARN" --query 'sort_by(Versions[?!IsDefaultVersion],&CreateDate)[0].VersionId' --output text)"; fi
    fi
    runq aws iam create-policy-version --policy-arn "$ARN" --policy-document "$(policy_doc)" --set-as-default; done_ok "policy $POLICY: new default version"
  else
    runq aws iam create-policy --policy-name "$POLICY" --policy-document "$(policy_doc)"; done_ok "created managed policy $POLICY"
  fi
  run aws iam attach-user-policy --user-name "$IAMUSER" --policy-arn "$ARN"
  if [ "$DRY" = 0 ]; then
    aws iam list-attached-user-policies --user-name "$IAMUSER" --query 'AttachedPolicies[].PolicyArn' --output text | tr '\t' '\n' | grep -qx "$ARN" \
      || { echo "   the policy $POLICY is not attached to $IAMUSER after the attach: stop" >&2; exit 1; }
    ok "policy $POLICY attached to $IAMUSER (read back)"
  fi
fi

if [ "$NOSECRET" = 1 ]; then say "3. Secret skipped (--no-secret)"; exit 0; fi
say "3. Secret $SECRET in $NAMESPACE (the key is piped, never printed)"
if [ "$DRY" = 1 ]; then echo "   [dry-run] $( [ "$SET" = aio ] && [ "$NEWKEY" = 0 ] && [ -n "$COPY_FROM" ] && echo "copy the Secret of $COPY_FROM" || echo "aws iam create-access-key | oc create secret" ) into $NAMESPACE"; exit 0; fi
if ! oc_found namespace "$NAMESPACE"; then echo "   the namespace $NAMESPACE does not exist yet: create it (or let the platform create it), then run again with --secret-only"; exit 0; fi
if secret_exists && [ "$ROTATE" = 0 ]; then ok "Secret $NAMESPACE/$SECRET already exists: left alone (--rotate for the demo and gate users)"; exit 0; fi
if [ "$SET" = aio ] && [ "$NEWKEY" = 0 ] && [ -n "$COPY_FROM" ]; then
  oc_found -n "$COPY_FROM" secret "$SECRET" || { echo "   the Secret $SECRET of $COPY_FROM, the source of the copy, does not exist: stop (or use --new-key)" >&2; exit 1; }
  oc -n "$COPY_FROM" get secret "$SECRET" -o json | python3 -c '
import json,sys
s=json.load(sys.stdin)
print(json.dumps({"apiVersion":"v1","kind":"Secret","metadata":{"name":"'"$SECRET"'","namespace":"'"$NAMESPACE"'"},"type":s.get("type","Opaque"),"data":s["data"]}))' | oc apply -f - >/dev/null
  ok "Secret copied from $COPY_FROM (same user, same key)"
else
  OLD=$(aws iam list-access-keys --user-name "$IAMUSER" --query 'AccessKeyMetadata[].AccessKeyId' --output text)
  if [ "$(wc -w <<<"$OLD")" -ge 2 ]; then
    [ "$ROTATE" = 1 ] || { echo "   $IAMUSER already has two access keys (the AWS limit): run again with --rotate" >&2; exit 1; }
    OLDEST=$(aws iam list-access-keys --user-name "$IAMUSER" --query 'sort_by(AccessKeyMetadata,&CreateDate)[0].AccessKeyId' --output text)
    aws iam delete-access-key --user-name "$IAMUSER" --access-key-id "$OLDEST"; OLD=${OLD//$OLDEST/}
  fi
  aws iam create-access-key --user-name "$IAMUSER" --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text \
    | { read -r AK SK
        if secret_exists; then oc -n "$NAMESPACE" delete secret "$SECRET" >/dev/null; fi
        oc -n "$NAMESPACE" create secret generic "$SECRET" --from-env-file=<(printf 'AWS_ACCESS_KEY_ID=%s\nAWS_SECRET_ACCESS_KEY=%s\n' "$AK" "$SK") >/dev/null
        unset AK SK; }
  for k in $OLD; do aws iam delete-access-key --user-name "$IAMUSER" --access-key-id "$k"; ok "old access key $k deleted"; done
  ok "Secret created with a new key of $IAMUSER"
fi
oc -n "$NAMESPACE" label secret "$SECRET" lasuite.startx.fr/purpose=object-storage --overwrite >/dev/null
say "Done"; echo "   Tell lsn-main that $NAMESPACE/$SECRET exists. Next: ./create-s3-set.sh $SET --check"
