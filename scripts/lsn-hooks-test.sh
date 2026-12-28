#!/usr/bin/env bash
# Tests of the address and key id scan in the git hooks (pre-commit, pre-push), of their installation by lsn-hooks.sh (the pre-push chain
# of ADR-0030 included) and of the guard hook rules that protect them, on throwaway repositories. The guard of the protected refs has its own
# tests (lsn-prepush-guard-test.sh); here its stage is replaced by an empty one while the scan is tested by hand, then installed again. Offline. Every value is fake and built at run time.
# Usage: scripts/lsn-hooks-test.sh
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/lsn-hooks-test.XXXXXX")"
trap '[[ -n "${KEEP:-}" ]] || rm -rf "$tmp"' EXIT
fails=0 out="" rc=0

pass() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }
ip() { printf '%s.%s.%s.%s' "$@"; }
want_rc() { [[ "$rc" == "$1" ]] && pass "exit $1: $2" || bad "$2 (exit $rc, want $1)"; }
refused() { [[ "$rc" != 0 ]] && pass "refused: $1" || bad "$1 (it went through)"; }
has() { grep -qF -- "$1" <<<"$out" && pass "$2" || bad "$2 (no \"$1\")"; }
hasnt() { grep -qF -- "$1" <<<"$out" && bad "$2 (found \"$1\")" || pass "$2"; }

pub="$(ip 8 8 8 8)"
ws="$tmp/ws" repo="$tmp/ws/lsn-startx-context" origin="$tmp/github.com/startxfr/lsn-startx-context.git"
mkdir -p "$ws" "$origin"
git init -q --bare -b devel "$origin"
git init -q -b devel "$repo"
g() { git -C "$repo" "$@"; }
g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
g remote add origin "$origin"
echo base >"$repo/base.md"; g add -A; g commit -q -m "chore: base"; g push -q origin devel
origin_head() { git -C "$origin" rev-parse devel; }
hooks="$(g rev-parse --path-format=absolute --git-path hooks)"

# an own pre-push hook exists before the installation: it must be kept as pre-push.local and still run
printf '#!/usr/bin/env bash\ncat >/dev/null\necho ran >"%s/local-ran"\n' "$tmp" >"$hooks/pre-push"; chmod +x "$hooks/pre-push"

inst() { out="$(LSN_WORKSPACE="$ws" "$here/lsn-hooks.sh" "$@" startx-context 2>&1)"; rc=$?; }
inst --check; want_rc 1 "before the installation the check reports it"
inst; want_rc 0 "the hooks are installed"; has "pre-commit secret scan and pre-push guard and address scan installed" "both hooks are installed"
[[ -x "$hooks/pre-push.local" ]] && pass "an existing pre-push hook is kept as pre-push.local" || bad "the existing pre-push hook was lost"
inst --check; want_rc 0 "after the installation the check passes"
cp "$hooks/lsn/lsn-scan-diff.sh" "$tmp/scan.bak"; echo "# stale" >>"$hooks/lsn/lsn-scan-diff.sh"
inst --check; want_rc 1 "a stale scanner copy is reported"
inst >/dev/null; inst --check; want_rc 0 "a second installation repairs it"
echo "# stale" >>"$hooks/lsn/pre-push-scan.sh"; inst --check; want_rc 1 "a stale pre-push scanner copy is reported"
inst >/dev/null; inst --check; want_rc 0 "a second installation repairs the pre-push copy"
echo "# stale" >>"$hooks/lsn/pre-push-refs.sh"; inst --check; want_rc 1 "a stale copy of the guard stage is reported"
inst >/dev/null; inst --check; want_rc 0 "a second installation repairs the guard stage"
chmod a-x "$hooks/lsn/pre-push-refs.sh"; inst --check; want_rc 1 "a guard stage that is not executable is reported"
inst >/dev/null; inst --check; want_rc 0 "a second installation makes it executable again"
cmp -s "$here/hooks/pre-push-dispatch.sh" "$hooks/pre-push" && pass "the pre-push hook is the file of the dispatcher" || bad "the pre-push hook is not the file of the dispatcher"
rm -f "$hooks/pre-push"; inst --check; want_rc 1 "a missing pre-push stub is reported"
inst >/dev/null; inst --check; want_rc 0 "and repaired"

