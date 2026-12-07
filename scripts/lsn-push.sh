#!/usr/bin/env bash
# Commit (optional) and push the current feature branch of a fork to the startxfr fork.
#
# Usage: lsn-push.sh <fork> [-a] [-m "<gitmoji>(scope) title"] [-b "body"] [--local]
#   -a       stage all tracked and untracked changes before committing
#   -m       commit message title (upstream convention); without -m nothing is committed
#   -b       commit message body
#   --local  commit only: a feature branch may stay local until lsn-merge.sh (R4)
#
# Refuses to commit on or push main and devel, and anything to the upstream remote.
# Commits are made with --signoff (DCO), and signed with -S when a signing key is configured.
# Prints the compare URL against devel. Merging into devel is done with lsn-merge.sh;
# pull requests to upstream start from main (lsn-promote.sh) and are opened by hand.
#
# STARTX repositories without upstream (repos.tsv, ADR-0016): Conventional Commits
# titles ("docs(adr): add x"), no sign-off; when repos.tsv allows direct commits on
# devel, devel itself can be committed on and pushed. main never.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
lsn_require git

[[ $# -ge 1 && "$1" != -* ]] || { sed -n '2,17p' "$0"; exit 0; }
name="$(lsn_normalize_name "$1")"; shift
stage_all=0; title=""; body=""; local_only=0
while (($#)); do
  case "$1" in
    -a) stage_all=1 ;;
    -m) shift; title="${1:-}" ;;
    -b) shift; body="${1:-}" ;;
    --local) local_only=1 ;;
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
own=0; lsn_is_own "$name" && own=1
on_devel=0
if [[ "$cur" == "$LSN_DEVEL_BRANCH" && "$(lsn_registry_get "$name" direct_devel)" == yes ]]; then
  on_devel=1   # direct commits on devel allowed for this STARTX repository (ADR-0016)
elif lsn_is_reserved_branch "$cur" "$branch"; then
  lsn_die "refusing to commit or push on $cur: work on a feature branch (scripts/lsn-branch.sh)"
else
  lsn_valid_branch_name "$cur" || lsn_warn "branch '$cur' does not follow <type>/<slug>"
fi

if [[ -n "$title" ]]; then
  if ((own)); then
    # Rule R9: Conventional Commits in STARTX repositories.
    lsn_valid_conventional_title "$title" \
      || lsn_warn "title does not look like Conventional Commits '<type>(scope): title'"
  elif ! [[ "$title" =~ ^[^[:alnum:][:space:]]+\([a-zA-Z0-9_.-]+\)\ [a-z] ]]; then
    # Upstream gitlint rule: <gitmoji>(<scope>) <lowercase title>, max 80 chars.
    lsn_warn "title does not look like the upstream convention '<gitmoji>(scope) lowercase title'"
  fi
  ((${#title} <= 80)) || lsn_warn "title is longer than 80 characters (${#title})"
  ((stage_all)) && git -C "$dir" add -A
  git -C "$dir" diff --cached --quiet && lsn_die "nothing staged to commit (use -a or git add)"
  sign="$(lsn_sign_args "$dir")"
  signoff="$(lsn_signoff_args "$name")"
  msg=(-m "$title"); [[ -n "$body" ]] && msg+=(-m "$body")
  git -C "$dir" commit --quiet ${signoff:+"$signoff"} ${sign:+"$sign"} "${msg[@]}"
  lsn_ok "committed $(git -C "$dir" rev-parse --short HEAD) on $cur"
fi

if ((local_only)); then
  [[ -n "$title" ]] || lsn_die "--local only commits: give a title with -m"
  ((on_devel)) && lsn_die "--local is for feature branches; devel is shared and must be pushed"
  lsn_info "kept local (R4); merge it when done: scripts/lsn-merge.sh $name $cur"
  exit 0
fi

if ((on_devel)); then
  # devel is shared: never force it.
  git -C "$dir" fetch --quiet origin
  if lsn_has_ref "$dir" "refs/remotes/origin/$cur"; then
    lsn_is_ancestor "$dir" "origin/$cur" "$cur" \
      || lsn_die "origin/$cur has commits not in local $cur; run scripts/lsn-sync.sh $name first"
  fi
  git -C "$dir" push --quiet -u origin "$cur:$cur"
  lsn_ok "pushed $cur to $fork"
  echo
  echo "Promote $cur to $branch when ready: scripts/lsn-promote.sh $name"
  echo "  https://github.com/$fork/compare/$branch...$cur"
  exit 0
fi

# --force-with-lease: needed after a rebase on a new devel, safe against overwriting others' pushes.
git -C "$dir" push --quiet --force-with-lease -u origin "$cur:$cur"
lsn_ok "pushed $cur to $fork"
echo
echo "Review the change (optional, the pull request is opened by hand):"
echo "  https://github.com/$fork/compare/$LSN_DEVEL_BRANCH...$cur"
echo "Merge it into $LSN_DEVEL_BRANCH when ready: scripts/lsn-merge.sh $name $cur"
