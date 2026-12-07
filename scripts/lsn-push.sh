#!/usr/bin/env bash
# Commit (optional) and push the current feature branch of a fork to the startxfr fork.
#
# Usage: lsn-push.sh <fork> [-a] [-m "<gitmoji>(scope) title"] [-b "body"]
#   -a   stage all tracked and untracked changes before committing
#   -m   commit message title (upstream convention); without -m nothing is committed
#   -b   commit message body
#
# Refuses to push the main branch and anything to the upstream remote.
# Commits are made with --signoff (DCO), and signed with -S when a signing key is configured.
# Prints the GitHub compare URL so the pull request can be opened by hand.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
lsn_require git

[[ $# -ge 1 && "$1" != -* ]] || { sed -n '2,12p' "$0"; exit 0; }
name="$(lsn_normalize_name "$1")"; shift
stage_all=0; title=""; body=""
while (($#)); do
  case "$1" in
    -a) stage_all=1 ;;
    -m) shift; title="${1:-}" ;;
    -b) shift; body="${1:-}" ;;
    *) lsn_die "unknown option: $1" ;;
  esac
  shift
done

lsn_require_clone "$name"
dir="$(lsn_fork_dir "$name")"
branch="$(lsn_registry_get "$name" branch)"
upstream="$(lsn_registry_get "$name" upstream)"
fork="$(lsn_registry_get "$name" fork)"
lsn_ensure_remotes "$name"

cur="$(lsn_current_branch "$dir")"
[[ "$cur" != "(detached)" ]] || lsn_die "$name is in detached HEAD"
[[ "$cur" != "$branch" ]] || lsn_die "refusing to commit or push on $branch: it mirrors upstream. Use scripts/lsn-branch.sh first"
lsn_valid_branch_name "$cur" || lsn_warn "branch '$cur' does not follow <type>/<slug>"

if [[ -n "$title" ]]; then
  # Upstream gitlint rule: <gitmoji>(<scope>) <lowercase title>, max 80 chars.
  if ! [[ "$title" =~ ^[^[:alnum:][:space:]]+\([a-zA-Z0-9_.-]+\)\ [a-z] ]]; then
    lsn_warn "title does not look like the upstream convention '<gitmoji>(scope) lowercase title'"
  fi
  ((${#title} <= 80)) || lsn_warn "title is longer than 80 characters (${#title})"
  ((stage_all)) && git -C "$dir" add -A
  git -C "$dir" diff --cached --quiet && lsn_die "nothing staged to commit (use -a or git add)"
  sign=()
  key="$(git -C "$dir" config --get user.signingkey || true)"
  fmt="$(git -C "$dir" config --get gpg.format || echo openpgp)"
  usable=0
  if [[ -n "$key" ]]; then
    if [[ "$fmt" == "ssh" ]]; then
      [[ -f "${key/#\~/$HOME}" || "$key" == key::* || "$key" == ssh-* ]] && usable=1
    else
      gpg --batch --list-secret-keys "$key" >/dev/null 2>&1 && usable=1
    fi
  fi
  if ((usable)); then
    sign=(-S)
  elif [[ -n "$key" ]]; then
    lsn_warn "signing key '$key' is configured but not usable on this machine (no secret key): commit is signed off, not signed (upstream asks for -S)"
  else
    lsn_warn "no user.signingkey configured: commit is signed off, not signed (upstream asks for -S)"
  fi
  msg=(-m "$title"); [[ -n "$body" ]] && msg+=(-m "$body")
  git -C "$dir" commit --quiet --signoff "${sign[@]+"${sign[@]}"}" "${msg[@]}"
  lsn_ok "committed $(git -C "$dir" rev-parse --short HEAD) on $cur"
fi

# --force-with-lease: needed after a rebase on a new upstream main, safe against overwriting others' pushes.
git -C "$dir" push --quiet --force-with-lease -u origin "$cur:$cur"
lsn_ok "pushed $cur to $fork"
echo
echo "Open the pull request by hand when ready (it is never created automatically):"
echo "  inside the fork : https://github.com/$fork/compare/$branch...$cur"
echo "  towards upstream: https://github.com/$upstream/compare/$branch...${fork%%/*}:$name:$cur"
