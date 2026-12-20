#!/usr/bin/env bash
# Tests of lab-env.sh and of the four scripts that use it (create-backup-bucket.sh, create-s3-set.sh, bucket-report.sh, ../demo/scripts/demo.sh):
# no default name, the local file is checked and never evaluated, a value is checked before any aws call and never printed.
# Every name is made up at run time; `aws` and `oc` are stubs that only write their arguments to a log file. Nothing runs against AWS or a cluster.
# Usage: environments/openshift/s3/lab-env-test.sh
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/lab-env-test.XXXXXX")"
trap '[[ -n "${KEEP:-}" ]] || rm -rf "$tmp"' EXIT
fails=0 out="" rc=0

pass() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }
want_rc() { [[ "$rc" == "$1" ]] && pass "exit $1: $2" || bad "$2 (exit $rc, want $1)"; }
refused() { [[ "$rc" != 0 ]] && pass "refused: $1" || bad "$1 (it went through)"; }
has() { grep -qF -- "$1" <<<"$out" && pass "$2" || bad "$2 (no \"$1\")"; }
hasnt() { grep -qF -- "$1" <<<"$out" && bad "$2 (found a value)" || pass "$2"; }
r() { printf '%s%s' "$1" "$RANDOM$RANDOM"; }   # a made-up name

# made-up names
B_BACKUP="$(r zzb)-bk" U_BACKUP="$(r zzu)_bk" REG="zz-test-9"
P_AIO="$(r zzp)-aio" U_AIO="$(r zzu)_aio" POL_AIO="$(r zzpol)_aio"
P_DEMO="$(r zzp)-demo" U_DEMO="$(r zzu)_demo" POL_DEMO="$(r zzpol)_demo"
P_GATE="$(r zzp)-gate" U_GATE="$(r zzu)_gate" POL_GATE="$(r zzpol)_gate"
B1="$(r zzr)-one" B2="$(r zzr)-two"
ACCT="$(printf '%012d' "$((RANDOM * RANDOM + 100000000))")" CALLER="arn:aws:iam::$ACCT:user/$(r zzw)"
# made-up access key ids (20 characters, AKIA/ASIA prefix); the stub `aws iam list-access-keys` returns them
akid() { printf '%s%s' "$1" "$(LC_ALL=C tr -dc 'A-Z0-9' </dev/urandom | head -c16)"; }
KEY1="$(akid AKIA)" KEY2="$(akid ASIA)"
all_values=("$KEY1" "$KEY2" "$ACCT" "$CALLER" "$B_BACKUP" "$U_BACKUP" "$REG" "$P_AIO" "$U_AIO" "$POL_AIO" "$P_DEMO" "$U_DEMO" "$POL_DEMO" "$P_GATE" "$U_GATE" "$POL_GATE" "$B1" "$B2")

home="$tmp/home"; mkdir -p "$home/.config/lsn" "$tmp/bin"
log="$tmp/calls.log"; : >"$log"
# stubs: the arguments go to the log file and to stdout (so that the filter of the script is exercised), never anywhere else
cat >"$tmp/bin/aws" <<EOF
#!/usr/bin/env bash
echo "aws \$*" >>"$log"
case "\$*" in
  *get-caller-identity*) echo "$ACCT $CALLER" ;;
  *list-access-keys*"[].AccessKeyId"*) echo "$KEY1" ;;
  *list-access-keys*) printf '%s\tActive\t2026-12-20T10:00:00+00:00\n' "$KEY1" "$KEY2" ;;
  *get-bucket-versioning*) echo Enabled ;;
  *list-objects-v2*) printf '0\t0\n' ;;
  *list-object-versions*) echo 0 ;;
  *) echo "stub aws \$*" ;;
esac
exit 0
EOF
cat >"$tmp/bin/oc" <<EOF
#!/usr/bin/env bash
echo "oc \$*" >>"$log"
case "\$*" in *"whoami --show-server"*) echo "https://stub.invalid:6443";; esac
exit 0
EOF
chmod +x "$tmp/bin/aws" "$tmp/bin/oc"

