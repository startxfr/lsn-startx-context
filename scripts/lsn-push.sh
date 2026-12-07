#!/usr/bin/env bash
# Commit (optional) and push the current feature branch of a fork to the startxfr fork.
#
# Usage: lsn-push.sh <fork> [-a] [-m "<gitmoji>(scope) title"] [-b "body"]
#   -a   stage all tracked and untracked changes before committing
#   -m   commit message title (upstream convention); without -m nothing is committed
#   -b   commit message body
#
# Refuses to commit on or push main and devel, and anything to the upstream remote.
# Commits are made with --signoff (DCO), and signed with -S when a signing key is configured.
# Prints the compare URL against devel. Merging into devel is done with lsn-merge.sh;
# pull requests to upstream start from main (lsn-promote.sh) and are opened by hand.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
lsn_require git

[[ $# -ge 1 && "$1" != -* ]] || { sed -n '2,13p' "$0"; exit 0; }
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
fork="$(lsn_registry_get "$name" fork)"
lsn_ensure_remotes "$name"

cur="$(lsn_current_branch "$dir")"
[[ "$cur" != "(detached)" ]] || lsn_die "$name is in detached HEAD"
lsn_is_reserved_branch "$cur" "$branch" \
  && lsn_die "refusing to commit or push on $cur: work on a feature branch (scripts/lsn-branch.sh)"
lsn_valid_branch_name "$cur" || lsn_warn "branch '$cur' does not follow <type>/<slug>"

if [[ -n "$title" ]]; then
  # Upstream gitlint rule: <gitmoji>(<scope>) <lowercase title>, max 80 chars.
  if ! [[ "$title" =~ ^[^[:alnum:][:space:]]+\([a-zA-Z0-9_.-]+\)\ [a-z] ]]; then
    lsn_warn "title does not look like the upstream convention '<gitmoji>(scope) lowercase title'"
  fi
  ((${#title} <= 80)) || lsn_warn "title is longer than 80 characters (${#title})"
  ((stage_all)) && git -C "$dir" add -A
  git -C "$dir" diff --cached --quiet && lsn_die "nothing staged to commit (use -a or git add)"
  sign="$(lsn_sign_args "$dir")"
  msg=(-m "$title"); [[ -n "$body" ]] && msg+=(-m "$body")
  git -C "$dir" commit --quiet --signoff ${sign:+"$sign"} "${msg[@]}"
  lsn_ok "committed $(git -C "$dir" rev-parse --short HEAD) on $cur"
fi

# --force-with-lease: needed after a rebase on a new devel, safe against overwriting others' pushes.
git -C "$dir" push --quiet --force-with-lease -u origin "$cur:$cur"
lsn_ok "pushed $cur to $fork"
echo
echo "Review the change (optional, the pull request is opened by hand):"
echo "  https://github.com/$fork/compare/$LSN_DEVEL_BRANCH...$cur"
echo "Merge it into $LSN_DEVEL_BRANCH when ready: scripts/lsn-merge.sh $name $cur"