# a refusal leaves the repository as it was: a foreign pre-commit, a foreign pre-push AND a pre-push.local already there
ws2="$tmp/ws2"; repo2="$ws2/lsn-startx-context"; git init -q -b devel "$repo2"; hooks2="$(git -C "$repo2" rev-parse --path-format=absolute --git-path hooks)"
printf '#!/bin/sh\nexit 0\n' >"$hooks2/pre-commit"; printf '#!/bin/sh\nexit 0\n' >"$hooks2/pre-push"; printf '#!/bin/sh\nexit 1\n' >"$hooks2/pre-push.local"
chmod +x "$hooks2/pre-commit" "$hooks2/pre-push" "$hooks2/pre-push.local"
out="$(LSN_WORKSPACE="$ws2" "$here/lsn-hooks.sh" startx-context 2>&1)"; rc=$?
want_rc 1 "a foreign pre-push next to a pre-push.local stops the installation"; has "nothing was changed" "the refusal says nothing was changed"
[[ -x "$hooks2/pre-commit" && ! -e "$hooks2/pre-commit.local" ]] && pass "the foreign pre-commit was NOT moved (no half installation)" || bad "the pre-commit hook was moved although the installation stopped"
[[ ! -e "$hooks2/lsn" ]] && pass "nothing was installed" || bad "files were installed although the installation stopped"

# --check pins every executable bit (a missing -x test in up_to_date must be caught by one of these)
for f in pre-commit pre-push lsn/pre-commit-secrets.sh lsn/pre-push-scan.sh lsn/pre-push-refs.sh lsn/lsn-scan-diff.sh; do
  chmod a-x "$hooks/$f"; inst --check; want_rc 1 "$f not executable is reported by --check"
  inst >/dev/null; inst --check; want_rc 0 "and repaired by a new installation ($f)"
done

# --check reads the worktrees that it cannot reach: moved, odd names, per-worktree hooks path, a failed listing (M6)
g config extensions.worktreeConfig true
g worktree add -q "$tmp/wt-moved" -b wt-moved >/dev/null 2>&1
git -C "$tmp/wt-moved" config --worktree core.hooksPath /dev/null
inst --check; want_rc 1 "a per-worktree hooks path (config.worktree) is reported"; has "the hooks path is set in" "the report names the configuration file"
mv "$tmp/wt-moved" "$tmp/wt-moved-away"
inst --check; want_rc 1 "a worktree that was moved with mv is still reported (git still runs in it)"; has "missing or was moved" "the report says that the worktree was moved"
rm -rf "$tmp/wt-moved-away"; g worktree prune
inst --check; want_rc 0 "after the worktree is pruned the check is happy again"
g worktree add -q "$tmp/wt-plain" -b wt-plain >/dev/null 2>&1
mv "$tmp/wt-plain" "$tmp/wt-plain-away"
inst --check; want_rc 1 "a moved worktree with no hooks path of its own is still reported"; has "missing or was moved" "the report says that the worktree was moved"
rm -rf "$tmp/wt-plain-away"; g worktree prune
inst --check; want_rc 0 "and the check is happy once it is pruned"
g worktree add -q "$tmp/wt with space " -b wt-space >/dev/null 2>&1
git -C "$tmp/wt with space " config --worktree core.hooksPath /dev/null
inst --check; want_rc 1 "a worktree whose path ends with a space and has a hooks path is reported"
g worktree remove --force "$tmp/wt with space "
nl_path="$tmp/wt"$'\n'"newline"
g worktree add -q "$nl_path" -b wt-nl >/dev/null 2>&1
git -C "$nl_path" config --worktree core.hooksPath /dev/null
inst --check; want_rc 1 "a worktree whose path holds a newline and has a hooks path is reported"
g worktree remove --force "$nl_path"
g config --unset extensions.worktreeConfig
inst --check; want_rc 0 "all worktrees gone: the check passes"
mkdir -p "$tmp/failgit"
printf '#!/usr/bin/env bash\nfor a in "$@"; do [[ "$a" == worktree ]] && exit 1; done\nexec %s "$@"\n' "$(command -v git)" >"$tmp/failgit/git"; chmod +x "$tmp/failgit/git"
out="$(PATH="$tmp/failgit:$PATH" LSN_WORKSPACE="$ws" "$here/lsn-hooks.sh" --check startx-context 2>&1)"; rc=$?
want_rc 1 "a failed git worktree list is reported, never skipped"; has "cannot be listed" "the report says that the worktrees cannot be listed"