envfile="$home/.config/lsn/s3-lab.env"
write_env() {  # write_env <content>: a good file, mode 600
  rm -f "$envfile"; printf '%s\n' "$1" >"$envfile"; chmod 600 "$envfile"
}
good_env="REGION=$REG
BUCKET=$B_BACKUP
IAMUSER=$U_BACKUP
AIO_PREFIX=$P_AIO
AIO_IAMUSER=$U_AIO
AIO_POLICY=$POL_AIO
DEMO_PREFIX=$P_DEMO
DEMO_IAMUSER=$U_DEMO
DEMO_POLICY=$POL_DEMO
GATE_PREFIX=$P_GATE
GATE_IAMUSER=$U_GATE
GATE_POLICY=$POL_GATE
BUCKETS=$B1 $B2"
run() {  # run <script> [args]: clean environment, HOME in the temp folder, the stubs first in PATH
  : >"$log"
  out="$(env -i HOME="$home" PATH="$tmp/bin:/usr/bin:/bin" TERM=dumb "$@" 2>&1)"; rc=$?
}
run_env() {  # run_env VAR=value ... -- <script> [args]
  local vars=(); while [ "$1" != -- ]; do vars+=("$1"); shift; done; shift
  : >"$log"
  out="$(env -i HOME="$home" PATH="$tmp/bin:/usr/bin:/bin" TERM=dumb "${vars[@]}" "$@" 2>&1)"; rc=$?
}
no_value_in_output() { local v; for v in "${all_values[@]}"; do hasnt "$v" "$1: a value is not in the output"; done; }
no_aws_call() { [ ! -s "$log" ] && pass "$1: no aws or oc call was made" || bad "$1: aws or oc was called"; }

backup="$here/create-backup-bucket.sh" set="$here/create-s3-set.sh" report="$here/bucket-report.sh" demo="$here/../demo/scripts/demo.sh"

# 1. help needs no value
run "$backup" --help; want_rc 0 "create-backup-bucket.sh --help works with no file and no value"
run "$set" aio --help; want_rc 0 "create-s3-set.sh aio --help works with no file and no value"
run "$report" --help; want_rc 0 "bucket-report.sh --help works with no file and no value"
run "$demo" status --help; want_rc 0 "demo.sh status --help works with no file and no value"

# 2. no default: nothing in the environment and no file
rm -f "$envfile"
run "$backup" --dry-run; refused "create-backup-bucket.sh with no value"; has "BUCKET" "it names the variable"; no_aws_call "no value"
run "$set" aio --dry-run --no-secret; refused "create-s3-set.sh aio with no value"; has "PREFIX" "it names the variable"; no_aws_call "no value (set)"
run "$report"; refused "bucket-report.sh with no value"; no_aws_call "no value (report)"
run "$demo" status; refused "demo.sh with no value"; has "PREFIX" "it names the variable"

# 3. a good file: the dry run works, the real value reaches aws, and no value is printed
write_env "$good_env"
run "$backup" --dry-run; want_rc 0 "create-backup-bucket.sh --dry-run with a good file"
no_value_in_output "backup dry run"; has "<BUCKET>" "the bucket is shown as <BUCKET>"; has "<IAMUSER>" "the IAM user is shown as <IAMUSER>"
grep -qF -- "$B_BACKUP" "$log" && pass "the real bucket reached the aws call" || bad "the aws call did not receive the bucket"
run "$set" aio --dry-run --no-secret; want_rc 0 "create-s3-set.sh aio --dry-run --no-secret"
no_value_in_output "set aio dry run"; has "<PREFIX>" "the prefix is shown as <PREFIX>"
grep -qF -- "$P_AIO-docs" "$log" && pass "the aio prefix (qualified key) reached the aws call" || bad "the qualified AIO_PREFIX was not used"
grep -qF -- "$P_DEMO" "$log" && bad "the demo prefix leaked into the aio set" || pass "the demo prefix is not used for the aio set"
run "$report"; want_rc 0 "bucket-report.sh with BUCKETS in the file"
no_value_in_output "report"; has "<BUCKETS_1>" "the first bucket is shown as <BUCKETS_1>"
run "$report" "$B1"; want_rc 0 "bucket-report.sh with a bucket as argument"; no_value_in_output "report with an argument"
run "$report" 'Bad_Name'; refused "bucket-report.sh with an argument that is not a bucket name"; no_aws_call "bad argument"; hasnt "Bad_Name" "the bad argument is not echoed"

