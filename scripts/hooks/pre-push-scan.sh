#!/bin/bash -p
# Git pre-push check: refuse a push whose commits add a public IPv4 address or an AWS access key id (ADR-0018).
# Installed as .git/hooks/pre-push in every workspace repository by scripts/lsn-hooks.sh, so a push by hand is
# covered like lsn-push.sh. It reads every commit that no remote has yet (`<sha> --not --remotes=origin --remotes=upstream`:
# what the fork and the upstream remote already hold, such as the upstream history of a fork, is not read), not the net diff.
# An annotated tag that is pushed has its own message read (also when its commit is on a remote already: the normal release
# case), and nested tags are followed.
# Fail closed: a missing scanner or python3, or a scan that cannot run, refuses the push. Deleting a ref is not scanned.
# Never bypass it with --no-verify (rule R10). Output names file:line, never the value.
set -uo pipefail
unset BASH_ENV ENV                            # the scanner that this stage starts (env bash, no -p) must not source them
# the folder of this stage comes from its own path, with no dirname and no cd (a dirname earlier on PATH or a CDPATH cannot move it)
case "${BASH_SOURCE[0]}" in */*) here="${BASH_SOURCE[0]%/*}" ;; *) here="." ;; esac
case "$here" in /*) ;; *) here="$PWD/$here" ;; esac
scanner="$here/lsn-scan-diff.sh"; [[ -x "$scanner" ]] || scanner="$here/../lsn-scan-diff.sh"
top="$(git rev-parse --show-toplevel 2>/dev/null || git rev-parse --absolute-git-dir)" || exit 1
name="$(basename "$top")"

refuse() { printf '\n[lsn] push refused in %s: %s\n' "$name" "$1" >&2; exit 1; }
# check_rc <exit status of the scanner> <what was scanned>
check_rc() {
  case $1 in
    0) ;;
    1) refuse "$2 add a public IPv4 address or an AWS access key id (file:line above, values not shown). Rewrite the unpushed commits or tag (they are local); a justified address takes lsn-allow-ip: <reason> (ADR-0018)." ;;
    *) refuse "the address and key id scan could not run (python3 or the scanner is missing)" ;;
  esac
}
[[ -x "$scanner" ]] || refuse "lsn-scan-diff.sh was not found next to the hook; run scripts/lsn-hooks.sh"
while read -r local_ref local_sha _ _; do
  [[ -n "${local_sha:-}" ]] || continue
  [[ "$local_sha" =~ ^0+$ ]] && continue            # a deletion
  # an annotated tag: read its message, then the one of the tag it points to, and so on
  obj="$local_sha"; depth=0
  while [[ "$(git cat-file -t "$obj" 2>/dev/null)" == tag ]] && ((depth < 20)); do
    git cat-file tag "$obj" 2>/dev/null | (cd "$top" && "$scanner" --text-stdin "tag ${local_ref#refs/tags/}"); rc=${PIPESTATUS[1]}
    check_rc "$rc" "the message of the tag ${local_ref#refs/tags/}"
    obj="$(git cat-file tag "$obj" 2>/dev/null | sed -n 's/^object //p' | head -n 1)"
    depth=$((depth + 1))
  done
  # a chain that is deeper than the loop goes: the messages beyond it are not read, so the push is refused (fail closed)
  [[ "$(git cat-file -t "$obj" 2>/dev/null)" != tag ]] || refuse "the tag ${local_ref#refs/tags/} is nested more than 20 levels deep: its inner messages were not read"
  # only the remotes of ours exempt a commit: origin (the fork) and upstream (the upstream repository of a fork)
  (cd "$top" && "$scanner" --range "$local_sha" --not --remotes=origin --remotes=upstream); rc=$?
  check_rc "$rc" "the commits of $local_ref"
done
exit 0