# a clone whose .git is a file (--separate-git-dir) is checked and installed, not skipped as "not cloned"
ws3="$tmp/ws3"; repo3="$ws3/lsn-startx-context"; mkdir -p "$ws3"
git init -q -b devel --separate-git-dir "$tmp/gitdir3" "$repo3"
out="$(LSN_WORKSPACE="$ws3" "$here/lsn-hooks.sh" --check startx-context 2>&1)"; rc=$?
want_rc 1 "a clone whose .git is a file is checked (not installed yet)"; hasnt "not cloned" "it is not reported as not cloned"
out="$(LSN_WORKSPACE="$ws3" "$here/lsn-hooks.sh" startx-context 2>&1)"; rc=$?
want_rc 0 "the hooks are installed in a clone whose .git is a file"
out="$(LSN_WORKSPACE="$ws3" "$here/lsn-hooks.sh" --check startx-context 2>&1)"; rc=$?
want_rc 0 "and the check passes"
git -C "$repo3" config core.hooksPath /dev/null
out="$(LSN_WORKSPACE="$ws3" "$here/lsn-hooks.sh" --check startx-context 2>&1)"; rc=$?
want_rc 1 "a hooks path in a clone whose .git is a file is reported"
git -C "$repo3" config --unset core.hooksPath

# a directory that is not a git repository is reported, not skipped
ws5="$tmp/ws5"; mkdir -p "$ws5/lsn-startx-context"
out="$(LSN_WORKSPACE="$ws5" "$here/lsn-hooks.sh" --check startx-context 2>&1)"; rc=$?
want_rc 1 "a registered folder that is not a git repository is reported"

# the installation is atomic: a failure while writing leaves the foreign hooks exactly where they were (S4)
ws4="$tmp/ws4"; repo4="$ws4/lsn-startx-context"; git init -q -b devel "$repo4"; hooks4="$(git -C "$repo4" rev-parse --path-format=absolute --git-path hooks)"
printf '#!/bin/sh\necho foreign-push\n' >"$hooks4/pre-push"; printf '#!/bin/sh\necho foreign-commit\n' >"$hooks4/pre-commit"; chmod +x "$hooks4/pre-push" "$hooks4/pre-commit"
mkdir -p "$hooks4/lsn"; chmod 555 "$hooks4/lsn"
out="$(LSN_WORKSPACE="$ws4" "$here/lsn-hooks.sh" startx-context 2>&1)"; rc=$?
refused "an installation that cannot write its files"
[[ "$("$hooks4/pre-push")" == foreign-push && "$("$hooks4/pre-commit")" == foreign-commit ]] && pass "the foreign hooks are still in place" || bad "a foreign hook was changed by an installation that failed"
[[ ! -e "$hooks4/pre-push.local" && ! -e "$hooks4/pre-commit.local" ]] && pass "and nothing was moved to .local" || bad "a .local file was made by an installation that failed"
[[ -z "$(find "$hooks4" -name '*.new.*' -o -name '*.src.*' 2>/dev/null)" ]] && pass "no temporary file is left behind" || bad "temporary files were left behind"
chmod 755 "$hooks4/lsn"