# 3b. the set `gate`: its own qualified names (GATE_*), the lab Secret namespace, its CORS origins; the other sets' names are not used
run "$set" gate --dry-run --no-secret; want_rc 0 "create-s3-set.sh gate --dry-run --no-secret"
no_value_in_output "set gate dry run"; has "<PREFIX>" "gate: the prefix is shown as <PREFIX>"
grep -qF -- "$P_GATE-messages" "$log" && pass "the gate prefix (GATE_PREFIX) reached the aws call" || bad "GATE_PREFIX was not used"
grep -qE -- "$P_AIO|$P_DEMO" "$log" && bad "the aio or demo prefix leaked into the gate set" || pass "the aio and demo prefixes are not used for the gate set"
has "https://drive-gate." "gate: CORS origin of drive"; has "https://messages-gate." "gate: CORS origin of messages"
run "$set" gate --dry-run; want_rc 0 "create-s3-set.sh gate --dry-run (with the Secret step)"; has "lasuite-dev-gate" "gate: the Secret goes to lasuite-dev-gate"
run_env HOSTSUFFIX=gate2 -- "$set" gate --dry-run --no-secret; want_rc 0 "gate with HOSTSUFFIX"; has "https://drive-gate2." "HOSTSUFFIX changes the CORS origins of gate"
run_env 'HOSTSUFFIX=Bad Word' -- "$set" gate --dry-run --no-secret; refused "gate with an invalid HOSTSUFFIX"; no_aws_call "invalid HOSTSUFFIX"
write_env "REGION=$REG
AIO_PREFIX=$P_AIO"; run "$set" gate --dry-run --no-secret; refused "gate with no GATE_ names"; has "PREFIX" "gate: the message names the variable"; no_aws_call "gate with no names"
write_env "$good_env"

# 3c. a set reads its QUALIFIED names only: the plain IAMUSER of the file is the user of the database backups, and a set must never act on it.
# Every plain name is present (the backup user among them); a qualified name is missing, alone or all. Refused by the name of the qualified variable, before any aws call.
plain="REGION=$REG
BUCKET=$B_BACKUP
IAMUSER=$U_BACKUP
PREFIX=$(r zzplain)-pfx
POLICY=$(r zzplain)_pol"
for S in aio demo gate; do
  U="${S^^}"; script=("$set" "$S" --dry-run --no-secret); [ "$S" != demo ] || script=("$set" demo --dry-run --no-secret)
  own="${U}_PREFIX=$(r zzq)-$S
${U}_IAMUSER=$(r zzq)_$S
${U}_POLICY=$(r zzq)_pol_$S"
  # no qualified name at all
  write_env "$plain"; run "${script[@]}"; refused "set $S with the plain names only"; no_aws_call "set $S with the plain names only"
  has "${U}_PREFIX" "set $S: the message names the qualified variable"; hasnt "$U_BACKUP" "set $S: the backup user is not in the output"
  # each qualified name missing on its own
  for N in PREFIX IAMUSER POLICY; do
    write_env "$plain
$(printf '%s\n' "$own" | grep -v "^${U}_$N=")"
    run "${script[@]}"; refused "set $S without ${U}_$N"; no_aws_call "set $S without ${U}_$N"; has "${U}_$N" "set $S: the message names ${U}_$N"
    grep -qF -- "$U_BACKUP" "$log" && bad "set $S without ${U}_$N: the backup user reached an aws call" || pass "set $S without ${U}_$N: the backup user did not reach an aws call"
  done
  # the plain names in the ENVIRONMENT are not read either
  write_env "$own
REGION=$REG"
  grep -v "^${U}_IAMUSER=" "$envfile" >"$envfile.new"; mv "$envfile.new" "$envfile"; chmod 600 "$envfile"
  run_env "IAMUSER=$U_BACKUP" -- "${script[@]}"; refused "set $S with a plain IAMUSER in the environment"; no_aws_call "set $S plain IAMUSER in the environment"; has "${U}_IAMUSER" "set $S: the message names ${U}_IAMUSER"
  # all three qualified names: it goes through, with its own user and not the backup one
  write_env "$plain
