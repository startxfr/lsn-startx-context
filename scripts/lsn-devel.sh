#!/usr/bin/env bash
# Create the devel integration branch of forks (ADR-0008), locally and optionally on GitHub.
#
# Usage: lsn-devel.sh [--push] [--default] [fork ...]
#   (no fork)   every registered fork that is cloned
#   --push      publish devel to the startxfr fork (origin)
#   --default   make devel the default branch of the fork on GitHub (implies --push)
#
# devel is created from origin/devel when the fork already has it, otherwise from
# the local main. An existing local devel is left as it is.
# STARTX repositories without upstream (repos.tsv, ADR-0016) get a devel branch the
# same way; --default is ignored for them, because main stays their default branch.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
lsn_require git

push=0; default=0; args=()
for a in "$@"; do
  case "$a" in
    --push) push=1 ;;
    --default) default=1; push=1 ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    -*) lsn_die "unknown option: $a" ;;
    *) args+=("$a") ;;
  esac
done
((default)) && lsn_require gh

dev="$LSN_DEVEL_BRANCH"
failed=0
mapfile -t targets < <(lsn_targets "${args[@]+"${args[@]}"}")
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
    if git -C "$dir" push --quiet -u origin "$dev:$dev"; then
      lsn_ok "  pushed $dev to $fork"
    else
      lsn_warn "  push of $dev failed"; failed=1; continue
    fi
  fi
  if ((default)) && lsn_is_own "$name"; then
    lsn_info "  $name is a STARTX repository: main stays its default branch (ADR-0016)"
  elif ((default)); then
    gh repo edit "$fork" --default-branch "$dev" >/dev/null \
      && lsn_ok "  $dev is now the default branch of $fork" \
      || { lsn_warn "  could not set the default branch of $fork"; failed=1; }
  fi
done
exit "$failed"