# a foreign hook that cannot be copied to its .local name stops the installation before anything is replaced
ws6="$tmp/ws6"; repo6="$ws6/lsn-startx-context"; git init -q -b devel "$repo6"; hooks6="$(git -C "$repo6" rev-parse --path-format=absolute --git-path hooks)"
printf '#!/bin/sh\necho foreign-push\n' >"$hooks6/pre-push"; chmod 0311 "$hooks6/pre-push"
out="$(LSN_WORKSPACE="$ws6" "$here/lsn-hooks.sh" startx-context 2>&1)"; rc=$?
if [[ "$(id -u)" == 0 ]]; then pass "(skipped as root: a mode 0311 hook can still be read)"; else
  refused "an installation that cannot copy the foreign pre-push hook"
  [[ ! -e "$hooks6/pre-push.local" && ! -e "$hooks6/pre-commit" ]] && pass "nothing was moved and no pre-commit hook was installed" || bad "files were changed by an installation that failed"
  [[ ! -e "$hooks6/lsn/pre-push-refs.sh" ]] && pass "no stage was put in place" || bad "a stage was put in place by an installation that failed"
fi
chmod 755 "$hooks6/pre-push"

# S4: a registered folder that is NOT a clone, inside another repository, is not installed into the hooks of the parent
ws7="$tmp/ws7"; mkdir -p "$ws7/lsn-startx-context"; git init -q -b devel "$ws7"
hooks7="$(git -C "$ws7" rev-parse --path-format=absolute --git-path hooks)"
printf '#!/bin/sh\necho parent-push\n' >"$hooks7/pre-push"; chmod +x "$hooks7/pre-push"
out="$(LSN_WORKSPACE="$ws7" "$here/lsn-hooks.sh" startx-context 2>&1)"; rc=$?
refused "a folder inside another repository is not installed"; has "not the top of a clone" "the refusal says why"
[[ "$("$hooks7/pre-push")" == parent-push && ! -e "$hooks7/pre-push.local" && ! -e "$hooks7/lsn" ]] && pass "the hooks of the enclosing repository are untouched" || bad "the enclosing repository was changed"
out="$(LSN_WORKSPACE="$ws7" "$here/lsn-hooks.sh" --check startx-context 2>&1)"; rc=$?
want_rc 1 "--check reports it too"

# S8: a prunable entry whose old path holds ANOTHER repository, an include in a repository file, an unreadable file
g worktree add -q "$tmp/wt-reuse" -b wt-reuse >/dev/null 2>&1
mv "$tmp/wt-reuse" "$tmp/wt-reuse-away"; git init -q "$tmp/wt-reuse"
inst --check; want_rc 1 "a prunable worktree whose old path holds another repository is reported"; has "is not that worktree" "the report says that it is not that worktree"
rm -rf "$tmp/wt-reuse" "$tmp/wt-reuse-away"; g worktree prune
inst --check; want_rc 0 "and the check is happy once it is pruned"
g config include.path /dev/null
inst --check; want_rc 1 "an include in the config of the clone is reported (a hooks path can come from it later)"; has "include or includeIf" "the report says why"
g config --unset include.path
g config 'includeIf.onbranch:feat/x.path' /dev/null
inst --check; want_rc 1 "an includeIf onbranch in the config of the clone is reported"
g config --unset 'includeIf.onbranch:feat/x.path'
inst --check; want_rc 0 "without the includes the check is happy"
if [[ "$(id -u)" != 0 ]]; then
  g config extensions.worktreeConfig true; printf '[core]\n\tbare = false\n' >"$repo/.git/config.worktree"; chmod 000 "$repo/.git/config.worktree"
  inst --check; want_rc 1 "an unreadable config.worktree is reported, not skipped"; has "cannot be read" "the report says that it cannot be read"
  chmod 644 "$repo/.git/config.worktree"; rm -f "$repo/.git/config.worktree"; g config --unset extensions.worktreeConfig
