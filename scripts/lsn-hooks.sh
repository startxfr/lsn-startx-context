#!/usr/bin/env bash
# Install the secret-scanning git pre-commit hook and the pre-push chain (ADR-0018, ADR-0030) in the workspace repositories:
# every registered fork and every STARTX repository (lsn-startx-context, lsn-operator, lsn-socle).
# The pre-push chain is pre-push.local (if any), the guard of the protected refs (release/*, main, master, devel, tags), then the address scan.
# The hook lives in .git/hooks, so it is never committed and never reaches upstream.
#
# Usage: lsn-hooks.sh [--check] [repo ...]
#   (no repo)  every registered repository that is cloned
#   --check    only report whether the hooks are installed, executable and up to date, and whether any worktree of a clone
#              (config.worktree included, a moved or missing worktree too) moves the hooks folder or cannot be checked; exit 1 if not
#
# The scanner and its gitleaks config are copied into .git/hooks/lsn/, so the hook does
# not depend on the branch checked out in lsn-startx-context. Run again after they change.
# An existing pre-commit hook that is not ours is kept as pre-commit.local and runs first.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
lsn_require git

[[ "${1:-}" == "-h" || "${1:-}" == "--help" ]] && { sed -n '2,14p' "$0"; exit 0; }
check=0
[[ "${1:-}" == "--check" ]] && { check=1; shift; }

marker="lsn-secret-scan (ADR-0018)"
src_scanner="$LSN_CONTEXT_DIR/scripts/hooks/pre-commit-secrets.sh"
src_config="$LSN_CONTEXT_DIR/.gitleaks.toml"
src_push="$LSN_CONTEXT_DIR/scripts/hooks/pre-push-scan.sh"
src_refs="$LSN_CONTEXT_DIR/scripts/hooks/pre-push-refs.sh"
src_dispatch="$LSN_CONTEXT_DIR/scripts/hooks/pre-push-dispatch.sh"
src_diff="$LSN_CONTEXT_DIR/scripts/lsn-scan-diff.sh"
[[ -f "$src_scanner" && -f "$src_config" && -f "$src_push" && -f "$src_refs" && -f "$src_dispatch" && -f "$src_diff" ]] ||
  lsn_die "a scanner or .gitleaks.toml is missing in $LSN_CONTEXT_DIR (is the right branch checked out?)"
command -v gitleaks >/dev/null || lsn_warn "gitleaks is not installed: the hook falls back to built-in patterns"

# up_to_date HOOKS_DIR: both stubs and every copy are installed and current.
# The pre-push stub is the file scripts/hooks/pre-push-dispatch.sh itself, so a cmp tells whether it is current; every hook and stage must be
# executable (git skips a hook that is not, with a hint only).
up_to_date() {
  [[ -f "$1/pre-commit" ]] && grep -qF "$marker" "$1/pre-commit" && [[ -x "$1/pre-commit" ]] &&
    [[ -f "$1/pre-push" ]] && grep -qF "$marker" "$1/pre-push" && [[ -x "$1/pre-push" ]] && cmp -s "$src_dispatch" "$1/pre-push" &&
    cmp -s "$src_scanner" "$1/lsn/pre-commit-secrets.sh" && [[ -x "$1/lsn/pre-commit-secrets.sh" ]] && cmp -s "$src_config" "$1/lsn/gitleaks.toml" &&
    cmp -s "$src_push" "$1/lsn/pre-push-scan.sh" && [[ -x "$1/lsn/pre-push-scan.sh" ]] &&
    cmp -s "$src_refs" "$1/lsn/pre-push-refs.sh" && [[ -x "$1/lsn/pre-push-refs.sh" ]] &&
    cmp -s "$src_diff" "$1/lsn/lsn-scan-diff.sh" && [[ -x "$1/lsn/lsn-scan-diff.sh" ]]
}

