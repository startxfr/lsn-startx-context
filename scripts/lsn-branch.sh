#!/usr/bin/env bash
# Start a feature branch in a fork, from a devel freshly synced with upstream (ADR-0008).
# Also works for the STARTX repositories without upstream listed in repos.tsv (ADR-0016).
#
# Usage: lsn-branch.sh [--no-sync] <fork> <type>/<slug>
#   type: feat | fix | docs | chore | refactor | test | ci | perf | build
#   slug: lowercase kebab-case, e.g. feat/helm-extra-env-vars
#   --no-sync  branch from the local devel without syncing it first
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
lsn_require git

sync=1
args=()
for a in "$@"; do
  case "$a" in
    --no-sync) sync=0 ;;
    -h|--help) sed -n '2,9p' "$0"; exit 0 ;;
    *) args+=("$a") ;;
  esac
done
((${#args[@]} == 2)) || lsn_die "usage: lsn-branch.sh [--no-sync] <fork> <type>/<slug>"

name="$(lsn_normalize_name "${args[0]}")"
new_branch="${args[1]}"
lsn_require_clone "$name"
dir="$(lsn_fork_dir "$name")"
branch="$(lsn_registry_get "$name" branch)"
dev="$LSN_DEVEL_BRANCH"

lsn_valid_branch_name "$new_branch" \
  || lsn_die "invalid branch name '$new_branch'. Expected <type>/<slug> with type in ${LSN_BRANCH_TYPES//|/, } and a kebab-case slug"
git -C "$dir" rev-parse --verify --quiet "refs/heads/$new_branch" >/dev/null \
  && lsn_die "branch $new_branch already exists in $name"
lsn_is_clean "$dir" || lsn_die "working tree of $name is not clean; commit or stash first"
lsn_has_ref "$dir" "refs/heads/$dev" || lsn_die "no $dev branch in $name; create it with scripts/lsn-devel.sh $name"

if ((sync)); then
  "$LSN_CONTEXT_DIR/scripts/lsn-sync.sh" "$name"
fi

git -C "$dir" switch --quiet -c "$new_branch" "$dev"
lsn_ok "$name: on $new_branch, based on $dev ($(git -C "$dir" rev-parse --short HEAD))"
if lsn_is_own "$name"; then
  lsn_info "commit with Conventional Commits (type(scope): title): scripts/lsn-push.sh $name --local -m ..."
else
  lsn_info "commit with the upstream convention (gitmoji(scope) title): scripts/lsn-push.sh $name --local -m ..."
fi
lsn_info "the branch may stay local (drop --local to push it to the fork for sharing or backup),"
lsn_info "then merge into $dev with scripts/lsn-merge.sh $name $new_branch"
