#!/usr/bin/env bash
# Create a startxfr/lsn-<repo> fork of an upstream repository, clone it in the
# workspace, configure its remotes and register it in forks.tsv.
#
# Usage:
#   lsn-fork.sh <upstream-owner>/<repo>      fork (if needed), clone, register, and
#                                            create devel and push it; main stays the
#                                            fork's GitHub default branch (ADR-0019)
#   lsn-fork.sh --clone-only <fork>          clone an already registered fork
#   lsn-fork.sh --clone-only --all           clone every registered fork missing locally
#   (a clone also gets a local devel, from origin/devel when the fork has one)
#
# Only repositories owned by an upstream organisation (see lib.sh) are accepted.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
lsn_require git gh

clone_fork() {
  local name="$1" dir fork
  dir="$(lsn_fork_dir "$name")"
  fork="$(lsn_registry_get "$name" fork)"
  if [[ -d "$dir/.git" ]]; then
    lsn_info "$name already cloned in $dir"
  else
    lsn_info "cloning $fork into $dir (full history)"
    git clone --quiet "https://github.com/$fork.git" "$dir"
  fi
  lsn_ensure_remotes "$name"
  git -C "$dir" fetch --quiet upstream
  "$LSN_CONTEXT_DIR/scripts/lsn-devel.sh" "$name" >/dev/null
  "$LSN_CONTEXT_DIR/scripts/lsn-hooks.sh" "$name" >/dev/null
  # devel is the single local working branch (ADR-0019).
  if [[ "$(lsn_current_branch "$dir")" == "$(lsn_registry_get "$name" branch)" ]] && lsn_is_clean "$dir"; then
    git -C "$dir" switch --quiet "$LSN_DEVEL_BRANCH"
  fi
  lsn_ok "$name ready: origin=$fork, upstream=$(lsn_registry_get "$name" upstream) (push disabled), local $LSN_DEVEL_BRANCH"
}

case "${1:-}" in
  ""|-h|--help) sed -n '2,14p' "$0"; exit 0 ;;
  --clone-only)
    shift
    [[ $# -gt 0 ]] || lsn_die "--clone-only needs a fork name or --all"
    if [[ "$1" == "--all" ]]; then
      while read -r n; do clone_fork "$n"; done < <(lsn_registry_names)
    else
      for n in "$@"; do clone_fork "$(lsn_normalize_name "$n")"; done
    fi
    exit 0 ;;
esac

upstream="$1"
[[ "$upstream" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || lsn_die "expected <owner>/<repo>, got '$upstream'"
owner="${upstream%%/*}"
repo="${upstream##*/}"
lsn_is_upstream_org "$owner" || lsn_die "'$owner' is not an upstream organisation (${LSN_UPSTREAM_ORGS[*]})"

# Follow GitHub transfers (e.g. suitenumerique/messages -> suiteterritoriale/messages).
canonical="$(gh api "repos/$upstream" --jq .full_name)" || lsn_die "cannot read $upstream on GitHub"
if [[ "$canonical" != "$upstream" ]]; then
  lsn_warn "$upstream has moved to $canonical; using $canonical"
  upstream="$canonical"; owner="${upstream%%/*}"; repo="${upstream##*/}"
  lsn_is_upstream_org "$owner" || lsn_die "'$owner' is not an upstream organisation; add it to LSN_UPSTREAM_ORGS first"
fi

name="$LSN_FORK_PREFIX$repo"
fork="$LSN_FORK_OWNER/$name"
branch="$(gh api "repos/$upstream" --jq .default_branch)"

if gh api "repos/$fork" >/dev/null 2>&1; then
  parent="$(gh api "repos/$fork" --jq '.parent.full_name // ""')"
  [[ "$parent" == "$upstream" ]] || lsn_die "$fork exists but is not a fork of $upstream (parent: '${parent:-none}')"
  lsn_info "$fork already exists"
else
  lsn_info "creating fork $fork of $upstream"
  # startxfr is a user account today; --org only applies if the owner becomes an organisation.
  owner_type="$(gh api "users/$LSN_FORK_OWNER" --jq .type)"
  me="$(gh api user --jq .login)"
  if [[ "$owner_type" == "Organization" ]]; then
    gh repo fork "$upstream" --org "$LSN_FORK_OWNER" --fork-name "$name" --clone=false
  elif [[ "$me" == "$LSN_FORK_OWNER" ]]; then
    gh repo fork "$upstream" --fork-name "$name" --clone=false
  else
    lsn_die "logged in to gh as '$me', but forks must be created by '$LSN_FORK_OWNER' (gh auth switch)"
  fi
  # GitHub creates forks asynchronously.
  for _ in $(seq 1 20); do gh api "repos/$fork" >/dev/null 2>&1 && break; sleep 3; done
  gh api "repos/$fork" >/dev/null 2>&1 || lsn_die "fork $fork did not appear on GitHub"
fi

if lsn_registry_names | grep -qx "$name"; then
  lsn_info "$name already registered"
else
  printf '%s\t%s\t%s\t%s\n' "$name" "$upstream" "$fork" "$branch" >> "$LSN_REGISTRY"
  lsn_ok "registered $name in forks.tsv (commit this change in lsn-startx-context)"
fi

clone_fork "$name"
"$LSN_CONTEXT_DIR/scripts/lsn-devel.sh" --push "$name"

# Upstream workflows that publish to upstream registries or services fail on a fork, which has
# none of their secrets: disable them (a GitHub setting, the files stay identical to upstream).
# The list is in docs/workflow.md, "Upstream workflows disabled on the forks".
upstream_publish_re='/(docker-hub|release-helm-chart|crowdin_upload)\.ya?ml$'
gh workflow list -R "$fork" --all --json path,state --jq '.[] | select(.state == "active") | .path' 2>/dev/null \
  | grep -E "$upstream_publish_re" | while read -r path; do
      if gh workflow disable "${path##*/}" -R "$fork" >/dev/null 2>&1; then
        lsn_ok "disabled upstream workflow $path on $fork"
      else
        lsn_warn "could not disable $path on $fork"
      fi
    done || true
