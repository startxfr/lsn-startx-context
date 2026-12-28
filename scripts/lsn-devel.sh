#!/usr/bin/env bash
# Create the devel integration branch of forks (ADR-0008), locally and optionally on GitHub.
#
# Usage: lsn-devel.sh [--push] [fork ...]
#   (no fork)   every registered fork that is cloned
#   --push      publish devel to the startxfr fork (origin)
#
# devel is created from origin/devel when the fork already has it, otherwise from
# the local main. An existing local devel is left as it is.
# STARTX repositories without upstream (repos.tsv, ADR-0016) get a devel branch the
# same way. main stays the GitHub default branch of every repository (ADR-0019).
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
lsn_require git

push=0; args=()
for a in "$@"; do
  case "$a" in
    --push) push=1 ;;
    --default) lsn_die "--default is withdrawn: main stays the GitHub default branch of every fork (ADR-0019)" ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    -*) lsn_die "unknown option: $a" ;;
    *) args+=("$a") ;;
  esac
done

dev="$LSN_DEVEL_BRANCH"
failed=0
targets_out="$(lsn_targets "${args[@]+"${args[@]}"}")" || lsn_die "cannot read the list of repositories"
targets=()
[[ -z "$targets_out" ]] || mapfile -t targets <<<"$targets_out"
for name in "${targets[@]}"; do
  echo "== $name"
  dir="$(lsn_fork_dir "$name")"
  [[ -d "$dir/.git" ]] || { lsn_warn "  not cloned, skipped"; failed=1; continue; }
  branch="$(lsn_registry_get "$name" branch)"
  fork="$(lsn_registry_get "$name" fork)"
  lsn_ensure_remotes "$name"
  git -C "$dir" fetch --quiet --prune origin || lsn_warn "  fetch origin failed"

  if lsn_has_ref "$dir" "refs/heads/$dev"; then
    lsn_info "  local $dev already exists ($(git -C "$dir" rev-parse --short "$dev"))"
  elif lsn_has_ref "$dir" "refs/remotes/origin/$dev"; then
    git -C "$dir" branch --quiet --track "$dev" "origin/$dev"
    lsn_ok "  created $dev from origin/$dev ($(git -C "$dir" rev-parse --short "$dev"))"
  else
    lsn_has_ref "$dir" "refs/heads/$branch" || { lsn_warn "  no local $branch to start from; run lsn-sync.sh $name"; failed=1; continue; }
    git -C "$dir" branch --quiet --no-track "$dev" "$branch"
    lsn_ok "  created $dev from local $branch ($(git -C "$dir" rev-parse --short "$dev"))"
  fi

  if ((push)); then
    pair="$(lsn_pair "$dir" "refs/heads/$dev" "$dev")"
    if LSN_PUSH_APPROVED="$pair" git -C "$dir" push --quiet --no-follow-tags -u origin "$dev:$dev"; then
      lsn_ok "  pushed $dev to $fork"
    else
      lsn_warn "  push of $dev failed"; failed=1; continue
    fi
  fi
done
exit "$failed"
