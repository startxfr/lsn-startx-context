#!/usr/bin/env bash
# Bring fork main up to date with upstream (fast-forward only) and push it to the fork.
#
# Usage: lsn-sync.sh [--no-push] [--rebase <branch>] [fork ...]
#   (no fork)          sync every registered fork
#   --no-push          update the local main only
#   --rebase <branch>  then rebase that feature branch onto the new main
#                      (needs exactly one fork and a clean working tree)
#
# The fork main is a mirror of upstream: if it holds commits that upstream
# does not have, the script stops and asks for a manual decision.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
lsn_require git

push=1
rebase_branch=""
args=()
while (($#)); do
  case "$1" in
    --no-push) push=0 ;;
    --rebase) shift; rebase_branch="${1:-}"; [[ -n "$rebase_branch" ]] || lsn_die "--rebase needs a branch name" ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    *) args+=("$1") ;;
  esac
  shift
done

mapfile -t targets < <(lsn_targets "${args[@]+"${args[@]}"}")
if [[ -n "$rebase_branch" && ${#targets[@]} -ne 1 ]]; then
  lsn_die "--rebase needs exactly one fork"
fi

failed=0
for name in "${targets[@]}"; do
  echo "== $name"
  if [[ ! -d "$(lsn_fork_dir "$name")/.git" ]]; then
    lsn_warn "  not cloned, skipped. Run: scripts/lsn-fork.sh --clone-only $name"
    failed=1; continue
  fi
  dir="$(lsn_fork_dir "$name")"
  branch="$(lsn_registry_get "$name" branch)"
  lsn_ensure_remotes "$name"

  git -C "$dir" fetch --quiet --prune upstream
  git -C "$dir" fetch --quiet --prune origin

  # The fork's main must never contain commits that upstream does not have.
  if git -C "$dir" rev-parse --verify --quiet "origin/$branch" >/dev/null \
     && ! git -C "$dir" merge-base --is-ancestor "origin/$branch" "upstream/$branch"; then
    lsn_warn "  origin/$branch has commits that are not in upstream/$branch. The fork main is no longer a mirror."
    lsn_warn "  Move those commits to a feature branch, then reset the fork main by hand. Skipped."
    failed=1; continue
  fi

  cur="$(lsn_current_branch "$dir")"
  if git -C "$dir" rev-parse --verify --quiet "refs/heads/$branch" >/dev/null; then
    if [[ "$cur" == "$branch" ]]; then
      lsn_is_clean "$dir" || { lsn_warn "  $branch is checked out with uncommitted changes. Skipped."; failed=1; continue; }
      git -C "$dir" merge --quiet --ff-only "upstream/$branch" \
        || { lsn_warn "  local $branch cannot fast-forward to upstream. Skipped."; failed=1; continue; }
    else
      # Update the branch without checking it out; refuses anything but a fast-forward.
      git -C "$dir" fetch --quiet upstream "$branch:$branch" \
        || { lsn_warn "  local $branch cannot fast-forward to upstream. Skipped."; failed=1; continue; }
    fi
  else
    git -C "$dir" branch --quiet --track "$branch" "upstream/$branch"
  fi
  lsn_ok "  local $branch = upstream/$branch ($(git -C "$dir" rev-parse --short "$branch"))"

  if ((push)); then
    git -C "$dir" push --quiet origin "$branch:$branch" \
      && lsn_ok "  pushed $branch to $(lsn_registry_get "$name" fork)" \
      || { lsn_warn "  push of $branch to the fork failed"; failed=1; }
  fi

  if [[ -n "$rebase_branch" ]]; then
    [[ "$rebase_branch" != "$branch" ]] || lsn_die "refusing to rebase $branch onto itself"
    lsn_is_clean "$dir" || lsn_die "working tree of $name is not clean; commit or stash first"
    git -C "$dir" switch --quiet "$rebase_branch"
    if git -C "$dir" rebase --quiet "$branch"; then
      lsn_ok "  rebased $rebase_branch onto $branch. Push it with: scripts/lsn-push.sh $name"
    else
      lsn_warn "  rebase stopped on conflicts in $dir. Resolve them, then 'git rebase --continue' (or '--abort')."
      exit 1
    fi
  fi
done
exit "$failed"
