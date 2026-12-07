#!/usr/bin/env bash
# Show the state of every registered lsn-* fork (or the ones given as arguments).
#
# Usage: lsn-status.sh [--no-fetch] [fork ...]
#   --no-fetch   do not contact GitHub, use the last fetched refs
#
# For each fork: clone present, current branch, uncommitted changes,
# main vs upstream (behind = upstream commits to sync, ahead = must be 0),
# and every local feature branch with its commits ahead of main and push state.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
lsn_require git

fetch=1
args=()
for a in "$@"; do
  case "$a" in
    --no-fetch) fetch=0 ;;
    -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
    *) args+=("$a") ;;
  esac
done

mapfile -t targets < <(lsn_targets "${args[@]+"${args[@]}"}")

for name in "${targets[@]}"; do
  upstream="$(lsn_registry_get "$name" upstream)"
  branch="$(lsn_registry_get "$name" branch)"
  dir="$(lsn_fork_dir "$name")"
  echo "== $name  (upstream: $upstream)"
  if [[ ! -d "$dir/.git" ]]; then
    lsn_warn "  not cloned. Run: scripts/lsn-fork.sh --clone-only $name"
    continue
  fi

  lsn_ensure_remotes "$name"
  if ((fetch)); then
    git -C "$dir" fetch --quiet --prune upstream || lsn_warn "  fetch upstream failed"
    git -C "$dir" fetch --quiet --prune origin || lsn_warn "  fetch origin failed"
  fi

  cur="$(lsn_current_branch "$dir")"
  dirty="$(git -C "$dir" status --porcelain | wc -l | tr -d ' ')"
  echo "  current branch : $cur   uncommitted files: $dirty"

  if git -C "$dir" rev-parse --verify --quiet "upstream/$branch" >/dev/null; then
    read -r ahead behind < <(git -C "$dir" rev-list --left-right --count "$branch...upstream/$branch" 2>/dev/null || echo "? ?")
    state="in sync"
    [[ "$behind" != 0 ]] && state="behind upstream by $behind (run lsn-sync)"
    [[ "$ahead" != 0 ]] && state="${_c_red}DIVERGED: $ahead local commit(s) on $branch not in upstream${_c_off}"
    echo "  local $branch    : $state"
    if git -C "$dir" rev-parse --verify --quiet "origin/$branch" >/dev/null; then
      read -r fa fb < <(git -C "$dir" rev-list --left-right --count "origin/$branch...upstream/$branch")
      fstate="in sync"
      [[ "$fb" != 0 ]] && fstate="behind upstream by $fb"
      [[ "$fa" != 0 ]] && fstate="${_c_red}DIVERGED: $fa commit(s) on fork $branch not in upstream${_c_off}"
      echo "  fork $branch     : $fstate"
    fi
  else
    lsn_warn "  upstream/$branch unknown (fetch first)"
  fi

  mapfile -t features < <(git -C "$dir" for-each-ref --format='%(refname:short)' refs/heads | grep -vx "$branch" || true)
  if ((${#features[@]} == 0)); then
    echo "  feature branches: none"
  else
    echo "  feature branches:"
    for fb_name in "${features[@]}"; do
      n_ahead="$(git -C "$dir" rev-list --count "$branch..$fb_name" 2>/dev/null || echo '?')"
      n_base="$(git -C "$dir" rev-list --count "$fb_name..$branch" 2>/dev/null || echo '?')"
      if git -C "$dir" rev-parse --verify --quiet "origin/$fb_name" >/dev/null; then
        unpushed="$(git -C "$dir" rev-list --count "origin/$fb_name..$fb_name")"
        push="pushed"; [[ "$unpushed" != 0 ]] && push="$unpushed unpushed"
      else
        push="not on fork"
      fi
      flag=""; lsn_valid_branch_name "$fb_name" || flag="  ${_c_ylw}(name does not follow <type>/<slug>)${_c_off}"
      printf '    %-45s +%s commits, %s behind %s, %s%s\n' "$fb_name" "$n_ahead" "$n_base" "$branch" "$push" "$flag"
    done
  fi
done
