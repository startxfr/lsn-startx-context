#!/usr/bin/env bash
# Tests that a script of this repository does not fail on a pipe closed early (SIGPIPE under pipefail, exit 141):
# lsn-progress.sh with more than 30 "other" commits and with a document that repeats a field, and the registry
# lookup of lib.sh with a long forks.tsv. Throwaway repository, offline.
# Usage: scripts/lsn-progress-test.sh
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/lsn-progress-test.XXXXXX")"
trap '[[ -n "${KEEP:-}" ]] || rm -rf "$tmp"' EXIT
fails=0 out="" rc=0

pass() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }
want_rc() { [[ "$rc" == "$1" ]] && pass "exit $1: $2" || bad "$2 (exit $rc, want $1)"; }

repo="$tmp/ctx"
mkdir -p "$repo/scripts" "$repo/docs/adr" "$repo/docs/wp"
cp "$here/lib.sh" "$here/lsn-progress.sh" "$repo/scripts/"
g() { git -C "$repo" "$@"; }
git init -q -b devel "$repo"
g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
printf '# ADR-0001: first\n\n- Status: accepted\n- Date: 2026-01-01\n' >"$repo/docs/adr/ADR-0001-first.md"
printf '# WP-0001: first\n\n- Status: ready\n- Owner: someone\n- Created: 2026-01-01 · Updated: 2026-01-02\n\n- [x] one\n- [ ] two\n' >"$repo/docs/wp/WP-0001-first.md"
printf 'x\n' >"$repo/forks.tsv"
g add -A; g commit -q -m "docs: base"
(cd "$repo" && scripts/lsn-progress.sh --save --no-changes >/dev/null 2>&1) || bad "the baseline could not be saved"

# 1. more than 30 commits outside docs/adr and docs/wp since the baseline: the listing is cut at 30, the exit is 0
# (long subjects: the listing is far above the capacity of a pipe, so a reader that quits early kills the writer every time)
pad="$(head -c 3000 /dev/zero | tr '\0' x)"
for i in $(seq 1 40); do echo "$i" >"$repo/other.txt"; g add -A; g commit -q -m "chore: change $i $pad"; done
out="$(cd "$repo" && scripts/lsn-progress.sh 2>&1)"; rc=$?
want_rc 0 "40 other commits since the baseline"
n="$(awk '/^== other commits/ { on=1; next } on && /^  [0-9a-f]{7,} / { c++ } END { print c+0 }' <<<"$out")"
[[ "$n" == 30 ]] && pass "the listing of other commits is cut at 30" || bad "the listing has $n commits, want 30"

# 2. a document that repeats a field thousands of times: the first value is read and the inventory still succeeds
#    (regression of the value only: errexit is off inside the command substitution, so the old pipe was harmless here)
{ printf '# WP-0002: repeated\n\n'; for _ in $(seq 1 50000); do printf -- '- Status: first-value\n'; done; } >"$repo/docs/wp/WP-0002-repeated.md"
g add -A; g commit -q -m "docs(wp): repeated field"
out="$(cd "$repo" && scripts/lsn-progress.sh --no-changes 2>&1)"; rc=$?
want_rc 0 "a field repeated 50000 times"
grep -qE '^WP-0002 +first-value ' <<<"$out" && pass "the first value of the field is the one read" || bad "WP-0002 status is not first-value"

# 3. the registry lookup of lib.sh with a long forks.tsv: a name found at the first row, and one that is not there
{ printf 'lsn-first\tsuitenumerique/first\tstartxfr/lsn-first\tmain\n'; for i in $(seq 1 20000); do printf 'lsn-r%s\tsuitenumerique/r%s\tstartxfr/lsn-r%s\tmain\n' "$i" "$i" "$i"; done; } >"$repo/forks.tsv"
(cd "$repo" && source scripts/lib.sh && lsn_is_registered lsn-first); rc=$?
want_rc 0 "lsn_is_registered finds the first of 20001 rows"
(cd "$repo" && source scripts/lib.sh && lsn_is_registered lsn-missing); rc=$?
want_rc 1 "lsn_is_registered reports a missing name"

((fails == 0)) && echo "all passed" || { echo "$fails failed"; exit 1; }
