#!/usr/bin/env bash
# Sourced by the lab S3 scripts (create-backup-bucket.sh, create-s3-set.sh, bucket-report.sh) and by demo/scripts/demo.sh. Do not run it.
#
# The names of the lab buckets, prefixes, IAM users and policies, and the region, are NOT in this repository (it is public). Each script
# asks this file for the ones it needs, with no default:
#   1. the environment (BUCKET=... ./create-backup-bucket.sh), then
#   2. the local file ~/.config/lsn/s3-lab.env (another path in LSN_S3_LAB_ENV), which the user creates from s3-lab.env.template.
# The file holds names only, never a key. Rules, so that a name cannot do harm or leak:
#   - the file is read, never sourced and never evaluated: each line is KEY=VALUE, a value is only ever stored with printf -v;
#   - it is refused unless it is a regular file (not a link), owned by the user running the script, and not writable by group or others;
#   - every value is checked against a strict pattern before any aws or oc call (the message names the variable, never its value);
#   - a missing value stops the script with a message that names the variable;
#   - lsn_lab_mask_start then filters the output of the script: a value that would be printed is replaced by <NAME>, so that a pasted
#     output never holds a lab name (an error text from aws is filtered too);
#   - the same filter masks every AWS access key id (20 characters, AKIA, ASIA... prefix) as <ACCESS_KEY_ID ...abcd>, the last 4 characters
#     only: the id is not a secret, but it identifies an IAM user and a pasted output must not carry it.
# A name that acts on one set is qualified by it and ONLY by it: for the set `aio`, AIO_PREFIX, AIO_IAMUSER and AIO_POLICY are required, and the plain PREFIX, IAMUSER and
# POLICY are never read for it (the plain IAMUSER is the backup user). REGION is shared: AIO_REGION is read first, then REGION.
case $- in *x*) set +x ;; esac   # a trace would print the values

LSN_LAB_ENV_FILE=${LSN_S3_LAB_ENV:-$HOME/.config/lsn/s3-lab.env}
declare -A LSN_LAB_FILE=()
LSN_LAB_FILE_LOADED=0
LSN_LAB_FILE_SHOWN='~/.config/lsn/s3-lab.env'
[ -z "${LSN_S3_LAB_ENV:-}" ] || LSN_LAB_FILE_SHOWN='the file named by LSN_S3_LAB_ENV'

lsn_lab_die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# the pattern of each variable, by its name without the set qualifier
lsn_lab_pattern() {
  case $1 in
    BUCKET)  echo '^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$' ;;
    PREFIX)  echo '^[a-z0-9][a-z0-9.-]{1,50}[a-z0-9]$' ;;
    IAMUSER|POLICY) echo '^[A-Za-z0-9+=,.@_-]{1,64}$' ;;
    REGION)  echo '^[a-z]{2}(-[a-z]+)+-[0-9]$' ;;
    BUCKETS) echo '^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]( [a-z0-9][a-z0-9.-]{1,61}[a-z0-9])*$' ;;
    *) return 1 ;;
  esac
}

# the file, once: checks, then KEY=VALUE lines into LSN_LAB_FILE (keys of the known names only)
lsn_lab_file_load() {
  [ "$LSN_LAB_FILE_LOADED" = 0 ] || return 0
  LSN_LAB_FILE_LOADED=1
  [ -e "$LSN_LAB_ENV_FILE" ] || return 0
  [ ! -L "$LSN_LAB_ENV_FILE" ] || lsn_lab_die "$LSN_LAB_FILE_SHOWN is a link: refused (it must be a regular file)"
  [ -f "$LSN_LAB_ENV_FILE" ] || lsn_lab_die "$LSN_LAB_FILE_SHOWN is not a regular file: refused"
  local owner perm
  owner=$(stat -c %u -- "$LSN_LAB_ENV_FILE") || lsn_lab_die "cannot read the attributes of $LSN_LAB_FILE_SHOWN"
  perm=$(stat -c %a -- "$LSN_LAB_ENV_FILE") || lsn_lab_die "cannot read the attributes of $LSN_LAB_FILE_SHOWN"
  [ "$owner" = "$(id -u)" ] || lsn_lab_die "$LSN_LAB_FILE_SHOWN is not owned by the user who runs this script: refused"
  perm=${perm: -3}
  case ${perm:1:1}${perm:2:1} in
    *[2367]*) lsn_lab_die "$LSN_LAB_FILE_SHOWN is writable by group or others (mode $perm): chmod 600 it, then run again" ;;
  esac
  local line key val n=0
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    case $line in ''|'#'*) continue ;; esac
    [[ $line =~ ^([A-Z][A-Z0-9_]*)=(.*)$ ]] || lsn_lab_die "$LSN_LAB_FILE_SHOWN line $n is not KEY=VALUE: refused"
    key=${BASH_REMATCH[1]}; val=${BASH_REMATCH[2]}
    [[ $key =~ ^([A-Z]+_)?(BUCKET|BUCKETS|PREFIX|IAMUSER|POLICY|REGION)$ ]] || lsn_lab_die "$LSN_LAB_FILE_SHOWN line $n names a variable that is not known here: refused"
    LSN_LAB_FILE[$key]=$val
  done <"$LSN_LAB_ENV_FILE"
}

