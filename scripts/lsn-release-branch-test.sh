#!/usr/bin/env bash
# Tests of the release branches of a STARTX repository (lsn-operator ADR-0032), the part that does not depend on the guard hook: lsn-push.sh
# with --approved (a fast-forward of an approved hash, never forced; the creation of the branch only at a commit of origin/main that holds the
# last tag of the line, the tags and the branch read from origin with the exact refname), the names under release/ in lib.sh, and the
# refusals of lsn-merge.sh and lsn-sync.sh --rebase. The checks of the hook are in lsn-release-hook-test.sh.
# Offline. Every address is built at run time from parts and is fake. Usage: scripts/lsn-release-branch-test.sh
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/lsn-release-test.XXXXXX")"
trap '[[ -n "${KEEP:-}" ]] || rm -rf "$tmp"' EXIT
fails=0 out="" rc=0

pass() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }
want_rc() { [[ "$rc" == "$1" ]] && pass "exit $1: $2" || bad "$2 (exit $rc, want $1)"; }
has() { grep -qF -- "$1" <<<"$out" && pass "$2" || bad "$2 (no \"$1\")"; }
hasnt() { grep -qF -- "$1" <<<"$out" && bad "$2 (found \"$1\")" || pass "$2"; }
ip() { printf '%s.%s.%s.%s' "$@"; }

# A throwaway workspace with the repository lsn-startx-context (a STARTX repository of repos.tsv), its origin, main, devel, two tags.
ws="$tmp/ws" repo="$tmp/ws/lsn-startx-context" origin="$tmp/github.com/startxfr/lsn-startx-context.git"
mkdir -p "$ws" "$origin"
git init -q --bare -b main "$origin"
git init -q -b main "$repo"
g() { git -C "$repo" "$@"; }
g config user.email t@example.com; g config user.name t; g config commit.gpgsign false; g config tag.gpgsign false
g remote add origin "$origin"
commit() { echo "$1" >"$repo/$1.md"; g add -A; g commit -q -m "chore: $1"; }
commit m0; g tag v0.11.0
commit m1; g tag v0.11.1
fork_point="$(g rev-parse HEAD)"; m0="$(g rev-parse HEAD~1)"
g branch -q devel; g push -q origin main devel; g push -q origin --tags
# The hooks of the workspace are installed in this repository from here on (ADR-0030): every push of lsn-push.sh below goes through the guard of the
# protected refs and the address scan, so the approved pair that the script sets is what lets a release branch through.
LSN_WORKSPACE="$ws" "$here/lsn-hooks.sh" startx-context >/dev/null 2>&1 || { echo "FAIL the hooks could not be installed"; exit 1; }
g checkout -q -b release/0.11
commit c1; c1="$(g rev-parse HEAD)"
commit c2; c2="$(g rev-parse HEAD)"
origin_ref() { git -C "$origin" rev-parse --verify -q "refs/heads/$1" 2>/dev/null || echo none; }

