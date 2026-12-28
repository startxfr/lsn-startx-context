#!/usr/bin/env bash
# Show the state of every registered lsn-* fork (or the ones given as arguments).
#
# Usage: lsn-status.sh [--no-fetch] [fork ...]
#   --no-fetch   do not contact GitHub, use the last fetched refs
#
# For each fork (ADR-0008): clone present, current branch, uncommitted changes,
# main vs upstream (behind = to sync, ahead = promoted STARTX work), devel vs main
# and vs the fork, and every local feature branch with its commits ahead of devel
# and push state.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
lsn_require git

fetch=1
args=()
for a in "$@"; do
  case "$a" in
    --no-fetch) fetch=0 ;;
    -h|--help) sed -n '2,11p' "$0"; exit 0 ;;
    *) args+=("$a") ;;
  esac
done

targets_out="$(lsn_targets "${args[@]+"${args[@]}"}")" || lsn_die "cannot read the list of repositories"
targets=()
[[ -z "$targets_out" ]] || mapfile -t targets <<<"$targets_out"

for name in "${targets[@]}"; do
  upstream="$(lsn_registry_get "$name" upstream)"
  branch="$(lsn_registry_get "$name" branch)"
  dir="$(lsn_fork_dir "$name")"
  echo "== $name  (upstream: ${upstream:-none, STARTX repository})"
  if [[ ! -d "$dir/.git" ]]; then
    if [[ -z "$upstream" ]]; then
      lsn_warn "  not cloned. Run: git clone https://github.com/$(lsn_registry_get "$name" fork).git $dir"
    else
      lsn_warn "  not cloned. Run: scripts/lsn-fork.sh --clone-only $name"
    fi
    continue
  fi

  lsn_ensure_remotes "$name"
  if ((fetch)); then
    if [[ -n "$upstream" ]]; then
      git -C "$dir" fetch --quiet --prune upstream || lsn_warn "  fetch upstream failed"
    fi
    git -C "$dir" fetch --quiet --prune origin || lsn_warn "  fetch origin failed"
  fi

  cur="$(lsn_current_branch "$dir")"
  dirty="$(git -C "$dir" status --porcelain | wc -l | tr -d ' ')"
  cflag=""; [[ "$cur" == "$LSN_DEVEL_BRANCH" ]] || cflag="  ${_c_ylw}(work on $LSN_DEVEL_BRANCH: git -C $dir switch $LSN_DEVEL_BRANCH, ADR-0019)${_c_off}"
  echo "  current branch : $cur   uncommitted files: $dirty$cflag"

  # counts <dir> <a> <b>: "<a-only> <b-only>"
  counts() { git -C "$1" rev-list --left-right --count "$2...$3" 2>/dev/null || echo "? ?"; }
  dev="$LSN_DEVEL_BRANCH"

  if lsn_is_own "$name"; then
    # STARTX repository without upstream (ADR-0016): main only moves by promotion.
    if lsn_has_ref "$dir" "refs/remotes/origin/$branch"; then
      read -r la ob < <(counts "$dir" "$branch" "origin/$branch")
      fstate="in sync with origin"
      [[ "$la" != 0 ]] && fstate="${_c_ylw}$la local commit(s) not on origin (main only moves by lsn-promote)${_c_off}"
      [[ "$ob" != 0 ]] && fstate="${_c_red}$ob commit(s) on origin not in local $branch (run lsn-sync)${_c_off}"
      echo "  local $branch    : $fstate"
    fi
  elif lsn_has_ref "$dir" "refs/remotes/upstream/$branch"; then
    read -r ahead behind < <(counts "$dir" "$branch" "upstream/$branch")
    state=""
    [[ "$behind" != 0 ]] && state="behind upstream by $behind (run lsn-sync)"
    [[ "$ahead" != 0 ]] && state="${state:+$state, }$ahead commit(s) not in upstream (promoted work)"
    echo "  local $branch    : ${state:-in sync with upstream}"
    if lsn_has_ref "$dir" "refs/remotes/origin/$branch"; then
      read -r la ob < <(counts "$dir" "$branch" "origin/$branch")
      fstate="in sync with local"
      [[ "$la" != 0 ]] && fstate="$la commit(s) to push"
      [[ "$ob" != 0 ]] && fstate="${_c_red}$ob commit(s) on the fork not in local $branch${_c_off}"
      echo "  fork $branch     : $fstate"
    fi
  else
    lsn_warn "  upstream/$branch unknown (fetch first)"
  fi

  if lsn_has_ref "$dir" "refs/heads/$dev"; then
    read -r da db < <(counts "$dir" "$dev" "$branch")
    dstate="+$da commit(s) to promote"
    [[ "$da" == 0 ]] && dstate="nothing to promote"
    [[ "$db" != 0 ]] && dstate="$dstate, ${_c_ylw}behind $branch by $db (run lsn-sync)${_c_off}"
    if lsn_has_ref "$dir" "refs/remotes/origin/$dev"; then
      read -r la ob < <(counts "$dir" "$dev" "origin/$dev")
      push="pushed"
      [[ "$la" != 0 ]] && push="$la to push"
      [[ "$ob" != 0 ]] && push="${_c_red}$ob on the fork not in local $dev${_c_off}"
    else
      push="local only"
    fi
    echo "  local $dev   : $dstate; $push"
  else
    echo "  local $dev   : ${_c_ylw}missing (run lsn-devel.sh $name)${_c_off}"
  fi

  base="$dev"; lsn_has_ref "$dir" "refs/heads/$dev" || base="$branch"
  mapfile -t features < <(git -C "$dir" for-each-ref --format='%(refname:short)' refs/heads \
    | grep -vx -e "$branch" -e "$dev" | grep -v '^release/' || true)
  mapfile -t releases < <(git -C "$dir" for-each-ref --format='%(refname:short)' 'refs/heads/release/*')
  for rb_name in "${releases[@]}"; do
    if lsn_has_ref "$dir" "refs/remotes/origin/$rb_name"; then
      rb_push="pushed"; [[ "$(git -C "$dir" rev-list --count "origin/$rb_name..$rb_name")" != 0 ]] && rb_push="has unpushed commits"
    else
      rb_push="local only"
    fi
    echo "  release branch: $rb_name ($rb_push; never merged or forced, pushed by lsn-push.sh with --approved)"
  done
  if ((${#features[@]} == 0)); then
    echo "  feature branches: none"
  else
    echo "  feature branches:"
    for fb_name in "${features[@]}"; do
      read -r n_ahead n_base < <(counts "$dir" "$fb_name" "$base")
      merged=""; [[ "$n_ahead" == 0 ]] && merged=" (merged into $base)"
      if lsn_has_ref "$dir" "refs/remotes/origin/$fb_name"; then
        unpushed="$(git -C "$dir" rev-list --count "origin/$fb_name..$fb_name")"
        push="pushed"; [[ "$unpushed" != 0 ]] && push="$unpushed unpushed"
      else
        push="local only"
      fi
      flag=""; lsn_valid_branch_name "$fb_name" || flag="  ${_c_ylw}(name does not follow <type>/<slug>)${_c_off}"
      printf '    %-45s +%s commits, %s behind %s, %s%s%s\n' "$fb_name" "$n_ahead" "$n_base" "$base" "$push" "$merged" "$flag"
    done
  fi
done
