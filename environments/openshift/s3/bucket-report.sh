#!/usr/bin/env bash
# READ-ONLY report of the lab S3 buckets: existence, creation date, versioning, number of objects and total size. It deletes and changes nothing.
#
# FOR THE PERSON WITH AWS ACCESS, run on your own workstation: Claude never runs it and never handles an AWS credential.
#   AWS_PROFILE=<a profile that may list the buckets> ./bucket-report.sh [bucket ...]
# Without arguments it reports the buckets of the lab: the three dev buckets (their Suites were retired on 2026-12-10), the set `aio`, the set `demo` and the backup bucket.
# The size and the count are summed from `list-objects-v2` (a few LIST requests per thousand objects, no data transfer), with `--versions` counted separately when the bucket is versioned.
# Environment: REGION [eu-north-1].
set -Eeuo pipefail
REGION=${REGION:-eu-north-1}
case ${1:-} in -h|--help) sed -n '2,9p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;; esac
command -v aws >/dev/null || { echo "missing command: aws" >&2; exit 1; }
if [ $# -gt 0 ]; then BUCKETS=("$@"); else
  BUCKETS=(startx-lsnsno-docs startx-lsnsno-drive startx-lsnsno-messages
           startx-lsnsno-aio-docs startx-lsnsno-aio-drive startx-lsnsno-aio-messages
           startx-lsnsno-demo-docs startx-lsnsno-demo-drive startx-lsnsno-demo-messages
           startx-lsnsno-backup)
fi
aws sts get-caller-identity --query '[Account,Arn]' --output text >/dev/null || { echo "no AWS access: set AWS_PROFILE" >&2; exit 1; }
human() { python3 - "$1" <<'PY'
import sys
n = float(sys.argv[1] or 0)
for u in ("B", "KiB", "MiB", "GiB", "TiB"):
    if n < 1024 or u == "TiB": print(f"{n:.1f} {u}" if u != "B" else f"{int(n)} B"); break
    n /= 1024
PY
}
printf '%-34s %-10s %-11s %9s %12s  %s\n' BUCKET EXISTS VERSIONING OBJECTS SIZE NOTE
total_objects=0; total_bytes=0
for b in "${BUCKETS[@]}"; do
  if ! aws s3api head-bucket --bucket "$b" --region "$REGION" >/dev/null 2>&1; then
    printf '%-34s %-10s\n' "$b" "no/denied"; continue
  fi
  versioning=$(aws s3api get-bucket-versioning --bucket "$b" --region "$REGION" --query 'Status' --output text 2>/dev/null || echo "?")
  [ "$versioning" = "None" ] && versioning="off"
  read -r objects bytes < <(aws s3api list-objects-v2 --bucket "$b" --region "$REGION" --query '[length(Contents[]), sum(Contents[].Size)]' --output text 2>/dev/null | sed 's/None/0/g' | tr '\t' ' ')
  objects=${objects:-0}; bytes=${bytes:-0}
  note=""
  if [ "$versioning" != "off" ]; then
    v=$(aws s3api list-object-versions --bucket "$b" --region "$REGION" --query 'length(Versions[]) ' --output text 2>/dev/null | sed 's/None/0/')
    note="$v versions"
  fi
  printf '%-34s %-10s %-11s %9s %12s  %s\n' "$b" yes "$versioning" "$objects" "$(human "$bytes")" "$note"
  total_objects=$((total_objects + objects)); total_bytes=$((total_bytes + bytes))
done
printf '%-34s %-10s %-11s %9s %12s\n' TOTAL "" "" "$total_objects" "$(human "$total_bytes")"
echo "Nothing was changed. Delete a bucket only after emptying it, and never a bucket of a Suite that is still deployed (the set aio, the set demo)."