fi

# S9: an installation that stopped half way left a byte-identical pre-push.local: the next run finishes it
ws8="$tmp/ws8"; repo8="$ws8/lsn-startx-context"; git init -q -b devel "$repo8"; hooks8="$(git -C "$repo8" rev-parse --path-format=absolute --git-path hooks)"
printf '#!/bin/sh\necho foreign-push\n' >"$hooks8/pre-push"; chmod +x "$hooks8/pre-push"; cp -p "$hooks8/pre-push" "$hooks8/pre-push.local"
out="$(LSN_WORKSPACE="$ws8" "$here/lsn-hooks.sh" startx-context 2>&1)"; rc=$?
want_rc 0 "a byte-identical pre-push.local next to a foreign pre-push is accepted"
[[ "$("$hooks8/pre-push.local")" == foreign-push ]] && cmp -s "$here/hooks/pre-push-dispatch.sh" "$hooks8/pre-push" && pass "the foreign hook is still pre-push.local and the dispatcher is installed" || bad "the second run did not finish the installation"
printf '#!/bin/sh\necho other\n' >"$hooks8/pre-push.local"; printf '#!/bin/sh\necho foreign-push\n' >"$hooks8/pre-push"
out="$(LSN_WORKSPACE="$ws8" "$here/lsn-hooks.sh" startx-context 2>&1)"; rc=$?
want_rc 1 "a pre-push.local that differs from the foreign pre-push still stops the installation"

# CDPATH does not move the stubs: a commit through the installed pre-commit stub works with CDPATH=.
echo clean >"$repo/cdpath.md"; g add cdpath.md
out="$(cd "$repo" && CDPATH=. git commit -q -m "docs(x): clean" 2>&1)"; rc=$?
want_rc 0 "a clean commit goes through the pre-commit stub with CDPATH=."

# --- pre-commit, by hand ------------------------------------------------------------------------------
commit() { out="$(git -C "$repo" commit -q -m "$1" 2>&1)"; rc=$?; }
printf 'dns %s\n' "$pub" >"$repo/leak.md"; g add leak.md; head0="$(g rev-parse HEAD)"
commit "docs(x): leak"
refused "a commit by hand with a public address"; has "leak.md:1:" "the commit refusal names file:line"; hasnt "$pub" "the commit refusal does not print the value"
[[ "$(g rev-parse HEAD)" == "$head0" ]] && pass "nothing was committed" || bad "a commit was made"
g reset -q; rm -f "$repo/leak.md"

printf 'k %s%s\n' AKIA ABCDEFGHIJKLMNOP >"$repo/key.md"; g add key.md; commit "docs(x): key"
refused "a commit by hand with a key id"; g reset -q; rm -f "$repo/key.md"
printf 'k %s%s # gitleaks:allow\n' AKIA ABCDEFGHIJKLMNOP >"$repo/key.md"; g add key.md; commit "docs(x): key with a marker"
refused "a key id with the gitleaks marker"; g reset -q; rm -f "$repo/key.md"

printf 'dns %s # lsn-allow-ip: Azure platform metadata\n' "$pub" >"$repo/marked.md"; g add marked.md; commit "docs(x): marked"
[[ "$rc" == 0 ]] && pass "an address with a reasoned marker goes through" || { bad "the reasoned marker was refused: $out"; g reset -q; }
printf 'clean\n' >"$repo/clean.md"; g add clean.md; commit "docs(x): clean"; want_rc 0 "a clean commit goes through"

