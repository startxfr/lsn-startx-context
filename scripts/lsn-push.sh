#!/usr/bin/env bash
# Commit (optional) and push the current feature branch of a fork to the startxfr fork.
#
# Usage: lsn-push.sh <fork> [-a] [-m "<gitmoji>(scope) title"] [-b "body"] [--local] [-- <path>...]
#   -a       stage all tracked and untracked changes before committing
#   -- <path>...  commit only these paths (relative to the repository), staging them first;
#            what other sessions staged in a shared checkout stays staged and is not committed
#   -m       commit message title (upstream convention); without -m nothing is committed
#   -b       commit message body
#   --local  commit only: a feature branch may stay local until lsn-merge.sh (R4)
#
# Refuses to commit on or push main and devel, and anything to the upstream remote.
# Before a commit it scans the staged diff, and before a push (after a fetch of origin) every commit to push, for a
# public IPv4 address or an AWS access key id (lsn-scan-diff.sh): a finding aborts and names file:line only.
# Commits are made with --signoff (DCO), and signed with -S when a signing key is configured.
# Prints the compare URL against devel. Merging into devel is done with lsn-merge.sh;
# pull requests to upstream start from main (lsn-promote.sh) and are opened by hand.
#
# STARTX repositories without upstream (repos.tsv, ADR-0016): Conventional Commits
# titles ("docs(adr): add x"), no sign-off; when repos.tsv allows direct commits on
# devel, devel itself can be committed on and pushed. main never.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
lsn_require git

[[ $# -ge 1 && "$1" != -* ]] || { sed -n '2,21p' "$0"; exit 0; }
name="$(lsn_normalize_name "$1")"; shift
stage_all=0; title=""; body=""; local_only=0; paths=()
while (($#)); do
  case "$1" in
    --) shift; paths=("$@"); break ;;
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

# scan_or_die <what> <scanner arguments>: lsn-scan-diff.sh in the repository; exit 1 = a finding, 2 = the scan could not run.
scan_bin="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lsn-scan-diff.sh"
scan_or_die() {
  local what="$1" rc=0; shift
  (cd "$dir" && "$scan_bin" "$@") || rc=$?
  case $rc in
    0) ;;
    1) lsn_die "refusing: $what adds a public IPv4 address or an AWS access key id (file:line above, values not shown)" ;;
    *) lsn_die "refusing: the scan of $what could not run (lsn-scan-diff.sh); nothing is committed or pushed" ;;
  esac
}
cur="$(lsn_current_branch "$dir")"
[[ "$cur" != "(detached)" ]] || lsn_die "$name is in detached HEAD"
own=0; lsn_is_own "$name" && own=1
on_devel=0
if [[ "$cur" == "$LSN_DEVEL_BRANCH" && "$(lsn_registry_get "$name" direct_devel)" == yes ]]; then
  on_devel=1   # devel is the single working branch (ADR-0019)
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
  sign="$(lsn_sign_args "$dir")"
  signoff="$(lsn_signoff_args "$name")"
  msg=(-m "$title"); [[ -n "$body" ]] && msg+=(-m "$body")
  if ((${#paths[@]})); then
    ((stage_all)) && lsn_die "-a and -- <path>... exclude each other"
    git -C "$dir" add -A -- "${paths[@]}"
    git -C "$dir" diff --cached --quiet -- "${paths[@]}" && lsn_die "nothing to commit in: ${paths[*]}"
    scan_or_die "the staged diff" --staged -- "${paths[@]}"
    git -C "$dir" commit --quiet ${signoff:+"$signoff"} ${sign:+"$sign"} "${msg[@]}" -- "${paths[@]}"
  else
    ((stage_all)) && git -C "$dir" add -A
    git -C "$dir" diff --cached --quiet && lsn_die "nothing staged to commit (use -a or git add)"
    scan_or_die "the staged diff" --staged
    git -C "$dir" commit --quiet ${signoff:+"$signoff"} ${sign:+"$sign"} "${msg[@]}"
  fi
  lsn_ok "committed $(git -C "$dir" rev-parse --short HEAD) on $cur"
fi

if ((local_only)); then
  [[ -n "$title" ]] || lsn_die "--local only commits: give a title with -m"
  if ((on_devel)); then
    lsn_info "kept local; push $cur when reviewed: scripts/lsn-push.sh $name"
  else
    lsn_info "kept local (R4); merge it when done: scripts/lsn-merge.sh $name $cur"
  fi
  exit 0
fi

# Fetch first (what is on origin may have moved), then read the commits that the push would send.
git -C "$dir" fetch --quiet origin
# The commit is resolved ONCE: what is scanned is what is pushed, even if another session commits on the branch in between.
sha="$(git -C "$dir" rev-parse --verify "refs/heads/$cur^{commit}")" || lsn_die "cannot resolve $cur"
if ((on_devel)); then
  # devel is shared: never force it.
  if lsn_has_ref "$dir" "refs/remotes/origin/$cur"; then
    lsn_is_ancestor "$dir" "origin/$cur" "$sha" \
      || lsn_die "origin/$cur has commits not in local $cur; run scripts/lsn-sync.sh $name first"
  fi
  scan_or_die "the commits to push" --range "$sha" --not --remotes=origin --remotes=upstream
  git -C "$dir" push --quiet origin "$sha:refs/heads/$cur"
  git -C "$dir" branch --set-upstream-to="origin/$cur" "$cur" >/dev/null 2>&1 || true
  lsn_ok "pushed $cur to $fork"
  echo
  echo "Promote $cur to $branch when ready: scripts/lsn-promote.sh $name"
  echo "  https://github.com/$fork/compare/$branch...$cur"
  exit 0
fi

scan_or_die "the commits to push" --range "$sha" --not --remotes=origin --remotes=upstream
# --force-with-lease: needed after a rebase on a new devel, safe against overwriting others' pushes.
git -C "$dir" push --quiet --force-with-lease origin "$sha:refs/heads/$cur"
git -C "$dir" branch --set-upstream-to="origin/$cur" "$cur" >/dev/null 2>&1 || true
lsn_ok "pushed $cur to $fork"
echo
echo "Review the change (optional, the pull request is opened by hand):"
echo "  https://github.com/$fork/compare/$LSN_DEVEL_BRANCH...$cur"
echo "Merge it into $LSN_DEVEL_BRANCH when ready: scripts/lsn-merge.sh $name $cur"
