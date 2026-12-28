#!/usr/bin/env bash
# Install the secret-scanning git pre-commit hook and the pre-push chain (ADR-0018, ADR-0030) in the workspace repositories:
# every registered fork and every STARTX repository (lsn-startx-context, lsn-operator, lsn-socle).
# The pre-push chain is pre-push.local (if any), the guard of the protected refs (release/*, main, master, devel, tags), then the address scan.
# The hook lives in .git/hooks, so it is never committed and never reaches upstream.
#
# Usage: lsn-hooks.sh [--check] [repo ...]
#   (no repo)  every registered repository that is cloned
#   --check    only report whether the hooks are installed, executable and up to date, and whether any worktree of a clone
#              (extensions.worktreeConfig and config.worktree included) moves the hooks folder; exit 1 if not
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

# hooks_path_problem DIR: print what moves the hooks of a clone or of one of its worktrees elsewhere, one line each, nothing when all is well.
# The setting is read as git reads it for each worktree (the config of the clone, the global ones, and config.worktree when
# extensions.worktreeConfig is on), and the hooks folder that git would run is compared with the one of the clone.
hooks_path_problem() {
  local dir="$1" wt hp want got
  want="$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)/hooks"
  while read -r wt; do
    [[ -n "$wt" && -d "$wt" ]] || continue
    hp="$(git -C "$wt" config --get core.hooksPath 2>/dev/null || true)"
    got="$(git -C "$wt" rev-parse --path-format=absolute --git-path hooks 2>/dev/null || true)"
    if [[ -n "$hp" ]]; then echo "the hooks path is set for the worktree $wt"
    elif [[ "$got" != "$want" ]]; then echo "the hooks folder of the worktree $wt is not the one of the clone"
    fi
  done < <(git -C "$dir" worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p')
}

missing=0
while read -r name; do
  [[ -n "$name" ]] || continue
  dir="$(lsn_fork_dir "$name")"
  if [[ ! -d "$dir/.git" ]]; then
    lsn_warn "$name not cloned, skipped"
    continue
  fi
  problem="$(hooks_path_problem "$dir")"
  if [[ -n "$(git -C "$dir" config core.hooksPath || true)" || -n "$problem" ]]; then
    lsn_warn "$name: a hooks path is set, so .git/hooks is ignored. Unset it (in the clone and in each worktree) and run again"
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
  # every check first, then every move: a refusal must leave the repository as it was (never one hook moved, the other not)
  for h in "$hook" "$push_hook"; do
    if [[ -e "$h" ]] && ! grep -qF "$marker" "$h" && [[ -e "$h.local" ]]; then
      lsn_die "$name: both $h and $h.local exist; merge them by hand first (nothing was changed)"
    fi
  done
  for h in "$hook" "$push_hook"; do
    if [[ -e "$h" ]] && ! grep -qF "$marker" "$h"; then
      mv "$h" "$h.local"
      lsn_info "$name: existing $(basename "$h") hook kept as $(basename "$h").local"
    fi
  done

  mkdir -p "$hooks/lsn"
  install -m 0755 "$src_scanner" "$hooks/lsn/pre-commit-secrets.sh"
  install -m 0644 "$src_config" "$hooks/lsn/gitleaks.toml"
  install -m 0755 "$src_push" "$hooks/lsn/pre-push-scan.sh"
  install -m 0755 "$src_refs" "$hooks/lsn/pre-push-refs.sh"
  install -m 0755 "$src_diff" "$hooks/lsn/lsn-scan-diff.sh"
  cat >"$hook" <<'EOF'
#!/usr/bin/env bash
# lsn-secret-scan (ADR-0018): generated by lsn-startx-context/scripts/lsn-hooks.sh. Do not edit.
# A repository's own pre-commit hook goes in pre-commit.local; it runs first.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
if [[ -x "$here/pre-commit.local" ]]; then "$here/pre-commit.local" "$@"; fi
exec "$here/lsn/pre-commit-secrets.sh"
EOF
  chmod +x "$hook"
  install -m 0755 "$src_dispatch" "$push_hook"
  lsn_ok "$name: pre-commit secret scan and pre-push guard and address scan installed"
done < <(lsn_targets "$@")

exit "$missing"
