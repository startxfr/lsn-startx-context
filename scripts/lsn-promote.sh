#!/usr/bin/env bash
# Promote devel to main in a fork (fast-forward only, ADR-0008), push main, and
# print the compare URL of the pull request main -> upstream (opened by hand).
#
# Usage: lsn-promote.sh [--no-sync] [--no-push] <fork>
#   --no-sync  do not run lsn-sync.sh first
#   --no-push  keep the result local
#
# Refuses unless devel contains main and the latest upstream main, so that main
# only ever moves forward and the pull request is up to date with upstream.
#
# STARTX repositories without upstream (repos.tsv, ADR-0016): same fast-forward of
# main to devel and push, with no upstream check and no pull request URL.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
lsn_require git

sync=1; push=1; args=()
for a in "$@"; do
  case "$a" in
    --no-sync) sync=0 ;;
    --no-push) push=0 ;;
    -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
    -*) lsn_die "unknown option: $a" ;;
    *) args+=("$a") ;;
  esac
done
((${#args[@]} == 1)) || lsn_die "usage: lsn-promote.sh [--no-sync] [--no-push] <fork>"

name="$(lsn_normalize_name "${args[0]}")"
lsn_require_clone "$name"
dir="$(lsn_fork_dir "$name")"
branch="$(lsn_registry_get "$name" branch)"
upstream="$(lsn_registry_get "$name" upstream)"
fork="$(lsn_registry_get "$name" fork)"
dev="$LSN_DEVEL_BRANCH"
own=0; lsn_is_own "$name" && own=1

lsn_has_ref "$dir" "refs/heads/$dev" || lsn_die "no $dev branch in $name; create it with scripts/lsn-devel.sh $name"
if ((sync)); then
  "$LSN_CONTEXT_DIR/scripts/lsn-sync.sh" --no-push "$name"
else
  lsn_ensure_remotes "$name"
  ((own)) || git -C "$dir" fetch --quiet --prune upstream
  git -C "$dir" fetch --quiet --prune origin
fi

lsn_is_ancestor "$dir" "$branch" "$dev" \
  || lsn_die "$dev does not contain $branch; run scripts/lsn-sync.sh $name first"
if ((!own)); then
  lsn_is_ancestor "$dir" "upstream/$branch" "$dev" \
    || lsn_die "$dev does not contain the latest upstream/$branch; run scripts/lsn-sync.sh $name first"
fi
if ((own)) && lsn_has_ref "$dir" "refs/remotes/origin/$dev"; then
  # A STARTX repository's main must only contain what is already published on devel.
  lsn_is_ancestor "$dir" "$dev" "origin/$dev" \
    || lsn_die "local $dev has commits not on the fork; push $dev first (lsn-merge.sh, lsn-push.sh or lsn-sync.sh)"
fi

if lsn_is_ancestor "$dir" "$dev" "$branch"; then
  lsn_ok "$branch already contains $dev"
else
  lsn_integrate "$dir" "$branch" "$dev" ff-only || lsn_die "could not fast-forward $branch to $dev"
  lsn_ok "$branch fast-forwarded to $dev ($(git -C "$dir" rev-parse --short "$branch"))"
fi

if ((push)); then
  pair="$(lsn_pair "$dir" "refs/heads/$branch" "$branch")"
  LSN_PUSH_APPROVED="$pair" git -C "$dir" push --quiet --no-follow-tags origin "$branch:$branch"
  lsn_ok "pushed $branch to $fork"
fi

((own)) && exit 0

n="$(git -C "$dir" rev-list --count --no-merges "upstream/$branch..$branch")"
echo
echo "$branch is $n commit(s) (merges excluded) ahead of upstream/$branch."
echo "A pull request to upstream needs a team decision (WP or ADR, rule R6) and is opened by hand:"
echo "  https://github.com/$upstream/compare/$branch...${fork%%/*}:$name:$branch"
