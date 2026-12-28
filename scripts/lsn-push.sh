#!/usr/bin/env bash
# Commit (optional) and push the current feature branch of a fork to the startxfr fork.
#
# Usage: lsn-push.sh <fork> [-a] [-m "<gitmoji>(scope) title"] [-b "body"] [--local] [--approved <sha>] [--tag <name>] [-- <path>...]
#   -a       stage all tracked and untracked changes before committing
#   -- <path>...  commit only these paths (relative to the repository), staging them first;
#            what other sessions staged in a shared checkout stays staged and is not committed
#   -m       commit message title (upstream convention); without -m nothing is committed
#   -b       commit message body
#   --local  commit only: a feature branch may stay local until lsn-merge.sh (R4)
#   --approved <sha>  on a release branch release/<X>.<Y> only (lsn-operator ADR-0032): the full hash (40 hex digits) that was
#            reviewed and approved; that commit, and no other, is pushed, as a fast-forward, never forced. The branch is created on
#            origin only at a commit that is on origin/<main> and contains the last tag v<X>.<Y>.*
#   --tag <name> --approved <commit>   (STARTX repositories only, ADR-0030) create the signed annotated tag <name> (vX.Y.Z) at the approved
#            commit, which must be on origin/<main> or on origin/release/<X>.<Y>, check its signature against the allowed signers file of the
#            git configuration, and push it. A tag that origin already has is never touched. It takes no other option. The user's go for a
#            release tag is the caller's job: this mode only pushes what it was asked to.
#
# A push of a protected ref (devel, main, release/*, a tag) sets LSN_PUSH_APPROVED to the pair "<ref>=<sha>" of what it pushes, on that one git
# command and never exported: the pre-push guard of ADR-0030 refuses a protected ref that has no such pair.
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
# The history and the configuration are read as the push will send them (ADR-0030): no replace refs, no graft file, nothing of the -c,
# --config-env, GIT_CONFIG or GIT_CONFIG_* of the caller. This is before every check of the script (the ancestor checks included).
export GIT_NO_REPLACE_OBJECTS=1 GIT_GRAFT_FILE=/dev/null
unset GIT_CONFIG GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT
# GIT_CONFIG_GLOBAL, GIT_CONFIG_SYSTEM, HOME and XDG_CONFIG_HOME are not unset: they still choose the global and system files (a written
# limit of ADR-0030). git 2.47 prints a hint about GIT_GRAFT_FILE=/dev/null on every command: it is switched off for this run.
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=advice.graftFileDeprecated GIT_CONFIG_VALUE_0=false

[[ $# -ge 1 && "$1" != -* ]] || { sed -n '2,24p' "$0"; exit 0; }
name="$(lsn_normalize_name "$1")"; shift
stage_all=0; title=""; body=""; local_only=0; approved=""; tag=""; paths=()
while (($#)); do
  case "$1" in
    --) shift; paths=("$@"); break ;;
    -a) stage_all=1 ;;
    -m) shift; title="${1:-}" ;;
    -b) shift; body="${1:-}" ;;
    --local) local_only=1 ;;
    --approved) shift; approved="${1:-}" ;;
    --tag) shift; tag="${1:-}" ;;
    *) lsn_die "unknown option: $1" ;;
  esac
  shift
done

lsn_require_clone "$name"
dir="$(lsn_fork_dir "$name")"
branch="$(lsn_registry_get "$name" branch)"
fork="$(lsn_registry_get "$name" fork)"
lsn_ensure_remotes "$name"

