#!/usr/bin/env bash
# Bring the fork's main and devel up to date with upstream and push them to the fork.
#
# Usage: lsn-sync.sh [--no-push] [--rebase <branch>] [fork ...]
#   (no fork)          sync every registered fork
#   --no-push          update the local branches only
#   --rebase <branch>  then rebase that feature branch onto the new devel
#                      (needs exactly one fork and a clean working tree)
#
# For each fork (ADR-0008):
#   1. main  <- origin/main   fast-forward only (someone else may have pushed it)
#   2. main  <- upstream/main fast-forward, or a signed merge commit when main
#                             carries promoted STARTX work
#   3. devel <- origin/devel  fast-forward only
#   4. devel <- main          fast-forward, or a signed merge commit
# then pushes main, and devel when it already exists on the fork.
#
# STARTX repositories without upstream (repos.tsv, ADR-0016) skip step 2, and only
# devel is pushed: their main moves only through lsn-promote.sh.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
lsn_require git

push=1
rebase_branch=""
args=()
while (($#)); do
  case "$1" in
    --no-push) push=0 ;;
    --rebase) shift; rebase_branch="${1:-}"; [[ -n "$rebase_branch" ]] || lsn_die "--rebase needs a branch name" ;;
    -h|--help) sed -n '2,19p' "$0"; exit 0 ;;
    -*) lsn_die "unknown option: $1" ;;
    *) args+=("$1") ;;
  esac
  shift
done

targets_out="$(lsn_targets "${args[@]+"${args[@]}"}")" || lsn_die "cannot read the list of repositories"
targets=()
[[ -z "$targets_out" ]] || mapfile -t targets <<<"$targets_out"
if [[ -n "$rebase_branch" && ${#targets[@]} -ne 1 ]]; then
  lsn_die "--rebase needs exactly one fork"
fi
dev="$LSN_DEVEL_BRANCH"

# step <dir> <target> <source> <mode> <label>: integrate and report; exits on conflicts.
step() {
  local before after rc=0
  before="$(git -C "$1" rev-parse --short "$2")"
  lsn_integrate "$1" "$2" "$3" "$4" || rc=$?
  ((rc == 2)) && exit 1
  ((rc == 0)) || return 1
  after="$(git -C "$1" rev-parse --short "$2")"
  if [[ "$before" == "$after" ]]; then
    lsn_ok "  $2 already contains $5"
  elif [[ "$(git -C "$1" rev-parse "$2")" == "$(git -C "$1" rev-parse "$3^{commit}")" ]]; then
    lsn_ok "  $2 fast-forwarded to $5 ($before..$after)"
  else
    lsn_ok "  $2 merged $5 ($after)"
  fi
}

failed=0
for name in "${targets[@]}"; do
  echo "== $name"
  if [[ ! -d "$(lsn_fork_dir "$name")/.git" ]]; then
    lsn_warn "  not cloned, skipped. Run: scripts/lsn-fork.sh --clone-only $name"
    failed=1; continue
  fi
  dir="$(lsn_fork_dir "$name")"
  branch="$(lsn_registry_get "$name" branch)"
  fork="$(lsn_registry_get "$name" fork)"
  lsn_ensure_remotes "$name"
  own=0; lsn_is_own "$name" && own=1

  ((own)) || git -C "$dir" fetch --quiet --prune upstream
  git -C "$dir" fetch --quiet --prune origin

  # --- main ---------------------------------------------------------------
  if ! lsn_has_ref "$dir" "refs/heads/$branch"; then
    start="upstream/$branch"; lsn_has_ref "$dir" "refs/remotes/origin/$branch" && start="origin/$branch"
    git -C "$dir" branch --quiet --no-track "$branch" "$start"
  fi
  if lsn_has_ref "$dir" "refs/remotes/origin/$branch"; then
    step "$dir" "$branch" "origin/$branch" ff-only "origin/$branch" \
      || { lsn_warn "  local $branch and origin/$branch have diverged: a person must decide. Skipped."; failed=1; continue; }
  fi
  if ((!own)); then
    step "$dir" "$branch" "upstream/$branch" merge "upstream/$branch" || { failed=1; continue; }
  fi

  # --- devel --------------------------------------------------------------
  has_dev=0
  if lsn_has_ref "$dir" "refs/heads/$dev"; then
    has_dev=1
    if lsn_has_ref "$dir" "refs/remotes/origin/$dev"; then
      step "$dir" "$dev" "origin/$dev" ff-only "origin/$dev" \
        || { lsn_warn "  local $dev and origin/$dev have diverged: a person must decide. Skipped."; failed=1; continue; }
    fi
    step "$dir" "$dev" "$branch" merge "$branch" || { failed=1; continue; }
  else
    lsn_warn "  no local $dev branch. Create it with: scripts/lsn-devel.sh $name"
  fi

  # --- push ---------------------------------------------------------------
  if ((push)) && ((!own)); then
    pair="$(lsn_pair "$dir" "refs/heads/$branch" "$branch")"
    LSN_PUSH_APPROVED="$pair" git -C "$dir" push --quiet --no-follow-tags origin "$branch:$branch" \
      && lsn_ok "  pushed $branch to $fork" \
      || { lsn_warn "  push of $branch to the fork failed"; failed=1; }
  fi
  if ((push)); then
    if ((has_dev)); then
      if lsn_has_ref "$dir" "refs/remotes/origin/$dev"; then
        pair="$(lsn_pair "$dir" "refs/heads/$dev" "$dev")"
        LSN_PUSH_APPROVED="$pair" git -C "$dir" push --quiet --no-follow-tags origin "$dev:$dev" \
          && lsn_ok "  pushed $dev to $fork" \
          || { lsn_warn "  push of $dev to the fork failed"; failed=1; }
      else
        lsn_info "  $dev is local only; publish it with: scripts/lsn-devel.sh --push $name"
      fi
    fi
  fi

  # --- rebase a feature branch ---------------------------------------------
  if [[ -n "$rebase_branch" ]]; then
    lsn_is_reserved_branch "$rebase_branch" "$branch" && lsn_die "refusing to rebase $rebase_branch: only feature branches are rebased"
    ((has_dev)) || lsn_die "no $dev branch to rebase onto; run scripts/lsn-devel.sh $name"
    lsn_is_clean "$dir" || lsn_die "working tree of $name is not clean; commit or stash first"
    git -C "$dir" switch --quiet "$rebase_branch"
    # Rewritten commits keep their signature only if the rebase signs them again.
    sign="$(lsn_sign_args "$dir")"
    if git -C "$dir" rebase --quiet ${sign:+--gpg-sign} "$dev"; then
      lsn_ok "  rebased $rebase_branch onto $dev. Push it with: scripts/lsn-push.sh $name"
    else
      lsn_warn "  rebase stopped on conflicts in $dir. Resolve them, then 'git rebase --continue' (or '--abort')."
      lsn_warn "  Then check the signatures ('git log --format=\"%h %G? %s\" $dev..'): re-sign an unsigned commit with 'git commit --amend --no-edit -S'."
      exit 1
    fi
  fi
done
exit "$failed"