# --- lsn-push.sh on a release branch -----------------------------------------------------------------------------
push() { out="$(LSN_WORKSPACE="$ws" "$here/lsn-push.sh" startx-context "$@" 2>&1)"; rc=$?; }
g checkout -q release/0.11
before="$(origin_ref release/0.11)"
push; want_rc 1 "a push of a release branch without --approved is refused"; has "give the approved commit in full" "the refusal says what to give"
[[ "$(origin_ref release/0.11)" == none ]] && pass "origin has no release branch" || bad "origin got a release branch"
push --approved "${c2:0:7}"; want_rc 1 "an abbreviated hash is refused"; has "40 hex digits" "the refusal asks for the full hash"
push --approved "$(tr 'a-f' 'A-F' <<<"$c2")"; want_rc 1 "an upper case hash is refused"
push --approved "0000000000000000000000000000000000000000"; want_rc 1 "an unknown hash is refused"; has "unknown" "the refusal says the hash is unknown"
push --local --approved "$c2"; want_rc 1 "--approved with --local is refused"
push --approved "$c2"; want_rc 1 "creating the branch at the head (not on main) is refused"; has "not on origin/main" "the refusal says why"
[[ "$(origin_ref release/0.11)" == none ]] && pass "origin has no release branch (head not on main)" || bad "origin got the branch at the head"
push --approved "$m0"; want_rc 1 "creating the branch at a commit that lacks the last tag is refused"; has "does not contain the last tag" "the refusal names the tag rule"
[[ "$(origin_ref release/0.11)" == none ]] && pass "origin has no release branch (old commit)" || bad "origin got the branch at an old commit"
# first publication: the fork point
rm -f "$tmp/trace"; GIT_TRACE="$tmp/trace" push --approved "$fork_point"; want_rc 0 "the branch is created at the fork point"
[[ "$(origin_ref release/0.11)" == "$fork_point" ]] && pass "origin/release/0.11 is the fork point" || bad "origin/release/0.11 is not the fork point"
grep -E 'built-in: git push .* [0-9a-f]{40}:refs/heads/release/0\.11' "$tmp/trace" >/dev/null && pass "the push names the approved commit by its sha" || bad "the push does not name a sha"
grep -E 'git push .*(--force|-f |\+refs|\+[0-9a-f]{40})' "$tmp/trace" >/dev/null && bad "the push is forced" || pass "the push is not forced"
push --approved "$fork_point"; want_rc 1 "pushing the commit that origin already has is refused"; has "nothing to push" "the refusal says there is nothing to push"
# the second step: fast-forward to the approved head
push --approved "$c2"; want_rc 0 "the head is pushed as a fast-forward"
[[ "$(origin_ref release/0.11)" == "$c2" ]] && pass "origin/release/0.11 is the approved head" || bad "origin/release/0.11 is not the approved head"
push --approved "$c1"; want_rc 1 "an approved commit behind origin is refused"; has "never forced" "the refusal says the branch is never rewound"
[[ "$(origin_ref release/0.11)" == "$c2" ]] && pass "origin did not move (behind)" || bad "origin moved (behind)"
# a diverging history is never forced
g checkout -q -B release/0.11 "$fork_point"; commit other; other="$(g rev-parse HEAD)"
push --approved "$other"; want_rc 1 "a diverging history is refused"; has "never forced" "the divergence refusal says never forced"
[[ "$(origin_ref release/0.11)" == "$c2" ]] && pass "origin did not move (divergence)" || bad "origin moved (divergence)"
g checkout -q -B release/0.11 "$c2"
# the approved commit must be on the branch that is checked out
g checkout -q -b scratch "$c2"; commit side; side="$(g rev-parse HEAD)"; g checkout -q release/0.11
push --approved "$side"; want_rc 1 "an approved commit that is not on the branch is refused"; has "is not on release/0.11" "the refusal says it is not on the branch"
[[ "$(origin_ref release/0.11)" == "$c2" ]] && pass "origin did not move (not on the branch)" || bad "origin moved (not on the branch)"
# the scan still runs
pub="$(ip 8 8 8 8)"; printf 'dns %s\n' "$pub" >"$repo/leak.md"; g add leak.md
# made with plumbing: the pre-commit hook of the workspace (installed above) would refuse to commit this file, and the point here is the check of the push
leak="$(g commit-tree "$(g write-tree)" -p HEAD -m "chore: leak")"; g reset -q --soft "$leak"
push --approved "$leak"; want_rc 1 "an approved commit with a public address is refused"; has "leak.md:1:" "the scan names file:line"; hasnt "$pub" "the value is not printed"
[[ "$(origin_ref release/0.11)" == "$c2" ]] && pass "origin did not move (leak)" || bad "origin moved (leak)"
g reset -q --hard "$c2"
# --approved is for a release branch only
g checkout -q devel
push --approved "$c2"; want_rc 1 "--approved on devel is refused"; has "release branch" "the refusal says where it applies"
g checkout -q release/0.11
# names
for b in release/01.2 release/0.11.1 release/abc release/1 release/; do
  g branch -q -f "$b" "$c2" 2>/dev/null || continue
  g checkout -q "$b" 2>/dev/null || continue
  push --approved "$c2"; want_rc 1 "the branch name $b is refused"; has "not a release branch name" "$b: the refusal names the rule"
  g checkout -q release/0.11; g branch -q -D "$b"
done
# a line without a tag
g checkout -q -b release/0.12 "$fork_point"
push --approved "$fork_point"; want_rc 1 "creating release/0.12 without any tag v0.12.* is refused"; has "no tag v0.12" "the refusal says no tag starts the line"
[[ "$(origin_ref release/0.12)" == none ]] && pass "origin has no release/0.12" || bad "origin got release/0.12"
g checkout -q release/0.11; g branch -q -D release/0.12
# the other scripts do not treat it as a feature branch
out="$(LSN_WORKSPACE="$ws" "$here/lsn-merge.sh" startx-context release/0.11 2>&1)"; rc=$?
want_rc 1 "lsn-merge.sh refuses a release branch"; has "is not a feature branch" "lsn-merge.sh says it is not a feature branch"
out="$(cd "$here" && bash -c 'source ./lib.sh; lsn_is_reserved_branch release/0.11 main && echo reserved; lsn_valid_release_branch release/0.11 && echo valid; lsn_valid_release_branch release/00.1 || echo invalid')"
has "reserved" "a release branch is a reserved branch for the other scripts"; has "invalid" "a leading zero is not a release branch"