# ---- --tag: a release tag, made and pushed here (ADR-0030) -------------------------------------------------------------------------------
if [[ -n "$tag" ]]; then
  lsn_is_own "$name" || lsn_die "refusing: release tags are made only in STARTX repositories without upstream"
  ((! stage_all)) && ((! local_only)) && [[ -z "$title$body" && ${#paths[@]} -eq 0 ]] || lsn_die "--tag takes --approved <commit> and nothing else"
  [[ "$tag" =~ $LSN_TAG_RE ]] || lsn_die "refusing: '$tag' is not a release tag name (vX.Y.Z or vX.Y.Z-rc.N, numbers without leading zeros)"
  major="${BASH_REMATCH[1]}"; minor="${BASH_REMATCH[2]}"
  [[ "$approved" =~ ^[0-9a-f]{40}$ ]] || lsn_die "refusing to tag: give the approved commit in full, --approved <40 hex digits>"
  [[ "$(git -C "$dir" config --get gpg.format || true)" == ssh ]] || lsn_die "refusing to tag: gpg.format is not ssh in the git configuration of $name (release tags are SSH-signed, ADR-0030)"
  sign="$(lsn_sign_args "$dir")"
  [[ -n "$sign" ]] || lsn_die "refusing to tag: no usable signing key in the git configuration of $name"
  git -C "$dir" fetch --quiet --tags origin || lsn_die "cannot fetch origin: refusing to tag"
  sha="$(git -C "$dir" rev-parse --verify "$approved^{commit}" 2>/dev/null)" || lsn_die "the approved commit is unknown in $name"
  [[ "$sha" == "$approved" ]] || lsn_die "the approved hash is not a commit"
  # What the server has is asked, with the exact name: a tag that exists is never touched (ls-remote matches a pattern by its tail).
  rc=0; remote="$(git -C "$dir" ls-remote --exit-code --tags origin "refs/tags/$tag")" || rc=$?
  case $rc in
    0) awk -v r="refs/tags/$tag" '$2 == r || $2 == r "^{}" { f = 1 } END { exit !f }' <<<"$remote" \
         && lsn_die "refusing: origin already has the tag $tag; a published tag is never moved" ;;
    2) ;;
    *) lsn_die "cannot read the tags of origin (git ls-remote status $rc): refusing to tag" ;;
  esac
  # The commit must be on origin/<main> or on origin/release/<X>.<Y>, as origin has them (not a stale tracking ref).
  on_origin=0
  for b in "$branch" "release/$major.$minor"; do
    rc=0; line="$(git -C "$dir" ls-remote --exit-code --heads origin "refs/heads/$b")" || rc=$?
    ((rc == 0)) || continue
    bsha="$(awk -v r="refs/heads/$b" '$2 == r { print $1 }' <<<"$line")"
    [[ "$bsha" =~ ^[0-9a-f]{40}$ ]] || continue
    git -C "$dir" cat-file -e "$bsha^{commit}" 2>/dev/null || continue
    if lsn_is_ancestor "$dir" "$sha" "$bsha"; then on_origin=1; break; fi
  done
  ((on_origin)) || lsn_die "refusing to tag: the approved commit is not on origin/$branch or on origin/release/$major.$minor"
  # The tag is judged as it is sent (the environment is set at the top of the script). The signature must be an SSH one.
  made=0
  if git -C "$dir" rev-parse --verify -q "refs/tags/$tag" >/dev/null; then
    # a local tag of that name (an earlier run that stopped before the push): usable only if it is the annotated tag of this commit, made for
    # this very name (an old signed tag under a new name is a replay), and it goes through the same check as a new one below
    [[ "$(git -C "$dir" rev-parse --verify "refs/tags/$tag^{commit}")" == "$sha" && "$(git -C "$dir" cat-file -t "refs/tags/$tag")" == tag ]] \
      || lsn_die "a local tag $tag exists and is not the annotated tag of the approved commit; remove it yourself first"
    [[ "$(git -C "$dir" cat-file tag "refs/tags/$tag" | awk '/^tag /{print substr($0, 5); exit} /^$/{exit}')" == "$tag" ]] \
      || lsn_die "a local tag $tag exists and its object is the tag of another name; remove it yourself first"
  else
    git -C "$dir" tag -s -m "$tag" "$tag" "$sha" || lsn_die "could not create the signed tag $tag"
    made=1
  fi
  tagobj="$(git -C "$dir" rev-parse --verify "refs/tags/$tag")"
  pair="refs/tags/$tag=$tagobj"
  # The rules of the guard stage itself (ADR-0030, rule 6) run here once, on the tag object, so that a tag that the hook would refuse is never
  # pushed and, when this run made it, is removed again: nothing stays behind.
  guard="$LSN_CONTEXT_DIR/scripts/hooks/pre-push-refs.sh"
  [[ -x "$guard" ]] || lsn_die "the guard stage $guard is missing: nothing is pushed"
  if ! (cd "$dir" && printf '%s %s %s %s\n' "refs/tags/$tag" "$tagobj" "refs/tags/$tag" 0000000000000000000000000000000000000000 |
        LSN_PUSH_APPROVED="$pair" "$guard" origin "$(git remote get-url origin)"); then
    ((made)) && git -C "$dir" tag -d "$tag" >/dev/null 2>&1
    lsn_die "the tag $tag does not pass the rules of the pre-push guard (SSH signature against the allowed signers file, own name, commit): nothing is pushed"
  fi
  LSN_PUSH_APPROVED="$pair" git -C "$dir" push --quiet --no-follow-tags origin "$tagobj:refs/tags/$tag"
  lsn_ok "pushed the signed tag $tag (${sha:0:7}) to $fork"
  exit 0