$own"
  run_env DOMAIN=apps.example.invalid -- "${script[@]}"; want_rc 0 "set $S with its qualified names (and the plain ones present)"
  grep -qF -- "$U_BACKUP" "$log" && bad "set $S used the backup user" || pass "set $S did not use the backup user"
done
# demo.sh, which empties buckets: its prefix is DEMO_PREFIX only
write_env "$plain"; run "$demo" status; refused "demo.sh with a plain PREFIX only"; has "DEMO_PREFIX" "demo.sh: the message names DEMO_PREFIX"; no_aws_call "demo.sh with a plain PREFIX only"
run_env "PREFIX=$(r zzenv)-pfx" -- "$demo" status; refused "demo.sh with a plain PREFIX in the environment"; has "DEMO_PREFIX" "demo.sh: the message names DEMO_PREFIX (environment)"
# the backup script and the report read their own plain names, and no name of a set
write_env "$plain
$(printf 'AIO_IAMUSER=%s\nGATE_IAMUSER=%s\nAIO_PREFIX=%s' "$U_AIO" "$U_GATE" "$P_AIO")"
run "$backup" --dry-run; want_rc 0 "create-backup-bucket.sh with the plain names"
grep -qF -- "$U_AIO" "$log" || grep -qF -- "$U_GATE" "$log" && bad "the backup script read the user of a set" || pass "the backup script reads the plain IAMUSER only"
write_env "$good_env"

# 4. the environment wins over the file; a trace does not print a value
B_ENV="$(r zze)-env"
run_env "BUCKET=$B_ENV" -- "$backup" --dry-run; want_rc 0 "a value in the environment"
grep -qF -- "$B_ENV" "$log" && ! grep -qF -- "$B_BACKUP" "$log" && pass "the environment wins over the file" || bad "the environment did not win"
out="$(env -i HOME="$home" PATH="$tmp/bin:/usr/bin:/bin" TERM=dumb bash -x "$backup" --dry-run 2>&1)"; rc=$?
want_rc 0 "create-backup-bucket.sh under bash -x"; no_value_in_output "bash -x"

# 5. the file is refused when it is not safe
write_env "$good_env"; chmod 660 "$envfile"
run "$backup" --dry-run; refused "a file writable by the group"; no_aws_call "group-writable file"; no_value_in_output "group-writable file"
chmod 602 "$envfile"; run "$backup" --dry-run; refused "a file writable by others"; no_aws_call "other-writable file"
chmod 640 "$envfile"; run "$backup" --dry-run; want_rc 0 "a file readable by the group but not writable is accepted"
rm -f "$envfile"; write_env "$good_env"; mv "$envfile" "$tmp/real.env"; ln -s "$tmp/real.env" "$envfile"
run "$backup" --dry-run; refused "a link"; no_aws_call "link"
rm -f "$envfile"
# the owner check, with an `id` that answers another user (a good file cannot be made foreign without root)
mkdir -p "$tmp/bin2"; printf '#!/usr/bin/env bash\necho 424242\n' >"$tmp/bin2/id"; chmod +x "$tmp/bin2/id"
write_env "$good_env"
run_env "PATH=$tmp/bin2:$tmp/bin:/usr/bin:/bin" -- "$backup" --dry-run; refused "a file that the user running the script does not own"; no_aws_call "foreign owner"
run "$backup" --dry-run; want_rc 0 "the same good file is accepted by its owner"
if [ "$(id -u)" != 0 ] && [ -f /etc/hostname ] && [ "$(stat -c %u /etc/hostname)" != "$(id -u)" ]; then
  run_env "LSN_S3_LAB_ENV=/etc/hostname" -- "$backup" --dry-run; refused "a file that another user owns"; no_aws_call "foreign file"
else echo "skip a file that another user owns (no foreign file to point at)"; fi

# 6. a value that is not valid is refused by name, before any call, and never shown; nothing is evaluated
bad_values=('Bad_Name!' 'UPPERZq' 'Zq9' "x\$(touch $tmp/pwned)" "x;touch $tmp/pwned2" 'a b')
for v in "${bad_values[@]}"; do
  write_env "REGION=$REG
