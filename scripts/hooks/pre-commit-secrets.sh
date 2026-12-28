#!/bin/bash -p
# Git pre-commit check: refuse a commit whose staged changes contain a secret (ADR-0018).
# Installed as .git/hooks/pre-commit in every workspace repository by scripts/lsn-hooks.sh.
# Can also be run by hand from inside a repository, to check what is staged.
#
# Engine: gitleaks (default rules + lsn-startx-context/.gitleaks.toml). If gitleaks is
# missing or fails, built-in patterns still block the most common secrets.
#
# False positive: add the comment `gitleaks:allow` on that line, or add the finding's
# fingerprint to .gitleaksignore at the repository root. lsn-main reviews both.
# Never bypass the check with --no-verify (rule R10).
set -uo pipefail
unset BASH_ENV ENV                            # the scanner and gitleaks that this stage starts must not source them

# Installed copy: .git/hooks/lsn/{pre-commit-secrets.sh,gitleaks.toml}, independent of the
# branch checked out in lsn-startx-context. Run from lsn-startx-context: ../../.gitleaks.toml.
# the folder of this stage comes from its own path, with no dirname and no cd (a dirname earlier on PATH or a CDPATH cannot move it)
case "${BASH_SOURCE[0]}" in */*) here="${BASH_SOURCE[0]%/*}" ;; *) here="." ;; esac
case "$here" in /*) ;; *) here="$PWD/$here" ;; esac
config="$here/gitleaks.toml"
[[ -f "$config" ]] || config="$here/../../.gitleaks.toml"
top="$(git rev-parse --show-toplevel)" || exit 1
name="$(basename "$top")"

refuse() {
  {
    printf '\n[lsn] commit refused in %s: the staged changes look like they contain a secret.\n' "$name"
    printf '[lsn] Remove it (git restore --staged <file>, then edit the file), and rotate the secret\n'
    printf '[lsn] if it was ever pushed. False positive: `gitleaks:allow` on the line, or the\n'
    printf '[lsn] fingerprint in .gitleaksignore (reviewed by lsn-main). See ADR-0018.\n'
  } >&2
  exit 1
}

# --- public IPv4 address and AWS access key id (lsn-scan-diff.sh) ---------------
# Fail closed: a missing scanner, a missing python3 or a scan that cannot run refuses the commit.
scanner="$here/lsn-scan-diff.sh"; [[ -x "$scanner" ]] || scanner="$here/../lsn-scan-diff.sh"
if [[ -x "$scanner" ]]; then
  (cd "$top" && "$scanner" --staged); rc=$?
else
  rc=2; printf '[lsn] lsn-scan-diff.sh not found next to the hook\n' >&2
fi
case $rc in
  0) ;;
  1) printf '\n[lsn] commit refused in %s: the staged changes add a public IPv4 address or an AWS access key id (file:line above, values not shown).\n[lsn] Mask it (x.x.x.x, 198.51.100.xxx). A justified address takes `lsn-allow-ip: <reason>` on its line; a key id has no bypass (ADR-0018).\n' "$name" >&2; exit 1 ;;
  *) printf '\n[lsn] commit refused in %s: the address and key id scan could not run (python3 or the scanner is missing). Fix the tool, then commit again; never --no-verify.\n' "$name" >&2; exit 1 ;;
esac

# --- gitleaks -----------------------------------------------------------------
if command -v gitleaks >/dev/null 2>&1; then
  cfg=()
  [[ -f "$config" ]] && cfg=(--config "$config")
  (cd "$top" && gitleaks git --pre-commit --staged --redact --no-banner --verbose \
    --log-level warn --exit-code 3 "${cfg[@]}" .)
  rc=$?
  case $rc in
    0) exit 0 ;;
    3) refuse ;;
    *) printf '[lsn] warning: gitleaks failed (exit %s), using the built-in patterns\n' "$rc" >&2 ;;
  esac
else
  printf '[lsn] warning: gitleaks is not installed, using the built-in patterns (install it: https://github.com/gitleaks/gitleaks)\n' >&2
fi

# --- built-in patterns (fallback) --------------------------------------------
# Fail closed: if the scan itself cannot run, the commit is refused.
cannot_scan() {
  printf '\n[lsn] commit refused in %s: the secret scan could not run (%s). Install gitleaks\n' "$name" "$1" >&2
  printf '[lsn] or fix the tool, then commit again. Never bypass with --no-verify (ADR-0018).\n' >&2
  exit 1
}
# keep RE: lines of stdin matching RE (ERE); exit status 2 if grep fails.
keep() { local rc=0; grep -E -e "$1" || rc=$?; ((rc <= 1)) || return 2; }
drop() { local rc=0; grep -E -v -e "$1" || rc=$?; ((rc <= 1)) || return 2; }

# Added lines of the staged diff, as "file:line:content".
added="$(git -C "$top" diff --cached -U0 --no-color --no-ext-diff --diff-filter=ACMR | awk '
  /^\+\+\+ / { f = substr($0, 7); next }
  /^@@/      { match($0, /\+[0-9]+/); n = substr($0, RSTART + 1, RLENGTH - 1); next }
  /^\+/      { print f ":" n ":" substr($0, 2); n++ }
')" || cannot_scan "git diff or awk failed"
[[ -n "$added" ]] || exit 0

patterns=(
  'private key|-----BEGIN ([A-Z]+ )?PRIVATE KEY-----'
  'AWS access key|(^|[^A-Z0-9])(AKIA|ASIA)[A-Z0-9]{16}([^A-Z0-9]|$)'
  'GitHub token|gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{60,}'
  'Slack token|xox[abposr]-[A-Za-z0-9-]{10,}'
  'Quay robot token|(^|[^A-Za-z0-9])[A-Z0-9]{64}([^A-Za-z0-9]|$)'
)
found=0
for p in "${patterns[@]}"; do
  label="${p%%|*}" re="${p#*|}"
  hits="$(keep "$re" <<<"$added" | drop 'gitleaks:allow')" || cannot_scan "grep failed"
  # A 64-character upper-case hex string is a digest, not a Quay token.
  if [[ "$label" == "Quay robot token" && -n "$hits" ]]; then
    hits="$(drop '(^|[^A-Za-z0-9])[A-F0-9]{64}([^A-Za-z0-9]|$)' <<<"$hits")" || cannot_scan "grep failed"
  fi
  if [[ -n "$hits" ]]; then
    found=1
    while IFS= read -r h; do
      printf '[lsn] %s: %s\n' "$label" "$(cut -d: -f1,2 <<<"$h")" >&2
    done <<<"$hits"
  fi
done
((found == 0)) || refuse
exit 0
