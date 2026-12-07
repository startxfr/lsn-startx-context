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

# The sync script is the only allowed way to push the mirror branch.
allow_main_push=0
[[ "$cmd" =~ lsn-sync\.sh ]] && allow_main_push=1

# --- git push --------------------------------------------------------------
if [[ "$cmd" =~ git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+push ]]; then
  if [[ "$cmd" =~ push[^\;\&\|]*[[:space:]]upstream([[:space:]]|$) ]]; then
    deny "pushing to the 'upstream' remote is forbidden. Push to the startxfr fork (origin) instead."
  fi
  if [[ "$cmd" =~ github\.com[:/]$UPSTREAM_ORGS_RE/ ]]; then
    deny "pushing to an upstream organisation repository is forbidden."
  fi
  if ((allow_main_push == 0)) && [[ "$cmd" =~ push[^\;\&\|]*([[:space:]]|:)(main|master)([[:space:]]|$) ]]; then
    deny "pushing main by hand is forbidden: main mirrors upstream. Use scripts/lsn-sync.sh, or work on a feature branch."
  fi
fi

# --- pull requests stay manual ---------------------------------------------
if [[ "$cmd" =~ gh[[:space:]]+pr[[:space:]]+(create|merge|review|comment|edit|close|reopen|ready) ]]; then
  deny "pull requests are opened and managed by hand for now. Give the compare URL printed by scripts/lsn-push.sh to the user."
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

# --- no commit on the mirror branch of a fork -------------------------------
if [[ "$cmd" =~ git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+commit ]] && [[ -n "$cwd" ]]; then
  dir="$cwd"
  if [[ "$cmd" =~ git[[:space:]]+-C[[:space:]]+([^[:space:]]+)[[:space:]]+commit ]]; then
    d="${BASH_REMATCH[1]}"; [[ "$d" = /* ]] && dir="$d" || dir="$cwd/$d"
  fi
  top="$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null || true)"
  if [[ -n "$top" && "$(basename "$top")" == lsn-* ]] \
     && git -C "$top" remote get-url upstream >/dev/null 2>&1; then
    br="$(git -C "$top" symbolic-ref --quiet --short HEAD 2>/dev/null || true)"
    if [[ "$br" == "main" || "$br" == "master" ]]; then
      deny "committing on $br of $(basename "$top") is forbidden: it mirrors upstream. Start a branch with scripts/lsn-branch.sh."
    fi
  fi
fi

exit 0
