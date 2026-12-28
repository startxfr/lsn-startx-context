#!/usr/bin/env bash
# Shared helpers for the lsn-* scripts. Source it, do not run it.
# shellcheck disable=SC2034

set -euo pipefail

LSN_CONTEXT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Workspace = the directory that holds lsn-startx-context and every lsn-* clone.
LSN_WORKSPACE="${LSN_WORKSPACE:-$(dirname "$LSN_CONTEXT_DIR")}"
LSN_REGISTRY="$LSN_CONTEXT_DIR/forks.tsv"
# STARTX repositories without upstream (lsn-startx-context, lsn-operator, lsn-socle), ADR-0016.
LSN_OWN_REGISTRY="$LSN_CONTEXT_DIR/repos.tsv"
LSN_FORK_OWNER="${LSN_FORK_OWNER:-startxfr}"
LSN_FORK_PREFIX="lsn-"
# Organisations considered upstream: never written to.
LSN_UPSTREAM_ORGS=(suitenumerique suiteterritoriale gristlabs numerique-gouv)
# A release tag (vX.Y.Z, or vX.Y.Z-rc.N): numbers without leading zeros, at most nine digits each (ADR-0030, lsn-push.sh --tag).
LSN_TAG_RE='^v(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})(-rc\.(0|[1-9][0-9]{0,8}))?$'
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

# lsn_pair <dir> <full remote ref> <local rev>: the pair "<ref>=<sha>" for LSN_PUSH_APPROVED (ADR-0030) of a push of <local rev> to that remote ref.
# Use it as pair="$(lsn_pair ...)" first (a failure stops the script), then LSN_PUSH_APPROVED="$pair" git push ... on that one command: the
# variable is never exported, and it names only the ref and the commit that the push was asked to send.
lsn_pair() {
  local sha
  sha="$(git -C "$1" rev-parse --verify "$3^{commit}")" || return 1
  [[ "$sha" =~ ^[0-9a-f]{40}$ ]] || return 1
  printf '%s=%s' "$2" "$sha"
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
# lsn_is_registered <name>: a fork of forks.tsv. awk reads every row: `| grep -q` would quit at the first match and
# the producer, killed by SIGPIPE, would fail the pipeline under pipefail (a registered fork reported as missing).
lsn_is_registered() { lsn_registry_rows | awk -F'\t' -v n="$1" '$1 == n { found=1 } END { exit !found }'; }

# STARTX repositories without upstream: name<TAB>repo<TAB>branch<TAB>direct-devel
lsn_own_rows() {
  [[ -f "$LSN_OWN_REGISTRY" ]] || lsn_die "registry not found: $LSN_OWN_REGISTRY"      # a missing registry is an error, never an empty list (ADR-0030)
  awk -F'\t' '!/^[[:space:]]*#/ && NF >= 4 { print $1 "\t" $2 "\t" $3 "\t" $4 }' "$LSN_OWN_REGISTRY"
}
lsn_own_names() { lsn_own_rows | cut -f1; }
# lsn_is_own <name>: a STARTX repository without upstream (repos.tsv).
lsn_is_own() { lsn_own_rows | awk -F'\t' -v n="$1" '$1 == n { found=1 } END { exit !found }'; }

# lsn_registry_get <name> <field: upstream|fork|branch|direct_devel>
# Works for forks (forks.tsv) and STARTX repositories (repos.tsv). For the latter,
# "upstream" is empty and "fork" is the repository itself. "direct_devel" is "yes"
# when direct commits on devel are allowed: every repository since ADR-0019.
lsn_registry_get() {
  local name="$1" field="$2" col
  if lsn_is_own "$name"; then
    case "$field" in
      upstream) return 0 ;; fork) col=2 ;; branch) col=3 ;; direct_devel) col=4 ;;
      *) lsn_die "unknown registry field: $field" ;;
    esac
    lsn_own_rows | awk -F'\t' -v n="$name" -v c="$col" '$1 == n { print $c }'
    return 0
  fi
  case "$field" in
    upstream) col=2 ;; fork) col=3 ;; branch) col=4 ;;
    direct_devel) echo yes; return 0 ;;   # ADR-0019
    *) lsn_die "unknown registry field: $field" ;;
  esac
  lsn_registry_rows | awk -F'\t' -v n="$name" -v c="$col" '$1 == n { print $c; found=1 } END { exit !found }' \
    || lsn_die "'$name' is neither a registered fork ($LSN_REGISTRY) nor a STARTX repository ($LSN_OWN_REGISTRY). Use lsn-fork.sh to add a fork."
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