fi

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
on_devel=0; release=0
if lsn_valid_release_branch "$cur"; then
  # A release branch (ADR-0032) behaves like devel: never forced, a fast-forward of what origin has, and only a hash that was approved.
  ((own)) || lsn_die "refusing: $cur is a release branch, and release branches exist only in STARTX repositories without upstream"
  release=1
elif [[ "$cur" == release/* ]]; then
  lsn_die "refusing: '$cur' is not a release branch name (release/<X>.<Y>, numbers without leading zeros)"
elif [[ "$cur" == "$LSN_DEVEL_BRANCH" && "$(lsn_registry_get "$name" direct_devel)" == yes ]]; then
  on_devel=1   # devel is the single working branch (ADR-0019)
elif lsn_is_reserved_branch "$cur" "$branch"; then
  lsn_die "refusing to commit or push on $cur: work on a feature branch (scripts/lsn-branch.sh)"
else
  lsn_valid_branch_name "$cur" || lsn_warn "branch '$cur' does not follow <type>/<slug>"
fi

if [[ -n "$approved" ]]; then
  ((release)) || lsn_die "--approved is for a release branch (release/<X>.<Y>) only"
  ((! local_only)) || lsn_die "--approved is for a push: it cannot go with --local"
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
  if ((release)); then
    lsn_info "kept local; push $cur when reviewed and approved: scripts/lsn-push.sh $name --approved <full hash>"
  elif ((on_devel)); then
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
if ((release)); then
  # A release branch (ADR-0032). Every refusal below leaves origin untouched; nothing here forces a push.
  [[ "$approved" =~ ^[0-9a-f]{40}$ ]] \
    || lsn_die "refusing to push $cur: give the approved commit in full, --approved <40 hex digits> (the hash that was reviewed)"
  [[ "$cur" =~ $LSN_RELEASE_BRANCH_RE ]] || lsn_die "cannot read X.Y from $cur"
  major="${BASH_REMATCH[1]}"; minor="${BASH_REMATCH[2]}"
  # What is pushed is the approved commit, which must be on the branch (the branch may be ahead of it: the fork point is pushed first).
  sha="$(git -C "$dir" rev-parse --verify "$approved^{commit}" 2>/dev/null)" || lsn_die "the approved commit is unknown in $name"
  [[ "$sha" == "$approved" ]] || lsn_die "the approved hash is not a commit"
  lsn_is_ancestor "$dir" "$sha" "refs/heads/$cur" || lsn_die "the approved commit is not on $cur: refusing to push it under that name"
  git -C "$dir" fetch --quiet --tags origin || lsn_die "cannot fetch the tags of origin: refusing to push $cur"
  # The server is asked, not the local tracking refs or tags: a stale or spoofed local state must not skip a rule.
  # REVC-FIX L1: ls-remote matches a pattern by its tail (refs/heads/x/refs/heads/release/0.11 matches): keep the exact name only
  rc=0; remote="$(git -C "$dir" ls-remote --exit-code --heads origin "refs/heads/$cur")" || rc=$?
  case $rc in
    0) remote_sha="$(awk -v r="refs/heads/$cur" '$2 == r { print $1 }' <<<"$remote")" ;;
    2) remote_sha="" ;;
    *) lsn_die "cannot read the branches of origin (git ls-remote status $rc): refusing to push $cur" ;;
  esac
  if [[ -n "$remote_sha" ]]; then
    [[ "$remote_sha" =~ ^[0-9a-f]{40}$ ]] || lsn_die "cannot read the commit of origin/$cur"
    git -C "$dir" cat-file -e "$remote_sha^{commit}" 2>/dev/null || lsn_die "origin/$cur is at a commit that this clone does not have: fetch it first"
    [[ "$(git -C "$dir" rev-parse --verify -q "refs/remotes/origin/$cur" || true)" == "$remote_sha" ]] \
      || lsn_die "the tracking ref origin/$cur is not what origin has: run git fetch --prune origin, then try again"
    lsn_is_ancestor "$dir" "$remote_sha" "$sha" \
      || lsn_die "origin/$cur is not an ancestor of the approved commit: a release branch is never forced and never rewritten"
    [[ "$remote_sha" != "$sha" ]] || lsn_die "origin/$cur is already at the approved commit: nothing to push"
  else
    # The creation of the branch: only at a commit of main that contains the last tag of the line, so it forks from a released point.
    # main and the tags are read from origin.
    rc=0; main_line="$(git -C "$dir" ls-remote --exit-code --heads origin "refs/heads/$branch")" || rc=$?
    [[ $rc -eq 0 ]] || lsn_die "cannot read origin/$branch (git ls-remote status $rc): cannot check the fork point of $cur"
    main_sha="$(awk -v r="refs/heads/$branch" '$2 == r { print $1 }' <<<"$main_line")"
    [[ "$main_sha" =~ ^[0-9a-f]{40}$ ]] || lsn_die "cannot read the commit of origin/$branch"
    git -C "$dir" cat-file -e "$main_sha^{commit}" 2>/dev/null || lsn_die "origin/$branch is at a commit that this clone does not have: fetch it first"
    lsn_is_ancestor "$dir" "$sha" "$main_sha" \
      || lsn_die "refusing to create origin/$cur at a commit that is not on origin/$branch: create it at the fork point first, then fast-forward it to the approved head"
    tags_out="$(git -C "$dir" ls-remote --tags origin "refs/tags/v${major}.${minor}.*")" || lsn_die "cannot read the tags of origin"
    declare -A tag_commit=()
    last=""; last_patch=-1
    while read -r h r; do
      [[ -n "$r" ]] || continue
      name="${r#refs/tags/}"; peeled=0
      if [[ "$name" == *'^{}' ]]; then name="${name%'^{}'}"; peeled=1; fi
      [[ "$name" =~ ^v${major}\.${minor}\.(0|[1-9][0-9]{0,8})$ ]] || continue
      patch="${BASH_REMATCH[1]}"
      if ((peeled)) || [[ -z "${tag_commit[$name]:-}" ]]; then tag_commit[$name]="$h"; fi
      if ((patch > last_patch)); then last_patch="$patch"; last="$name"; fi
    done <<< "$tags_out"
    [[ -n "$last" ]] || lsn_die "refusing to create origin/$cur: origin has no tag v${major}.${minor}.<patch> to start from"
    git -C "$dir" cat-file -e "${tag_commit[$last]}^{commit}" 2>/dev/null || lsn_die "the tag $last of origin is not in this clone: fetch it first"
    lsn_is_ancestor "$dir" "${tag_commit[$last]}" "$sha" \
      || lsn_die "refusing to create origin/$cur: the commit does not contain the last tag of the line ($last, as origin has it)"
  fi
  # What the release workflow accepts, checked before the push since the branch is never rewritten: no tag of a later line in the
  # commit, and in what main does not have no merge commit and no commit of devel (cherry-picks only).
  lsn_has_ref "$dir" "refs/remotes/origin/$LSN_DEVEL_BRANCH" || lsn_die "origin/$LSN_DEVEL_BRANCH is unknown: refusing to push $cur"
  while read -r t; do
    [[ "$t" =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\. ]] || continue
    if ((BASH_REMATCH[1] > major || (BASH_REMATCH[1] == major && BASH_REMATCH[2] > minor))); then
      lsn_die "refusing to push $cur: the commit contains $t, a tag of a later line"
    fi
  done < <(git -C "$dir" tag --list 'v*' --merged "$sha")
  new=(git -C "$dir" rev-list --count "$sha" --not "refs/remotes/origin/$branch")
  [[ "$("${new[@]}" --merges)" == 0 ]] || lsn_die "refusing to push $cur: it holds a merge commit that origin/$branch does not have"
  [[ "$("${new[@]}")" == "$("${new[@]}" "refs/remotes/origin/$LSN_DEVEL_BRANCH")" ]] \
    || lsn_die "refusing to push $cur: it holds commits of origin/$LSN_DEVEL_BRANCH (a release branch holds cherry-picks)"
  scan_or_die "the commits to push" --range "$sha" --not --remotes=origin --remotes=upstream
  # The pair is the approved hash: never re-read from HEAD or from the branch (D6 of ADR-0030).
  pair="refs/heads/$cur=$approved"
  LSN_PUSH_APPROVED="$pair" git -C "$dir" push --quiet --no-follow-tags origin "$sha:refs/heads/$cur"
  lsn_ok "pushed ${sha:0:7} to $fork as $cur (fast-forward, not forced)"
  exit 0
fi
if ((on_devel)); then
  # devel is shared: never force it.
  if lsn_has_ref "$dir" "refs/remotes/origin/$cur"; then
    lsn_is_ancestor "$dir" "origin/$cur" "$sha" \
      || lsn_die "origin/$cur has commits not in local $cur; run scripts/lsn-sync.sh $name first"
  fi
  scan_or_die "the commits to push" --range "$sha" --not --remotes=origin --remotes=upstream
  pair="refs/heads/$cur=$sha"
  LSN_PUSH_APPROVED="$pair" git -C "$dir" push --quiet --no-follow-tags origin "$sha:refs/heads/$cur"
  git -C "$dir" branch --set-upstream-to="origin/$cur" "$cur" >/dev/null 2>&1 || true
  lsn_ok "pushed $cur to $fork"
  echo
  echo "Promote $cur to $branch when ready: scripts/lsn-promote.sh $name"
  echo "  https://github.com/$fork/compare/$branch...$cur"
  exit 0
fi

scan_or_die "the commits to push" --range "$sha" --not --remotes=origin --remotes=upstream
# --force-with-lease: needed after a rebase on a new devel, safe against overwriting others' pushes.
git -C "$dir" push --quiet --no-follow-tags --force-with-lease origin "$sha:refs/heads/$cur"
git -C "$dir" branch --set-upstream-to="origin/$cur" "$cur" >/dev/null 2>&1 || true
lsn_ok "pushed $cur to $fork"
echo
echo "Review the change (optional, the pull request is opened by hand):"
echo "  https://github.com/$fork/compare/$LSN_DEVEL_BRANCH...$cur"
echo "Merge it into $LSN_DEVEL_BRANCH when ready: scripts/lsn-merge.sh $name $cur"