# lsn_lab_want NAME [SET]: sets the shell variable NAME from, in this order, the environment (SET_NAME, then NAME) and the file (SET_NAME, then NAME).
# The value is checked; a missing or invalid value stops the script, naming the variable.
# lsn_lab_want_set NAME SET: the strict form, for the names that act on one set (PREFIX, IAMUSER, POLICY of aio, demo or gate): ONLY the qualified name
# (AIO_IAMUSER, ...) is read, never the plain one. The plain IAMUSER is the IAM user of the database backups: a set that fell back to it would attach its policy
# to that user, put a new key of it in the Secret of the set, and with --rotate delete the key that the backups use. A missing qualified name stops the script, naming it.
# REGION is shared by every script and may fall back to the plain name (lsn_lab_want).
lsn_lab_want_set() { [ -n "${2:-}" ] || lsn_lab_die "internal: lsn_lab_want_set needs a set"; _lsn_lab_want "$1" "$2" 1; }
lsn_lab_want() { _lsn_lab_want "$1" "${2:-}" 0; }
_lsn_lab_want() {
  local name=$1 set=${2:-} strict=$3 pat val="" src="" k
  pat=$(lsn_lab_pattern "$name") || lsn_lab_die "internal: no pattern for $name"
  local keys=()
  [ -z "$set" ] || keys+=("${set^^}_$name")
  [ "$strict" = 1 ] || keys+=("$name")
  for k in "${keys[@]}"; do
    if [ -n "${!k:-}" ]; then val=${!k}; src=$k; break; fi
  done
  if [ -z "$src" ]; then
    lsn_lab_file_load
    for k in "${keys[@]}"; do
      if [ -n "${LSN_LAB_FILE[$k]:-}" ]; then val=${LSN_LAB_FILE[$k]}; src=$k; break; fi
    done
  fi
  if [ -z "$src" ]; then
    [ "$strict" = 1 ] && lsn_lab_die "${set^^}_$name is not set: give it in the environment or in $LSN_LAB_FILE_SHOWN (template: s3-lab.env.template). The plain $name is never used for the set '$set': it belongs to another script"
    lsn_lab_die "$name is not set: give it in the environment or in $LSN_LAB_FILE_SHOWN (template: s3-lab.env.template; no default is kept in this repository)"
  fi
  [[ $val =~ $pat ]] || lsn_lab_die "the value of $src is not valid for $name (pattern $pat); the value is not shown"
  printf -v "$name" '%s' "$val"
}

# lsn_lab_identity: reads the AWS account id and the ARN of the caller into ACCOUNT and CALLER_ARN, prints nothing, keeps the aws error text to itself.
# Call it before lsn_lab_mask_start and give both names to it: an AccessDenied message of aws carries the ARN of the caller.
lsn_lab_identity() {
  local id
  command -v aws >/dev/null || lsn_lab_die "missing command: aws"
  id=$(aws sts get-caller-identity --query '[Account,Arn]' --output text 2>/dev/null) || lsn_lab_die "no AWS access: aws sts get-caller-identity failed, set AWS_PROFILE and log in"
  ACCOUNT=${id%%[[:space:]]*}; CALLER_ARN=${id#*[[:space:]]}
  [[ $ACCOUNT =~ ^[0-9]{12}$ ]] || lsn_lab_die "the account id that aws returned is not 12 digits (the value is not shown)"
}

# lsn_lab_mask_start NAME...: from now on the output of the script (stdout and stderr) is filtered: the value of each NAME (BUCKETS: each bucket)
# is replaced by <NAME>. The original stderr stays on fd 6 for a prompt (lsn_lab_prompt).
lsn_lab_mask_start() {
  local names=() vals=() n v i j t order
  for n in "$@"; do
    if [ "$n" = BUCKETS ]; then
      i=0; for v in ${BUCKETS:-}; do i=$((i + 1)); names+=("BUCKETS_$i"); vals+=("$v"); done
    elif [ -n "${!n:-}" ]; then names+=("$n"); vals+=("${!n}"); fi
  done
  # the longest value first: a prefix is inside the bucket names built from it
  order=$(for i in "${!vals[@]}"; do printf '%s %s\n' "${#vals[$i]}" "$i"; done | sort -rn | cut -d' ' -f2)
  j=0
  for i in $order; do j=$((j + 1)); export "LSN_MASK_NAME_$j=${names[$i]}" "LSN_MASK_VAL_$j=${vals[$i]}"; done
  export LSN_MASK_N=$j
  exec 6>&2
  exec > >(awk '
    BEGIN { n = ENVIRON["LSN_MASK_N"] + 0
            kre = "(AKIA|ASIA|ABIA|ACCA|AGPA|AIDA|AIPA|ANPA|ANVA|APKA|AROA)"; for (i = 0; i < 16; i++) kre = kre "[A-Z0-9]"
            for (i = 1; i <= n; i++) { nm[i] = ENVIRON["LSN_MASK_NAME_" i]; v[i] = ENVIRON["LSN_MASK_VAL_" i] } }
    { line = $0
      for (i = 1; i <= n; i++) {
        if (v[i] == "") continue
        out = ""
        while ((p = index(line, v[i])) > 0) { out = out substr(line, 1, p - 1) "<" nm[i] ">"; line = substr(line, p + length(v[i])) }
        line = out line
      }
      out = ""
      while (match(line, kre)) { id = substr(line, RSTART, RLENGTH); out = out substr(line, 1, RSTART - 1) "<ACCESS_KEY_ID ..." substr(id, 17) ">"; line = substr(line, RSTART + RLENGTH) }
      print out line; fflush() }') 2>&1
  LSN_MASK_PID=$!
  for t in $(seq 1 "$j"); do unset "LSN_MASK_VAL_$t"; done   # awk has its copy; nothing else needs the values in the environment
  trap 'exec >&- 2>&-; wait "$LSN_MASK_PID" 2>/dev/null || true' EXIT
}

# lsn_lab_prompt TEXT: the prompt goes to the real stderr (fd 6 once the filter runs), because a prompt has no end of line for the filter to pass on
lsn_lab_prompt() { if { true >&6; } 2>/dev/null; then printf '%s' "$1" >&6; else printf '%s' "$1" >&2; fi; }