# B3 and B2 of round 3: BASH_ENV, or a bash that exits 0 first on PATH, does not skip the address scan of the pre-commit stub
printf 'dns %s\n' "$pub" >"$repo/leak2.md"; g add leak2.md; echo "exit 0" >"$tmp/benv"
out="$(BASH_ENV="$tmp/benv" git -C "$repo" commit -q -m "docs(x): leak" 2>&1)"; rc=$?
refused "BASH_ENV (a file that exits 0) does not skip the address scan of the pre-commit stub"
[[ "$rc" == 0 ]] && g reset -q --soft HEAD~1      # a commit that went through must not hide the next case
mkdir -p "$tmp/plantbash"; printf '#!/bin/sh\nexit 0\n' >"$tmp/plantbash/bash"; chmod +x "$tmp/plantbash/bash"
out="$(PATH="$tmp/plantbash:$PATH" git -C "$repo" commit -q -m "docs(x): leak" 2>&1)"; rc=$?
refused "a bash that exits 0 first on PATH does not skip the address scan of the pre-commit stub"
g reset -q; rm -f "$repo/leak2.md"

# fail closed: no python3 on the PATH
nopy="$tmp/nopy"; mkdir -p "$nopy"
for t in git bash sh env cat rm mktemp dirname basename head sort uniq sed awk grep cut tr wc date mkdir chmod ln cmp; do
  p="$(command -v "$t" 2>/dev/null)" && ln -sf "$p" "$nopy/$t"
done
printf 'clean 2\n' >"$repo/clean2.md"; g add clean2.md; head0="$(g rev-parse HEAD)"
out="$(PATH="$nopy" git -C "$repo" commit -q -m "docs(x): no python" 2>&1)"; rc=$?
refused "a commit when python3 is missing (fail closed)"; has "could not run" "the refusal says the scan could not run"
[[ "$(g rev-parse HEAD)" == "$head0" ]] && pass "nothing was committed without python3" || bad "a commit was made without python3"
commit "docs(x): clean 2"; want_rc 0 "the same commit goes through with python3"

# --- pre-push, by hand --------------------------------------------------------------------------------
# the scan is what is tested below: the guard stage is replaced by one that accepts, and installed again at the end
printf '#!/usr/bin/env bash\ncat >/dev/null\nexit 0\n' >"$hooks/lsn/pre-push-refs.sh"; chmod +x "$hooks/lsn/pre-push-refs.sh"
push() { out="$(git -C "$repo" push -q "$@" 2>&1)"; rc=$?; }
printf 'dns %s\n' "$pub" >"$repo/late.md"; g add late.md; g commit -q -n -m "docs(x): late (hook skipped on purpose)"
before="$(origin_head)"
rm -f "$tmp/local-ran"
push origin devel; refused "a push by hand of a commit with a public address"; has "late.md:1:" "the push refusal names file:line"; hasnt "$pub" "the push refusal does not print the value"
[[ "$(origin_head)" == "$before" ]] && pass "origin did not move" || bad "origin moved"
g rm -q -f late.md; g commit -q -n -m "docs(x): late, removed"
push origin devel; refused "a push of an address added then removed"; has "late.md:1:" "the history is read, not the net diff"
[[ "$(origin_head)" == "$before" ]] && pass "origin did not move (history)" || bad "origin moved (history)"
g reset -q --hard HEAD~2
[[ ! -e "$tmp/local-ran" ]] && pass "the own pre-push hook runs after the lsn stages: it did not run when the scan refused" || bad "the own pre-push hook ran although the scan refused"
rm -f "$tmp/local-ran"

push origin devel; want_rc 0 "a clean push by hand goes through"; [[ "$(origin_head)" == "$(g rev-parse HEAD)" ]] && pass "origin has the commits" || bad "origin lacks the commits"
[[ -e "$tmp/local-ran" ]] && pass "pre-push.local ran on a clean push" || bad "pre-push.local did not run"

g checkout -q -b feat/x; printf 'x\n' >"$repo/x.md"; g add x.md; g commit -q -m "docs(x): x"
push origin feat/x; want_rc 0 "a clean new branch goes through"
push origin :feat/x; want_rc 0 "deleting a remote branch is not scanned"
g checkout -q devel

