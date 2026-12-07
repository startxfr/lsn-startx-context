#!/usr/bin/env bash
# Merge a feature branch of a fork into devel (ADR-0008), and push devel to the fork.
#
# Usage: lsn-merge.sh [--no-sync] [--no-push] <fork> <type>/<slug>
#   --no-sync  do not run lsn-sync.sh first (devel is then merged as it is locally)
#   --no-push  keep the result local
#
# The feature branch must be pushed (no local-only commits), the working tree clean.
# The merge is always a merge commit (--no-ff), signed off and signed when a key is
# configured. devel is pushed only if it already exists on the fork.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
lsn_require git

sync=1; push=1; args=()
for a in "$@"; do
  case "$a" in
    --no-sync) sync=0 ;;
    --no-push) push=0 ;;
    -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
    -*) lsn_die "unknown option: $a" ;;
    *) args+=("$a") ;;
  esac
done
((${#args[@]} == 2)) || lsn_die "usage: lsn-merge.sh [--no-sync] [--no-push] <fork> <type>/<slug>"

name="$(lsn_normalize_name "${args[0]}")"
feature="${args[1]}"
lsn_require_clone "$name"
dir="$(lsn_fork_dir "$name")"
branch="$(lsn_registry_get "$name" branch)"
fork="$(lsn_registry_get "$name" fork)"
dev="$LSN_DEVEL_BRANCH"

lsn_is_reserved_branch "$feature" "$branch" && lsn_die "$feature is not a feature branch"
lsn_has_ref "$dir" "refs/heads/$feature" || lsn_die "no local branch $feature in $name"
lsn_has_ref "$dir" "refs/heads/$dev" || lsn_die "no $dev branch in $name; create it with scripts/lsn-devel.sh $name"
lsn_valid_branch_name "$feature" || lsn_warn "branch '$feature' does not follow <type>/<slug>"
lsn_is_clean "$dir" || lsn_die "working tree of $name is not clean; commit or stash first"

lsn_ensure_remotes "$name"
git -C "$dir" fetch --quiet --prune origin
lsn_has_ref "$dir" "refs/remotes/origin/$feature" \
  || lsn_die "$feature is not on the fork; push it first with scripts/lsn-push.sh $name"
n="$(git -C "$dir" rev-list --count "origin/$feature..$feature")"
((n == 0)) || lsn_die "$feature has $n commit(s) not pushed to the fork; run scripts/lsn-push.sh $name first"

if ((sync)); then
  "$LSN_CONTEXT_DIR/scripts/lsn-sync.sh" --no-push "$name"
fi

if lsn_is_ancestor "$dir" "$feature" "$dev"; then
  lsn_ok "$dev already contains $feature"
  exit 0
fi

cur="$(lsn_current_branch "$dir")"
git -C "$dir" switch --quiet "$dev"
sign="$(lsn_sign_args "$dir")"
signoff="$(lsn_signoff_args "$name")"
if ! git -C "$dir" merge --quiet --no-ff --no-edit ${signoff:+"$signoff"} ${sign:+"$sign"} "$feature"; then
  lsn_warn "merge of $feature into $dev stopped on conflicts in $dir."
  lsn_die "resolve them, then 'git merge --continue' (or 'git merge --abort'), and push with scripts/lsn-sync.sh $name"
fi
lsn_ok "merged $feature into $dev ($(git -C "$dir" rev-parse --short "$dev"))"

if ((push)); then
  if lsn_has_ref "$dir" "refs/remotes/origin/$dev" && lsn_is_own "$name"; then
    # STARTX repository (ADR-0016): main only moves through lsn-promote.sh.
    git -C "$dir" push --quiet origin "$dev:$dev"
    lsn_ok "pushed $dev to $fork"
  elif lsn_has_ref "$dir" "refs/remotes/origin/$dev"; then
    git -C "$dir" push --quiet origin "$branch:$branch" "$dev:$dev"
    lsn_ok "pushed $branch and $dev to $fork"
  else
    lsn_info "$dev is local only; publish it with: scripts/lsn-devel.sh --push $name"
  fi
fi
[[ "$cur" == "(detached)" ]] || git -C "$dir" switch --quiet "$cur"
lsn_info "delete the feature branch when no longer needed: git -C $dir branch -d $feature (and on the fork)"
if lsn_is_own "$name"; then
  lsn_info "promote devel to main when it is reviewed: scripts/lsn-promote.sh $name"
else
  lsn_info "promote devel to main before a pull request to upstream: scripts/lsn-promote.sh $name"
fi