# hooks_path_problem DIR: print what moves the hooks of a clone or of one of its worktrees elsewhere, or what cannot be checked, one line each,
# nothing when all is well. Three sources are read, none of them skipped silently:
#  - the per-worktree configuration files (config.worktree of the clone and of every folder of <git-common-dir>/worktrees), read straight from
#    the folders of the clone: a worktree that was moved with mv, or whose folder is gone, is still listed there and git still runs in it;
#  - the worktrees that git lists (with -z: a path with a space or a newline in it is read whole), where the hooks folder that git would run
#    is compared with the one of the clone (the config of the clone, the global ones, includes and includeIf);
#  - a listed worktree whose folder does not exist, an unreadable configuration file and a failed listing are reported, never skipped.
hooks_path_problem() {
  local dir="$1" common listing wt hp got want rec cfg rc
  common="$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || { echo "the git directory of $dir cannot be read"; return 0; }
  want="$common/hooks"
  for cfg in "$common/config" "$common/config.worktree" "$common"/worktrees/*/config.worktree; do
    [[ -e "$cfg" ]] || continue
    [[ -r "$cfg" ]] || { echo "the configuration file $cfg cannot be read"; continue; }
    rc=0; hp="$(git config --file "$cfg" --includes --get core.hooksPath 2>/dev/null)" || rc=$?
    case $rc in
      0) [[ "$cfg" == "$common/config" ]] || echo "the hooks path is set in $cfg" ;;
      1) ;;
      *) echo "the configuration file $cfg cannot be read" ;;
    esac
    # an include or an includeIf in a repository file can set the hooks path later (an onbranch condition follows the branch): it is not a check
    rc=0; git config --file "$cfg" --no-includes --get-regexp '^include' >/dev/null 2>&1 || rc=$?
    case $rc in
      0) echo "the file $cfg has an include or includeIf: a hooks path can come from it after this check, which cannot be checked" ;;
      1) ;;
      *) echo "the configuration file $cfg cannot be read" ;;
    esac
  done
  listing="$(mktemp "${TMPDIR:-/tmp}/lsn-hooks.XXXXXX")" || { echo "no temporary file: the worktrees of $dir cannot be listed"; return 0; }
  if git -C "$dir" worktree list --porcelain -z >"$listing" 2>/dev/null; then
    while IFS= read -r -d '' rec; do
      [[ "$rec" == "worktree "* ]] || continue
      wt="${rec#worktree }"
      if [[ ! -d "$wt" ]]; then
        echo "the worktree $wt is missing or was moved: it cannot be checked (git worktree prune, or git worktree repair)"
        continue
      fi
      if [[ "$(git -C "$wt" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)" != "$common" ]]; then
        echo "the folder $wt is not that worktree (the old path of a prunable entry holds something else): it cannot be checked"
        continue
      fi
      hp="$(git -C "$wt" config --get core.hooksPath 2>/dev/null || true)"
      got="$(git -C "$wt" rev-parse --path-format=absolute --git-path hooks 2>/dev/null || true)"
      if [[ -n "$hp" ]]; then echo "the hooks path is set for the worktree $wt"
      elif [[ "$got" != "$want" ]]; then echo "the hooks folder of the worktree $wt is not the one of the clone"
      fi
    done <"$listing"
  else
    echo "the worktrees of $dir cannot be listed"
  fi
  rm -f "$listing"
}

staged=()
trap 'for f in "${staged[@]-}"; do [[ -z "$f" ]] || rm -f "$f"; done' EXIT

missing=0
targets="$(lsn_targets "$@")" || lsn_die "cannot read the list of repositories"
while read -r name; do
  [[ -n "$name" ]] || continue
  dir="$(lsn_fork_dir "$name")"
  if [[ ! -d "$dir" ]]; then
    lsn_warn "$name not cloned, skipped"
    continue
  fi
  if ! git -C "$dir" rev-parse --git-dir >/dev/null 2>&1; then
    lsn_warn "$name: $dir is not a git repository, or its configuration cannot be read (not checked)"
    missing=1
    continue
  fi
  # the folder must be the top of its own clone: a plain folder inside another repository would be written into the hooks of the parent
  if [[ "$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null || true)" != "$(cd "$dir" && pwd -P)" ]]; then
    lsn_warn "$name: $dir is not the top of a clone (it is inside another repository, or bare): not checked, nothing installed"
    missing=1
    continue
  fi
  problem="$(hooks_path_problem "$dir")"
  if [[ -n "$(git -C "$dir" config core.hooksPath || true)" || -n "$problem" ]]; then
    lsn_warn "$name: a hooks path is set, or a worktree cannot be checked, so the hooks are not sure to run. Fix it (in the clone and in each worktree) and run again"
    if [[ -n "$problem" ]]; then while read -r l; do lsn_warn "  $l"; done <<<"$problem"; fi
    missing=1
    continue
  fi
  hooks="$(git -C "$dir" rev-parse --path-format=absolute --git-path hooks)"
  hook="$hooks/pre-commit"

  if ((check)); then
    if up_to_date "$hooks"; then lsn_ok "$name: hook installed and up to date"
    else lsn_warn "$name: hook missing or outdated (run scripts/lsn-hooks.sh $name)"; missing=1; fi
    continue
  fi
  push_hook="$hooks/pre-push"
  # every check first, then every write: a refusal must leave the repository as it was (never one hook moved, the other not)
  for h in "$hook" "$push_hook"; do
    if [[ -e "$h" ]] && ! grep -qF "$marker" "$h" && [[ -e "$h.local" ]] && ! cmp -s "$h" "$h.local"; then
      lsn_die "$name: both $h and $h.local exist; merge them by hand first (nothing was changed)"
    fi
  done

  # Atomic installation: every new file is written under a temporary name in its own folder first (a failure there leaves the repository as it
  # was); then the foreign hooks are COPIED to their .local name (the foreign hook stays in place until the moment it is replaced); then the
  # stages are renamed over the old ones, and the two stubs last. There is no moment with no pre-push hook.
  mkdir -p "$hooks/lsn" || lsn_die "$name: cannot create $hooks/lsn (nothing was changed)"
  dests=() news=()
  stage_file() { # <source> <destination> <mode>
    local t="$2.new.$$"
    staged+=("$t")
    install -m "$3" "$1" "$t" || lsn_die "$name: cannot write $t (nothing was changed)"
    dests+=("$2"); news+=("$t")
  }
  stage_file "$src_scanner" "$hooks/lsn/pre-commit-secrets.sh" 0755
  stage_file "$src_config" "$hooks/lsn/gitleaks.toml" 0644
  stage_file "$src_push" "$hooks/lsn/pre-push-scan.sh" 0755
  stage_file "$src_refs" "$hooks/lsn/pre-push-refs.sh" 0755
  stage_file "$src_diff" "$hooks/lsn/lsn-scan-diff.sh" 0755
  precommit_src="$hooks/pre-commit.src.$$"; staged+=("$precommit_src")
  cat >"$precommit_src" <<'EOF' || lsn_die "$name: cannot write the pre-commit stub (nothing was changed)"
#!/bin/bash -p
# lsn-secret-scan (ADR-0018): generated by lsn-startx-context/scripts/lsn-hooks.sh. Do not edit.
# A repository's own pre-commit hook goes in pre-commit.local; it runs first. The folder comes from $0 (no dirname, no cd).
set -e
unset BASH_ENV ENV
case "$0" in */*) here="${0%/*}" ;; *) here="." ;; esac
case "$here" in /*) ;; *) here="$PWD/$here" ;; esac
if [[ -x "$here/pre-commit.local" ]]; then "$here/pre-commit.local" "$@"; fi
exec "$here/lsn/pre-commit-secrets.sh"
EOF
  stage_file "$precommit_src" "$hook" 0755
  stage_file "$src_dispatch" "$push_hook" 0755
  for h in "$hook" "$push_hook"; do
    if [[ -e "$h" ]] && ! grep -qF "$marker" "$h"; then
      # a byte-identical .local (an installation that stopped half way) is the copy already: nothing to do
      [[ -e "$h.local" ]] || cp -p "$h" "$h.local" || lsn_die "$name: cannot keep the existing $(basename "$h") hook as $(basename "$h").local (nothing was replaced)"
      lsn_info "$name: existing $(basename "$h") hook kept as $(basename "$h").local"
    fi
  done
  # the stages first (the dispatcher already in place only runs a complete set), then the stubs
  for i in "${!dests[@]}"; do
    mv -f "${news[$i]}" "${dests[$i]}" || lsn_die "$name: cannot replace ${dests[$i]}: run scripts/lsn-hooks.sh $name again"
  done
  rm -f "$precommit_src"
  lsn_ok "$name: pre-commit secret scan and pre-push guard and address scan installed"
done <<<"$targets"

exit "$missing"
