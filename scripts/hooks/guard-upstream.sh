#!/usr/bin/env bash
# Claude Code PreToolUse hook (matcher: Bash). Blocks commands that would break
# the STARTX contribution rules (docs/rules.md). Exit code 2 = command refused,
# the message on stderr is shown to Claude.
#
# This is a safety net, not a sandbox: the authoritative protection is the
# disabled push URL of every `upstream` remote (scripts/lib.sh).
set -uo pipefail

input="$(cat)"
cmd="$(printf '%s' "$input" | jq -r '.tool_input.command // empty' 2>/dev/null)"
cwd="$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)"
[[ -n "$cmd" ]] || exit 0

UPSTREAM_ORGS_RE='(suitenumerique|suiteterritoriale)'

deny() {
  printf 'Blocked by lsn-startx-context guard (docs/rules.md): %s\n' "$1" >&2
  exit 2
}

# A fork's main and devel (ADR-0008) are only pushed by these scripts.
allow_main_push=0
[[ "$cmd" =~ lsn-(sync|merge|promote|devel)\.sh ]] && allow_main_push=1

# target_repo SUBCOMMAND: top level of the repository a `git [-C dir] SUBCOMMAND`
# acts on, taking a leading `cd dir &&` into account. Empty if unknown.
target_repo() {
  local sub="$1" dir="$cwd" d
  if [[ "$cmd" =~ ^[[:space:]]*cd[[:space:]]+([^[:space:]\;\&\|]+) ]]; then
    d="${BASH_REMATCH[1]}"; d="${d/#\~/$HOME}"
    [[ "$d" = /* ]] && dir="$d" || dir="$dir/$d"
  fi
  if [[ "$cmd" =~ git[[:space:]]+-C[[:space:]]+([^[:space:]]+)[[:space:]]+$sub ]]; then
    d="${BASH_REMATCH[1]}"; d="${d/#\~/$HOME}"
    [[ "$d" = /* ]] && dir="$d" || dir="$dir/$d"
  fi
  [[ -n "$dir" ]] && git -C "$dir" rev-parse --show-toplevel 2>/dev/null || true
}

# is_fork TOP: the repository has an `upstream` remote, so it is a fork whose
# main and devel are managed by the lsn-* scripts.
is_fork() { git -C "$1" remote get-url upstream >/dev/null 2>&1; }

# --- git push --------------------------------------------------------------
if [[ "$cmd" =~ git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+push ]]; then
  if [[ "$cmd" =~ push[^\;\&\|]*[[:space:]]upstream([[:space:]]|$) ]]; then
    deny "pushing to the 'upstream' remote is forbidden. Push to the startxfr fork (origin) instead."
  fi
  if [[ "$cmd" =~ github\.com[:/]$UPSTREAM_ORGS_RE/ ]]; then
    deny "pushing to an upstream organisation repository is forbidden."
  fi
  # Only forks (repositories with an `upstream` remote) are concerned.
  # lsn-startx-context and lsn-operator have none: main is their work branch.
  # If the target repository cannot be determined, refuse to be safe.
  if ((allow_main_push == 0)) && [[ "$cmd" =~ push[^\;\&\|]*([[:space:]]|:)(main|master|devel)([[:space:]]|$) ]]; then
    top="$(target_repo push)"
    if [[ -z "$top" ]] || is_fork "$top"; then
      deny "pushing a fork's main or devel by hand is forbidden. Use scripts/lsn-sync.sh, lsn-merge.sh, lsn-promote.sh or lsn-devel.sh, or push a feature branch with lsn-push.sh."
    fi
  fi
fi

# --- pull requests stay manual ---------------------------------------------
if [[ "$cmd" =~ gh[[:space:]]+pr[[:space:]]+(create|merge|review|comment|edit|close|reopen|ready) ]]; then
  deny "pull requests are opened and managed by hand for now. Give the user the compare URL printed by scripts/lsn-promote.sh (to upstream) or scripts/lsn-push.sh (inside the fork)."
fi

# --- any GitHub write on upstream organisations ----------------------------
if [[ "$cmd" =~ gh[[:space:]] && "$cmd" =~ $UPSTREAM_ORGS_RE/ ]]; then
  if [[ "$cmd" =~ gh[[:space:]]+(issue|release|repo|label|workflow|run|secret|variable|gist)[[:space:]]+(create|edit|delete|close|reopen|comment|transfer|rename|archive|unarchive|sync|run|set|enable|disable|cancel|rerun|lock|pin) ]]; then
    deny "write actions on upstream repositories are forbidden."
  fi
  if [[ "$cmd" =~ gh[[:space:]]+api && "$cmd" =~ (-X|--method)[[:space:]]*(POST|PUT|PATCH|DELETE) ]]; then
    deny "write API calls on upstream repositories are forbidden."
  fi
fi

# --- no commit on main or devel of a fork ----------------------------------
if [[ "$cmd" =~ git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+commit ]] && [[ -n "$cwd" ]]; then
  top="$(target_repo commit)"
  if [[ -n "$top" && "$(basename "$top")" == lsn-* ]] && is_fork "$top"; then
    br="$(git -C "$top" symbolic-ref --quiet --short HEAD 2>/dev/null || true)"
    if [[ "$br" == "main" || "$br" == "master" || "$br" == "devel" ]]; then
      deny "committing on $br of $(basename "$top") is forbidden: work on a feature branch (scripts/lsn-branch.sh) and merge it with scripts/lsn-merge.sh."
    fi
  fi
fi

exit 0