# Resolve the list of repositories to act on: explicit names, or every registered
# fork followed by every STARTX repository without upstream. A registry that cannot be read, or that has no row at all, is an error
# (status 1): a list without the STARTX repositories would let a check or an install skip them without a word.
lsn_targets() {
  if (($# == 0)); then
    local forks own
    forks="$(lsn_registry_names)" || return 1
    own="$(lsn_own_names)" || return 1
    [[ -n "$forks" && -n "$own" ]] || { lsn_warn "the registry of forks or of STARTX repositories has no row"; return 1; }
    printf '%s\n%s\n' "$forks" "$own"
  else
    local n; for n in "$@"; do lsn_normalize_name "$n"; echo; done
  fi
}

# Make sure origin = fork, upstream = upstream repo with pushes disabled.
# A STARTX repository without upstream only gets its origin checked.
lsn_ensure_remotes() {
  local name="$1" dir upstream fork
  dir="$(lsn_fork_dir "$name")"
  if lsn_is_own "$name"; then
    fork="$(lsn_registry_get "$name" fork)"
    if git -C "$dir" remote get-url origin >/dev/null 2>&1; then
      [[ "$(git -C "$dir" remote get-url origin)" == *"github.com"[:/]"$fork"* ]] \
        || lsn_die "$name: origin does not point to $fork. Fix it by hand before continuing."
    else
      git -C "$dir" remote add origin "https://github.com/$fork.git"
    fi
    return 0
  fi
  upstream="$(lsn_registry_get "$name" upstream)"
  fork="$(lsn_registry_get "$name" fork)"
  local origin_url="https://github.com/$fork.git"
  local upstream_url="https://github.com/$upstream.git"

  if git -C "$dir" remote get-url origin >/dev/null 2>&1; then
    local current; current="$(git -C "$dir" remote get-url origin)"
    if [[ "$current" != *"github.com"[:/]"$fork"* ]]; then
      lsn_die "$name: origin points to '$(sed -E 's#(://)[^/@]*@#\1***@#' <<<"$current")', expected $fork. Fix it by hand before continuing."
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

# Integration branch of every fork (ADR-0008): feature branches merge into it,
# it is promoted to main, and main is the source of pull requests to upstream.
LSN_DEVEL_BRANCH="devel"
# Branches of a fork that are not feature branches.
# Release branches of a STARTX repository without upstream (lsn-operator ADR-0032): release/<X>.<Y>, numbers without leading zeros,
# the same pattern as the release workflow. They hold cherry-picks for the patches of a minor, are never merged, rebased or forced.
LSN_RELEASE_BRANCH_RE='^release/(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
lsn_valid_release_branch() { [[ "$1" =~ $LSN_RELEASE_BRANCH_RE ]]; }  # <branch>
# Not a feature branch: main, devel, and every branch under release/ (a valid name or not).
lsn_is_reserved_branch() { [[ "$1" == "$2" || "$1" == "$LSN_DEVEL_BRANCH" || "$1" == release/* ]]; } # <branch> <main>

lsn_has_ref() { git -C "$1" rev-parse --verify --quiet "$2" >/dev/null; } # <dir> <ref>
lsn_is_ancestor() { git -c core.commitGraph=false -C "$1" merge-base --is-ancestor "$2" "$3"; }      # <dir> <a> <b>

# Sign-off (DCO) is an upstream requirement: forks only. STARTX repositories use
# Conventional Commits without sign-off.
lsn_signoff_args() { lsn_is_own "$1" || echo "--signoff"; } # <name>

# Conventional Commits title, used in STARTX repositories (rule R9).
lsn_valid_conventional_title() {
  [[ "$1" =~ ^(feat|fix|docs|chore|refactor|test|ci|perf|build|style|revert)(\([a-z0-9._/-]+\))?!?:\ [^[:space:]] ]]
}

# Print "-S" if a usable signing key is configured for the repository, else warn.
lsn_sign_args() {
  local dir="$1" key fmt usable=0
  key="$(git -C "$dir" config --get user.signingkey || true)"
  fmt="$(git -C "$dir" config --get gpg.format || echo openpgp)"
  if [[ -n "$key" ]]; then
    if [[ "$fmt" == "ssh" ]]; then
      [[ -f "${key/#\~/$HOME}" || "$key" == key::* || "$key" == ssh-* ]] && usable=1
    else
      gpg --batch --list-secret-keys "$key" >/dev/null 2>&1 && usable=1
    fi
  fi
  if ((usable)); then
    echo "-S"
  elif [[ -n "$key" ]]; then
    lsn_warn "signing key '$key' is configured but not usable on this machine: commit is signed off, not signed (upstream asks for -S)"
  else
    lsn_warn "no user.signingkey configured: commit is signed off, not signed (upstream asks for -S)"
  fi
}

# lsn_integrate <dir> <target-branch> <source-ref> <ff-only|merge>
# Bring <source-ref> into the local <target-branch>: fast-forward when possible;
# otherwise, in merge mode, a signed-off (and signed) merge commit. The target is
# checked out only when a real merge is needed, and the previous branch restored.
# Returns 0 when done or already up to date, 1 when refused, 2 on merge conflicts
# (the repository is then left on <target-branch> with the merge in progress).
lsn_integrate() {
  local dir="$1" target="$2" src="$3" mode="$4" cur sign
  lsn_is_ancestor "$dir" "$src" "$target" && return 0          # already contained
  cur="$(lsn_current_branch "$dir")"
  if lsn_is_ancestor "$dir" "$target" "$src"; then             # fast-forward
    if [[ "$cur" == "$target" ]]; then
      lsn_is_clean "$dir" || { lsn_warn "  $target is checked out with uncommitted changes"; return 1; }
      git -C "$dir" merge --quiet --ff-only "$src"
    else
      git -C "$dir" update-ref "refs/heads/$target" "$(git -C "$dir" rev-parse "$src^{commit}")" \
        "$(git -C "$dir" rev-parse "refs/heads/$target")"
    fi
    return 0
  fi
  [[ "$mode" == merge ]] || { lsn_warn "  $target has diverged from $src (fast-forward impossible)"; return 1; }
  lsn_is_clean "$dir" || { lsn_warn "  working tree is not clean; cannot merge $src into $target"; return 1; }
  [[ "$cur" == "$target" ]] || git -C "$dir" switch --quiet "$target"
  sign="$(lsn_sign_args "$dir")"
  if ! git -C "$dir" merge --quiet --no-ff --no-edit --signoff ${sign:+"$sign"} "$src"; then
    lsn_warn "  merge of $src into $target stopped on conflicts in $dir."
    lsn_warn "  Resolve them, then 'git merge --continue' (or 'git merge --abort')."
    return 2
  fi
  [[ "$cur" == "$target" || "$cur" == "(detached)" ]] || git -C "$dir" switch --quiet "$cur"
  return 0
}