# --- the probes of reviewer C on lsn-push.sh --approved (rel0114), as assertions ---------------------------------------------------
pn=0
psetup() { # a fresh workspace: main m0 (v0.11.0) m1 (v0.11.1) on origin; devel = main + d1 d2 on origin; local release/0.11 = m1 + c1
  pn=$((pn + 1)); pws="$tmp/p$pn/ws"; prepo="$tmp/p$pn/ws/lsn-startx-context"; porigin="$tmp/p$pn/github.com/startxfr/lsn-startx-context.git"
  mkdir -p "$pws" "$porigin"; git init -q --bare -b main "$porigin"; git init -q -b main "$prepo"
  pg config user.email t@example.com; pg config user.name t; pg config commit.gpgsign false; pg config tag.gpgsign false
  pg remote add origin "$porigin"
  pc m0; pg tag v0.11.0; pc m1; pg tag v0.11.1; pm1="$(pg rev-parse HEAD)"
  pg checkout -q -b devel; pc d1; pc d2; pd2="$(pg rev-parse HEAD)"
  pg push -q origin main devel; pg push -q origin --tags
  pg checkout -q -b release/0.11 "$pm1"; pc c1; pc1="$(pg rev-parse HEAD)"
}
pg() { git -C "$prepo" "$@"; }
pc() { echo "$1" >"$prepo/$1.md"; pg add -A; pg commit -q -m "chore: $1"; }
porigin_ref() { git -C "$porigin" rev-parse --verify -q "refs/heads/$1" 2>/dev/null || echo none; }
ppush() { out="$(LSN_WORKSPACE="$pws" "$here/lsn-push.sh" startx-context "$@" 2>&1)"; rc=$?; }
prefused() { # label: the push failed and origin has no release/0.11 (or still has $2)
  local want="${2:-none}"
  [[ "$rc" != 0 ]] && pass "push probe $1: refused" || bad "push probe $1: not refused"
  [[ "$(porigin_ref release/0.11)" == "$want" ]] && pass "push probe $1: origin did not move" || bad "push probe $1: origin has release/0.11=$(porigin_ref release/0.11 | cut -c1-7)"
}
# P1: the fork point, then a merge of devel: refused (a merge commit, and commits of devel)
psetup; ppush --approved "$pm1"; want_rc 0 "P1: the fork point is created"
pg merge -q --no-edit --no-ff devel; pmg="$(pg rev-parse HEAD)"
ppush --approved "$pmg"; prefused "P1b merge of devel" "$pm1"; has "merge commit" "P1b: the refusal names the merge"
# P2: a fast-forward of the branch to devel: refused (commits of devel)
psetup; ppush --approved "$pm1"; pg reset -q --hard "$pd2"
ppush --approved "$pd2"; prefused "P2 devel's head" "$pm1"; has "commits of origin/devel" "P2: the refusal names devel"
# P3: creation at a commit of main that contains a later line: refused
psetup; pg checkout -q main; pc m2; pg tag v0.12.0; pc m3; pm3="$(pg rev-parse HEAD)"; pg push -q origin main; pg push -q origin v0.12.0
pg checkout -q -B release/0.11 "$pm3"
ppush --approved "$pm3"; prefused "P3 fork point with v0.12.0"; has "later line" "P3: the refusal says a later line"
# P4: a stray local tag v0.11.9 that origin does not have, creation at m0 (no v0.11.1 in it): refused, the tags come from origin
psetup; pg tag v0.11.9 "$(pg rev-parse v0.11.0)"; pg checkout -q -B release/0.11 "$(pg rev-parse v0.11.0)"
ppush --approved "$(pg rev-parse v0.11.0)"; prefused "P4 stray local tag"; has "last tag of the line" "P4: the refusal names the last tag"
# P5: a local tag that differs from origin's: the fetch of the tags fails, nothing is pushed
psetup; pg tag -f v0.11.1 "$(pg rev-parse v0.11.0)" >/dev/null
ppush --approved "$pm1"; prefused "P5 moved local tag"
# P6: the branch deleted on the server, the stale tracking ref stays: c1 (not on main) must not recreate it
psetup; ppush --approved "$pm1"; git -C "$porigin" branch -q -D release/0.11
pg checkout -q main; pc mx; pg checkout -q release/0.11
ppush --approved "$pc1"; prefused "P6 deleted on the server"
# P7: an annotated tag object as --approved
psetup; pg tag -a -m t t1 "$pm1"; ppush --approved "$(pg rev-parse t1)"; prefused "P7 tag object"
# P8: a tag named release/0.11, no --approved
psetup; ppush --approved "$pm1"; pg tag release/0.11 "$pm1"; ppush; prefused "P8 tag named like the branch, no --approved" "$pm1"
# P10: --approved without a value
psetup; ppush --approved; prefused "P10 --approved without a value"
# P13: a linked worktree in the workspace
psetup; mkdir -p "$tmp/pws13"; pg checkout -q main; pg worktree add -q "$tmp/pws13/lsn-startx-context" release/0.11
out="$(LSN_WORKSPACE="$tmp/pws13" "$here/lsn-push.sh" startx-context --approved "$pm1" 2>&1)"; rc=$?
[[ "$rc" != 0 ]] && pass "P13: a worktree in the workspace is refused" || bad "P13: not refused"; [[ "$(porigin_ref release/0.11)" == none ]] && pass "P13: origin did not move" || bad "P13: origin moved"
# a later-line tag in the commit, on a push after the creation
psetup; ppush --approved "$pm1"; pg checkout -q main; pc m2; pg tag v0.12.0; pg push -q origin main v0.12.0; pg checkout -q release/0.11; pg merge -q --no-edit -X ours main >/dev/null 2>&1
pm2="$(pg rev-parse HEAD)"; ppush --approved "$pm2"; prefused "later-line tag in a merge of main" "$pm1"

