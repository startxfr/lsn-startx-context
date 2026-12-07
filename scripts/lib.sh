#!/usr/bin/env bash
# Shared helpers for the lsn-* scripts. Source it, do not run it.
# shellcheck disable=SC2034

set -euo pipefail

LSN_CONTEXT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Workspace = the directory that holds lsn-startx-context and every lsn-* clone.
LSN_WORKSPACE="${LSN_WORKSPACE:-$(dirname "$LSN_CONTEXT_DIR")}"
LSN_REGISTRY="$LSN_CONTEXT_DIR/forks.tsv"
LSN_FORK_OWNER="${LSN_FORK_OWNER:-startxfr}"
LSN_FORK_PREFIX="lsn-"
# Organisations considered upstream: never written to.
LSN_UPSTREAM_ORGS=(suitenumerique suiteterritoriale)
# Value used as push URL for the upstream remote, so `git push upstream` always fails.
LSN_PUSH_DISABLED="DISABLED-no-push-to-upstream"

if [[ -t 1 ]]; then
  _c_red=$'\e[31m'; _c_grn=$'\e[32m'; _c_ylw=$'\e[33m'; _c_dim=$'\e[2m'; _c_off=$'\e[0m'
else
  _c_red=""; _c_grn=""; _c_ylw=""; _c_dim=""; _c_off=""
fi

lsn_info() { printf '%s\n' "${_c_dim}[lsn]${_c_off} $*"; }
lsn_ok()   { printf '%s\n' "${_c_grn}[ok]${_c_off} $*"; }
lsn_warn() { printf '%s\n' "${_c_ylw}[warn]${_c_off} $*" >&2; }
lsn_die()  { printf '%s\n' "${_c_red}[error]${_c_off} $*" >&2; exit 1; }

lsn_require() {
  local cmd
  for cmd in "$@"; do
    command -v "$cmd" >/dev/null 2>&1 || lsn_die "missing required command: $cmd"
  done
}

lsn_is_upstream_org() {
  local org="$1" o
  for o in "${LSN_UPSTREAM_ORGS[@]}"; do [[ "$o" == "$org" ]] && return 0; done
  return 1
}

# Print registry rows as: name<TAB>upstream<TAB>fork<TAB>branch
lsn_registry_rows() {
  [[ -f "$LSN_REGISTRY" ]] || lsn_die "registry not found: $LSN_REGISTRY"
  awk -F'\t' '!/^[[:space:]]*#/ && NF >= 4 { print $1 "\t" $2 "\t" $3 "\t" $4 }' "$LSN_REGISTRY"
}

lsn_registry_names() { lsn_registry_rows | cut -f1; }

# lsn_registry_get <name> <field: upstream|fork|branch>
lsn_registry_get() {
  local name="$1" field="$2" col
  case "$field" in
    upstream) col=2 ;; fork) col=3 ;; branch) col=4 ;;
    *) lsn_die "unknown registry field: $field" ;;
  esac
  lsn_registry_rows | awk -F'\t' -v n="$name" -v c="$col" '$1 == n { print $c; found=1 } END { exit !found }' \
    || lsn_die "fork '$name' is not in the registry ($LSN_REGISTRY). Use lsn-fork.sh to add it."
}

# Accept "docs" or "lsn-docs" and return "lsn-docs".
lsn_normalize_name() {
  local n="$1"
  n="${n%/}"; n="${n##*/}"
  [[ "$n" == "$LSN_FORK_PREFIX"* ]] || n="$LSN_FORK_PREFIX$n"
  printf '%s' "$n"
}

lsn_fork_dir() { printf '%s/%s' "$LSN_WORKSPACE" "$1"; }

lsn_require_clone() {
  local dir; dir="$(lsn_fork_dir "$1")"
  [[ -d "$dir/.git" ]] || lsn_die "$1 is not cloned in $LSN_WORKSPACE. Run: scripts/lsn-fork.sh --clone-only $1"
}

# Resolve the list of forks to act on: explicit names, or every registered fork.
lsn_targets() {
  if (($# == 0)); then
    lsn_registry_names
  else
    local n; for n in "$@"; do lsn_normalize_name "$n"; echo; done
  fi
}

# Make sure origin = fork, upstream = upstream repo with pushes disabled.
lsn_ensure_remotes() {
  local name="$1" dir upstream fork
  dir="$(lsn_fork_dir "$name")"
  upstream="$(lsn_registry_get "$name" upstream)"
  fork="$(lsn_registry_get "$name" fork)"
  local origin_url="https://github.com/$fork.git"
  local upstream_url="https://github.com/$upstream.git"

  if git -C "$dir" remote get-url origin >/dev/null 2>&1; then
    local current; current="$(git -C "$dir" remote get-url origin)"
    if [[ "$current" != *"github.com"[:/]"$fork"* ]]; then
      lsn_die "$name: origin points to '$current', expected $fork. Fix it by hand before continuing."
    fi
  else
    git -C "$dir" remote add origin "$origin_url"
  fi

  if git -C "$dir" remote get-url upstream >/dev/null 2>&1; then
    git -C "$dir" remote set-url upstream "$upstream_url"
  else
    git -C "$dir" remote add upstream "$upstream_url"
  fi
  git -C "$dir" remote set-url --push upstream "$LSN_PUSH_DISABLED"
}

lsn_current_branch() { git -C "$1" symbolic-ref --quiet --short HEAD 2>/dev/null || echo "(detached)"; }

lsn_is_clean() { [[ -z "$(git -C "$1" status --porcelain --untracked-files=no)" ]]; }

# Feature branch naming rule: <type>/<kebab-case-slug>
LSN_BRANCH_TYPES="feat|fix|docs|chore|refactor|test|ci|perf|build"
lsn_valid_branch_name() { [[ "$1" =~ ^($LSN_BRANCH_TYPES)/[a-z0-9]+(-[a-z0-9]+)*$ ]]; }