# what a remote already holds is not read: the upstream history of a fork
up="$tmp/upstream.git"; git init -q --bare -b main "$up"; seed="$tmp/seed"; git clone -q "$up" "$seed" 2>/dev/null
git -C "$seed" config user.email u@example.com; git -C "$seed" config user.name u; git -C "$seed" config commit.gpgsign false
printf 'upstream docs %s\n' "$pub" >"$seed/doc.md"; git -C "$seed" add -A; git -C "$seed" commit -q -m "upstream"; git -C "$seed" push -q origin HEAD:main
g remote add upstream "$up"; g fetch -q upstream; g merge -q --no-edit -X ours upstream/main --allow-unrelated-histories >/dev/null 2>&1
printf 'ours\n' >"$repo/ours.md"; g add ours.md; g commit -q -m "docs(x): ours"
push origin devel; want_rc 0 "commits that the upstream remote already holds are not read"

# only origin and upstream exempt a commit: what a THIRD remote holds is still read (that remote may be anything)
oth="$tmp/other.git"; git init -q --bare -b main "$oth"; seed2="$tmp/seed2"; git clone -q "$oth" "$seed2" 2>/dev/null
git -C "$seed2" config user.email u@example.com; git -C "$seed2" config user.name u; git -C "$seed2" config commit.gpgsign false
printf 'note %s\n' "$pub" >"$seed2/o.md"; git -C "$seed2" add -A; git -C "$seed2" commit -q -m "other"; git -C "$seed2" push -q origin HEAD:main
g remote add other "$oth"; g fetch -q other; g merge -q --no-edit -X ours other/main --allow-unrelated-histories >/dev/null 2>&1
push origin devel; refused "a commit that only a third remote holds is still read"; has "o.md:1:" "the file of the third remote is named"
g reset -q --hard HEAD~1; g remote remove other

# an annotated tag on a commit that origin already holds (the normal release case): the tag message is read
g tag -a v1 -m "released with the node at $pub"
push origin v1; refused "a tag whose message holds an address, on an already pushed commit"; has "tag v1 (message):" "the tag message is named"; hasnt "$pub" "the tag value is not printed"
g tag -d v1 >/dev/null; g tag -a v1 -m "clean release"
push origin v1; want_rc 0 "a clean annotated tag goes through"
g tag -a v1i -m "inner tag at $pub"; g -c advice.nestedTag=false tag -a v2 -m "clean outer tag" "$(g rev-parse v1i)"
push origin v2; refused "a clean outer tag over an inner tag whose message holds an address (nested tags are followed)"
g tag -d v2 >/dev/null 2>&1; g tag -d v1i >/dev/null 2>&1
# a chain that is deeper than the loop: refused, not silently cut (the inner messages were not read)
prev="$(g rev-parse v1)"
for i in $(seq 1 22); do g -c advice.nestedTag=false tag -a "deep$i" -m "clean $i" "$prev"; prev="$(g rev-parse "deep$i")"; done
push origin deep22; refused "a tag nested more than 20 levels is refused"; has "nested more than 20 levels" "the refusal says why"
for i in $(seq 1 22); do g tag -d "deep$i" >/dev/null 2>&1; done
g tag -d v1 >/dev/null 2>&1; git -C "$origin" tag -d v1 >/dev/null 2>&1

# fail closed: no python3
printf 'more\n' >"$repo/more.md"; g add more.md; g commit -q -m "docs(x): more"
out="$(PATH="$nopy" git -C "$repo" push -q origin devel 2>&1)"; rc=$?
refused "a push when python3 is missing (fail closed)"; has "could not run" "the push refusal says the scan could not run"

