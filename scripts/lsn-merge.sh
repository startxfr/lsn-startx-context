#!/usr/bin/env bash
# Merge a feature branch of a fork into devel (ADR-0008), and push devel to the fork.
#
# Usage: lsn-merge.sh [--no-sync] [--no-push] [--keep] <fork> <type>/<slug>
#   --no-sync  do not run lsn-sync.sh first (devel is then merged as it is locally)
#   --no-push  keep the result local
#   --keep     keep the feature branch after the merge
#
# The feature branch may be local only (R4): only main and devel must be on the fork.
# If a copy exists on the fork, it must not hold commits missing locally. The working
# tree must be clean. The merge is always a merge commit (--no-ff), signed off and
# signed when a key is configured. devel is pushed only if it already exists on the fork.
# Then the merged feature branch is deleted locally, and on the fork once devel is pushed.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
lsn_require git

sync=1; push=1; keep=0; args=()
for a in "$@"; do
  case "$a" in
    --no-sync) sync=0 ;;
    --no-push) push=0 ;;
    --keep) keep=1 ;;
    -h|--help) sed -n '2,14p' "$0"; exit 0 ;;
    -*) lsn_die "unknown option: $a" ;;
    *) args+=("$a") ;;
  esac
done
((${#args[@]} == 2)) || lsn_die "usage: lsn-merge.sh [--no-sync] [--no-push] [--keep] <fork> <type>/<slug>"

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
on_fork=0
if lsn_has_ref "$dir" "refs/remotes/origin/$feature"; then
  on_fork=1
  n="$(git -C "$dir" rev-list --count "$feature..origin/$feature")"
  ((n == 0)) || lsn_die "the fork's $feature has $n commit(s) missing locally; bring them in first (git -C $dir pull --rebase origin $feature)"
fi

# Delete the merged feature branch: locally, and on the fork once devel is pushed.
cleanup() {
  ((keep)) && { lsn_info "kept $feature (--keep)"; return 0; }
  [[ "$(lsn_current_branch "$dir")" == "$feature" ]] && git -C "$dir" switch --quiet "$dev"
  git -C "$dir" branch --quiet -d "$feature" && lsn_ok "deleted local branch $feature"
  if ((on_fork)); then
    if ((pushed)); then
      git -C "$dir" push --quiet origin --delete "$feature" && lsn_ok "deleted $feature on $fork"
    else
      lsn_info "$feature is still on $fork; delete it once $dev is pushed: git -C $dir push origin --delete $feature"
    fi
  fi
}

if ((sync)); then
  "$LSN_CONTEXT_DIR/scripts/lsn-sync.sh" --no-push "$name"
fi

pushed=0
if lsn_is_ancestor "$dir" "$feature" "$dev"; then
  lsn_ok "$dev already contains $feature"
  lsn_is_ancestor "$dir" "$dev" "origin/$dev" 2>/dev/null && pushed=1
  cleanup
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
    pair="$(lsn_pair "$dir" "refs/heads/$dev" "$dev")"
    LSN_PUSH_APPROVED="$pair" git -C "$dir" push --quiet --no-follow-tags origin "$dev:$dev"
    lsn_ok "pushed $dev to $fork"; pushed=1
  elif lsn_has_ref "$dir" "refs/remotes/origin/$dev"; then
    pair_b="$(lsn_pair "$dir" "refs/heads/$branch" "$branch")"
    pair_d="$(lsn_pair "$dir" "refs/heads/$dev" "$dev")"
    pair="$pair_b $pair_d"
    LSN_PUSH_APPROVED="$pair" git -C "$dir" push --quiet --no-follow-tags origin "$branch:$branch" "$dev:$dev"
    lsn_ok "pushed $branch and $dev to $fork"; pushed=1
  else
    lsn_info "$dev is local only; publish it with: scripts/lsn-devel.sh --push $name"
  fi
fi
[[ "$cur" == "(detached)" || "$cur" == "$feature" ]] || git -C "$dir" switch --quiet "$cur"
cleanup
if lsn_is_own "$name"; then
  lsn_info "promote devel to main when it is reviewed: scripts/lsn-promote.sh $name"
else
  lsn_info "promote devel to main before a pull request to upstream: scripts/lsn-promote.sh $name"
fi