BUCKET=$v
IAMUSER=$U_BACKUP"
  run "$backup" --dry-run; refused "an invalid bucket value"; no_aws_call "invalid bucket value"
  has "BUCKET" "the message names the variable"
  grep -qF -- "$v" <<<"$out" && bad "the invalid value was echoed" || pass "the invalid value is not echoed"
done
[ ! -e "$tmp/pwned" ] && [ ! -e "$tmp/pwned2" ] && pass "no value was evaluated" || bad "a value was evaluated"
write_env "REGION=$REG
BUCKET=$B_BACKUP
IAMUSER=bad user"; run "$backup" --dry-run; refused "an IAM user with a space"
write_env "REGION=Not-A-Region
BUCKET=$B_BACKUP
IAMUSER=$U_BACKUP"; run "$backup" --dry-run; refused "an invalid region"
write_env "REGION=$REG
BUCKET=<lab-backup-bucket>
IAMUSER=$U_BACKUP"; run "$backup" --dry-run; refused "a placeholder left in the file"; has "BUCKET" "the message names the variable"
write_env "$good_env
export FOO=1"; run "$backup" --dry-run; refused "a line that is not KEY=VALUE"
write_env "$good_env
UNKNOWN_NAME=1"; run "$backup" --dry-run; refused "a key that is not known"
write_env "$good_env
BUCKET=\$(touch $tmp/pwned3)"; run "$backup" --dry-run; [ ! -e "$tmp/pwned3" ] && pass "a repeated key with a command is not run" || bad "a command was run"

# 7. an AWS access key id is masked: <ACCESS_KEY_ID ...abcd>, the last 4 characters only (lines printed by --check and by --rotate, an error text of aws)
write_env "$good_env"
k1="${KEY1: -4}" k2="${KEY2: -4}"
run "$backup" --check; want_rc 0 "create-backup-bucket.sh --check"
hasnt "$KEY1" "backup --check: the first access key id is not in the output"; hasnt "$KEY2" "backup --check: the second access key id is not in the output"
has "<ACCESS_KEY_ID ...$k1>" "backup --check: the first key shows its last 4 characters"; has "<ACCESS_KEY_ID ...$k2>" "backup --check: the second key shows its last 4 characters"
has "Active" "backup --check: the status of the key is kept"
run "$backup" --rotate; want_rc 0 "create-backup-bucket.sh --rotate"
hasnt "$KEY1" "backup --rotate: the id of the deleted key is not in the output"; has "old access key <ACCESS_KEY_ID ...$k1> deleted" "backup --rotate: the deleted key shows its last 4 characters"
grep -qF -- "--access-key-id $KEY1" "$log" && pass "backup --rotate: the real id reached the aws call" || bad "backup --rotate: aws did not receive the real id"
run "$set" aio --check --no-secret; want_rc 0 "create-s3-set.sh aio --check --no-secret"
hasnt "$KEY1" "set --check: the access key id is not in the output"; has "<ACCESS_KEY_ID ...$k1>" "set --check: the key shows its last 4 characters"
# the filter itself, on stdout and on stderr; text that is not an access key id is left alone
out="$(env -i HOME="$home" PATH="$tmp/bin:/usr/bin:/bin" TERM=dumb K="$KEY2" bash -c 'source "$1"; lsn_lab_mask_start; echo "id $K and AKIAshort and akia0123456789abcdef0123 and ${K}${K}"; echo "denied for $K" >&2' _ "$here/lab-env.sh" 2>&1)"
hasnt "$KEY2" "filter: no access key id on stdout or stderr"; has "denied for <ACCESS_KEY_ID ...$k2>" "filter: stderr is filtered"
has "AKIAshort and akia0123456789abcdef0123" "filter: text that is not an access key id is left alone"
has "<ACCESS_KEY_ID ...$k2><ACCESS_KEY_ID ...$k2>" "filter: two ids on one line are both masked"

# 8. the repository holds no default name
if grep -rIlE 'startx-lsn''sno|lsn''sno-[a-z]' "$here" "$here/../demo/scripts" >/dev/null 2>&1; then bad "a lab name is still in these folders"; else pass "no lab name is left in the S3 and demo folders"; fi

((fails == 0)) && echo "all passed" || { echo "$fails failed"; exit 1; }