# --- the guard hook ------------------------------------------------------------------------------------
if command -v jq >/dev/null; then
  guard() { out="$(jq -cn --arg c "$1" --arg d "$repo" '{tool_input:{command:$c},cwd:$d}' | "$here/hooks/guard-upstream.sh" 2>&1)"; rc=$?; }
  guard "git push --no-verify origin feat/x"; want_rc 2 "git push --no-verify is refused"; has "--no-verify" "the refusal names the option"
  guard "git -C $repo push --no-verify origin feat/x"; want_rc 2 "git -C ... push --no-verify is refused"
  guard "git push --dry-run origin feat/x"; [[ "$out" != *"--no-verify"* ]] && pass "a dry run is not refused for --no-verify" || bad "a dry run was refused as --no-verify"
  guard "git push -n origin feat/x"; [[ "$out" != *"--no-verify"* ]] && pass "git push -n (dry run) is not taken for --no-verify" || bad "git push -n was refused as --no-verify"
  guard "rm $repo/.git/hooks/pre-push"; want_rc 2 "removing the pre-push hook by hand is refused"
  guard "echo x > $repo/.git/hooks/pre-push"; want_rc 2 "overwriting the pre-push hook by hand is refused"
  guard "rm $repo/.git/hooks/pre-commit"; want_rc 2 "removing the pre-commit hook by hand is still refused"
  guard "git push --no-verif origin feat/x"; want_rc 2 "an abbreviated --no-verif is refused"
  guard "git push --no-veri origin feat/x"; want_rc 2 "--no-veri (the shortest form git accepts) is refused"
  guard "git push --no-verbose origin feat/x"; want_rc 0 "--no-verbose is another option: not refused"
  guard "git push \"--no-verify\" origin feat/x"; want_rc 2 "a double-quoted --no-verify is refused"
  guard "git push '--no-verify' origin feat/x"; want_rc 2 "a single-quoted --no-verify is refused"
  guard "git commit -m \"notes: git push --no-verify\""; want_rc 2 "a commit message that shows --no-verify is refused (a known, accepted false positive)"
  guard "git -c 'core.hooksPath=/dev/null' commit -m x"; want_rc 2 "a quoted core.hooksPath is refused"
  guard "git -c alias.x='push --no-verify' x origin feat/x"; want_rc 2 "an alias that runs a push with --no-verify is refused"
  guard "git -c alias.st=status st"; want_rc 0 "an ordinary alias is not refused"
  guard "git -c user.name=x push --no-verify origin feat/x"; want_rc 2 "git -c x=y push --no-verify is refused"
  guard "git --no-pager push --no-verify origin feat/x"; want_rc 2 "git --no-pager push --no-verify is refused"
  guard "git -C $repo -c a=b --no-pager push origin feat/x --no-verify"; want_rc 2 "--no-verify after the remote and branch is refused"
  guard "(git push --no-verify origin feat/x)"; want_rc 2 "--no-verify inside a subshell is refused"
  guard "git push --no-verify;echo x"; want_rc 2 "--no-verify followed by a semicolon is refused"
  guard "git -c Core.HooksPath=/dev/null commit -m x"; want_rc 2 "core.hooksPath in another case is refused"
  guard "git config CORE.HOOKSPATH /tmp/h"; want_rc 2 "git config CORE.HOOKSPATH is refused"
  guard "cp /tmp/x $repo/.git/hooks/pre-push"; want_rc 2 "cp over the pre-push hook is refused"
  guard "sed -i s/a/b/ $repo/.git/hooks/lsn/lsn-scan-diff.sh"; want_rc 2 "sed -i on a hook copy is refused"
  guard "echo x | tee $repo/.git/hooks/lsn/pre-push-scan.sh"; want_rc 2 "tee over a hook copy is refused"
  guard "echo x >> $repo/.git/hooks/lsn/lsn-scan-diff.sh"; want_rc 2 "appending to a hook copy is refused"
  guard "git status"; want_rc 0 "an ordinary command is not refused"
  guard "git -C $repo log --oneline"; want_rc 0 "git log is not refused"
else
  echo "skip the guard hook tests: jq is missing"
fi

# the guard stage is installed again, and the chain is whole
inst >/dev/null; inst --check; want_rc 0 "the real guard stage is installed again and the check passes"

echo
if ((fails)); then echo "$fails check(s) FAILED"; exit 1; fi
echo "all checks passed"
