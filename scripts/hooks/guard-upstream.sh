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

UPSTREAM_ORGS_RE='(suitenumerique|suiteterritoriale|gristlabs)'

deny() {
  printf 'Blocked by lsn-startx-context guard (docs/rules.md): %s\n' "$1" >&2
  exit 2
}

# A GitHub owner is case-insensitive (GristLabs/grist-core is gristlabs/grist-core), and so is an HTTP method: match without case.
ci_match() { shopt -s nocasematch; [[ "$1" =~ $2 ]]; local rc=$?; shopt -u nocasematch; return $rc; }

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

# own_direct_devel TOP: for a STARTX repository listed in repos.tsv (ADR-0016),
# print its 4th column (now "yes" for all, ADR-0019); nothing for other repositories.
LSN_CTX_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
own_direct_devel() {
  [[ -f "$LSN_CTX_DIR/repos.tsv" ]] || return 0
  awk -F'\t' -v n="$(basename "$1")" '!/^[[:space:]]*#/ && $1 == n { print $4 }' "$LSN_CTX_DIR/repos.tsv"
}
# is_managed TOP: a fork, or a STARTX repository whose main and devel are only
# moved by the lsn-* scripts.
is_managed() { is_fork "$1" || [[ -n "$(own_direct_devel "$1")" ]]; }

# --- git push --------------------------------------------------------------
if [[ "$cmd" =~ git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+push ]]; then
  if [[ "$cmd" =~ push[^\;\&\|]*[[:space:]]upstream([[:space:]]|$) ]]; then
    deny "pushing to the 'upstream' remote is forbidden. Push to the startxfr fork (origin) instead."
  fi
  if ci_match "$cmd" "github\\.com[:/]$UPSTREAM_ORGS_RE/"; then
    deny "pushing to an upstream organisation repository is forbidden."
  fi
  # Forks and the STARTX repositories of repos.tsv (ADR-0008, ADR-0016): their
  # main and devel are only pushed by the lsn-* scripts.
  # If the target repository cannot be determined, refuse to be safe.
  if ((allow_main_push == 0)) && [[ "$cmd" =~ push[^\;\&\|]*([[:space:]]|:)(main|master|devel)([[:space:]]|$) ]]; then
    top="$(target_repo push)"
    if [[ -z "$top" ]] || is_managed "$top"; then
      deny "pushing main or devel of $(basename "${top:-this repository}") by hand is forbidden. Push devel with scripts/lsn-push.sh (ADR-0019); main moves with scripts/lsn-sync.sh and lsn-promote.sh."
    fi
  fi
fi

# --- pull requests stay manual ---------------------------------------------
if [[ "$cmd" =~ gh[[:space:]]+pr[[:space:]]+(create|merge|review|comment|edit|close|reopen|ready) ]]; then
  deny "pull requests are opened and managed by hand for now. Give the user the compare URL printed by scripts/lsn-promote.sh (to upstream) or scripts/lsn-push.sh (inside the fork)."
fi

# --- any GitHub write on upstream organisations ----------------------------
if [[ "$cmd" =~ gh[[:space:]] ]] && ci_match "$cmd" "$UPSTREAM_ORGS_RE/"; then
  if [[ "$cmd" =~ gh[[:space:]]+(issue|release|repo|label|workflow|run|secret|variable|gist)[[:space:]]+(create|edit|delete|close|reopen|comment|transfer|rename|archive|unarchive|sync|run|set|enable|disable|cancel|rerun|lock|pin) ]]; then
    deny "write actions on upstream repositories are forbidden."
  fi
  if [[ "$cmd" =~ gh[[:space:]]+api ]]; then
    if ci_match "$cmd" "(-X|--method)[[:space:]=]*(POST|PUT|PATCH|DELETE)"; then
      deny "write API calls on upstream repositories are forbidden."
    fi
    # gh api sends a POST as soon as it has fields or a body, with no -X at all, unless the method is GET on purpose.
    if ! ci_match "$cmd" "(-X|--method)[[:space:]=]*GET" && [[ "$cmd" =~ (^|[[:space:]])(-[A-Za-z]*[fF][^[:space:]]*|--field|--raw-field|--input)([[:space:]=]|$) ]]; then
      deny "a gh api call with fields or --input is a POST (a write) on an upstream repository: forbidden. Add -X GET for a read with parameters."
    fi
  fi