# --- round 3: lsn-push.sh keeps the exact refname of what ls-remote prints (probes P14 to P17 of reviewer C) ------------------------------------
# P14: a decoy branch a/refs/heads/main at a commit that main does not have: ls-remote refs/heads/main lists it first, the creation must not take it
psetup; pg checkout -q -b side "$pm1"; pc x1; px1="$(pg rev-parse HEAD)"; pg push -q origin "side:refs/heads/a/refs/heads/main"
pg checkout -q -B release/0.11 "$px1"
ppush --approved "$px1"; prefused "P14 decoy a/refs/heads/main"; has "not on origin/main" "P14: the refusal says the commit is not on main"
# P15: the branch deleted on the server and a decoy zz/refs/heads/release/0.11 at the old head: c1 (not on main) must not recreate it
psetup; ppush --approved "$pm1"; git -C "$porigin" branch -q -D release/0.11
git -C "$porigin" branch -q "zz/refs/heads/release/0.11" "$pm1"; pg reset -q --hard "$pc1"
ppush --approved "$pc1"; prefused "P15 decoy zz/refs/heads/release/0.11"
# P16: ls-remote fails: nothing is pushed
psetup; pfb="$tmp/p$pn/bin"; mkdir -p "$pfb"; preal="$(command -v git)"
printf '#!/bin/sh\nfor a in "$@"; do [ "$a" = ls-remote ] && { echo "fatal: unreachable" >&2; exit 128; }; done\nexec "%s" "$@"\n' "$preal" >"$pfb/git"; chmod +x "$pfb/git"
out="$(LSN_WORKSPACE="$pws" PATH="$pfb:$PATH" "$here/lsn-push.sh" startx-context --approved "$pm1" 2>&1)"; rc=$?
prefused "P16 ls-remote fails"
# P17: the control, the creation at the fork point and the fast-forward still work
psetup; ppush --approved "$pm1"; want_rc 0 "P17a: the branch is created at the fork point"
[[ "$(porigin_ref release/0.11)" == "$pm1" ]] && pass "P17a: origin is at the fork point" || bad "P17a: origin is not at the fork point"
ppush --approved "$pc1"; want_rc 0 "P17b: the fast-forward to the approved head"
[[ "$(porigin_ref release/0.11)" == "$pc1" ]] && pass "P17b: origin is at the approved head" || bad "P17b: origin is not at the approved head"

echo
if ((fails)); then echo "$fails check(s) FAILED"; exit 1; fi
echo "all checks passed"