fi
# A GraphQL mutation is a write whatever the target (the target is a node id, not a name that we can match).
# `graphql` is a token of the call, wherever the options put it (gh api --method POST graphql, gh api -H x:y graphql); `query=@file` hides the query.
if [[ "$cmd" =~ gh[[:space:]]+api[[:space:]]+([^\;\&\|]*[[:space:]])?graphql([[:space:]]|$) ]] && { ci_match "$cmd" "mutation" || [[ "$cmd" =~ query=@ || "$cmd" =~ (^|[[:space:]])--input([[:space:]=]|$) ]]; }; then
  deny "a GraphQL mutation (or a GraphQL call with --input) can write to an upstream repository: forbidden. Ask the user."
fi

# --- no commit on main of a fork or STARTX repository ---------------------
# devel is the single working branch (ADR-0019): direct commits on it are allowed.
if [[ "$cmd" =~ git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+commit ]] && [[ -n "$cwd" ]]; then
  top="$(target_repo commit)"
  if [[ -n "$top" && "$(basename "$top")" == lsn-* ]] && is_managed "$top"; then
    br="$(git -C "$top" symbolic-ref --quiet --short HEAD 2>/dev/null || true)"
    if [[ "$br" == "main" || "$br" == "master" ]]; then
      deny "committing on $br of $(basename "$top") is forbidden: work on devel (ADR-0019); main only receives devel (scripts/lsn-promote.sh) and upstream (scripts/lsn-sync.sh)."
    fi
  fi
fi

# --- no bypass of the git hooks (R10, ADR-0018) -----------------------------
# The pre-commit hook scans for secrets: do not skip, redirect or delete it.
if [[ "$cmd" =~ git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+commit ]] &&
   [[ "$cmd" =~ commit[^\;\&\|]*[[:space:]](--no-verify|-[A-Za-z]*n[A-Za-z]*)([[:space:]]|$) ]]; then
  deny "git commit --no-verify (-n) skips the secret-scanning pre-commit hook. Fix the finding instead; for a false positive use gitleaks:allow or .gitleaksignore (ADR-0018)."
fi
# git options before the sub-command (`-C dir`, `-c x=y`, `--no-pager`); the option itself, abbreviated (`--no-veri`, `--no-verif`; git refuses
# `--no-v` as ambiguous, and `--no-verbose` is another option), possibly quoted
push_re='git([[:space:]]+-[^[:space:]]+([[:space:]]+[^-[:space:]][^[:space:]]*)?)*[[:space:]]+push[^;&|]*[[:space:]]['"'"'"]?--no-veri[[:alnum:]-]*([[:space:];&|)"'"'"']|$)'
if [[ "$cmd" =~ $push_re ]]; then
  deny "a push with --no-verify skips the pre-push address and key id scan. Fix the finding instead (ADR-0018)."
fi
# an alias that hides the option (git -c alias.x='push --no-verify' x): refused when the same command holds all three
if [[ "$cmd" =~ alias\. && "$cmd" =~ push && "$cmd" =~ --no-veri ]]; then
  deny "an alias that runs a push with --no-verify skips the pre-push address and key id scan (ADR-0018)."
fi
shopt -s nocasematch                                # core.hooksPath is not case sensitive in git
if [[ "$cmd" =~ -c[[:space:]]*[\'\"]?core\.hooksPath ]] ||
   [[ "$cmd" =~ config[^\;\&\|]*core\.hooksPath[[:space:]]+[^[:space:]-] ]]; then
  deny "changing core.hooksPath disables the secret-scanning pre-commit hook (ADR-0018)."
fi
shopt -u nocasematch
# the hooks and their copies are managed by scripts/lsn-hooks.sh: no rm, mv, cp, chmod, tee, sed -i, redirection... on them
# (rm of pre-push.local is refused too, on purpose: edit your own hook through scripts/lsn-hooks.sh and its .local convention)
hooks_target='\.git/hooks/(pre-(commit|push)|lsn/)'
if [[ "$cmd" =~ (rm|mv|cp|chmod|truncate|ln|tee|install|dd|sed[[:space:]]+-[^[:space:]]*i|perl[[:space:]]+-[^[:space:]]*i)[[:space:]][^\;\&\|]*$hooks_target ]] ||
   [[ "$cmd" =~ \>\>?[[:space:]]*[^[:space:]]*$hooks_target ]]; then
  deny "the pre-commit and pre-push hooks, and their copies in .git/hooks/lsn/, are managed by scripts/lsn-hooks.sh (ADR-0018); do not edit or remove them by hand."
fi
# Known limits: a `-X GET` anywhere in a compound command (a write, then a read with -X GET, on one line) exempts the fields of the
# whole line (the check reads the line, not each command); aliases, GIT_CONFIG_* variables and a script that does the same are not seen. This guard is a safety net against
# mistakes, not a boundary against a hostile agent (the pre-push hook and the review of lsn-security are the other layers).

exit 0
