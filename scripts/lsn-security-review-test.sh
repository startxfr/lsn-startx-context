#!/usr/bin/env bash
# Tests of lsn-security-review.sh on throwaway repositories: each check must find what it is meant to find, keep
# the checkout untouched, and end with the documented exit code. Offline; needs git, ssh-keygen, gitleaks, go and
# python3. Usage: scripts/lsn-security-review-test.sh
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/lsn-review-test.XXXXXX")"
trap '[[ -n "${KEEP:-}" ]] || rm -rf "$tmp"' EXIT
ws="$tmp/ws" repo="$tmp/ws/lsn-demo" ctx="$tmp/ws/lsn-startx-context"
fails=0 out="" rc=0

g() { git -C "$repo" "$@"; }
commit() { g add -A && g commit -q -S -m "$1"; }
run() { # [options] <range>: sets out and rc
  local range="${*: -1}"
  out="$(LSN_WORKSPACE="$ws" LSN_REVIEW_PATTERNS="$tmp/patterns" "$here/lsn-security-review.sh" --no-fetch "${@:1:$#-1}" demo "$range" 2>&1)"
  rc=$?
}
expect() { if grep -qF -- "$1" <<<"$out"; then echo "ok   $2"; else echo "FAIL $2 (no \"$1\")"; fails=$((fails + 1)); fi; }
refuse() { if grep -qF -- "$1" <<<"$out"; then echo "FAIL $2 (found \"$1\")"; fails=$((fails + 1)); else echo "ok   $2"; fi; }
code() { if [[ "$rc" == "$1" ]]; then echo "ok   exit $1: $2"; else echo "FAIL $2 (exit $rc, want $1)"; fails=$((fails + 1)); fi; }
untouched() {
  if [[ -z "$(g status --porcelain)" && "$(g worktree list | wc -l)" == 1 ]]; then echo "ok   checkout untouched, no worktree left"
  else echo "FAIL the checkout changed or a worktree is left"; fails=$((fails + 1)); fi
}

# The context repository: its origin/main holds the gitleaks configuration.
mkdir -p "$ctx" "$repo"
git -C "$ctx" init -q -b main && cp "$here/../.gitleaks.toml" "$ctx/"
git -C "$ctx" -c user.email=t@example.com -c user.name=t -c commit.gpgsign=false add -A
git -C "$ctx" -c user.email=t@example.com -c user.name=t -c commit.gpgsign=false commit -qm config
git -C "$ctx" update-ref refs/remotes/origin/main HEAD

# The reviewed repository, its commits signed with a throwaway SSH key, so that %G? is G.
ssh-keygen -q -t ed25519 -N '' -f "$tmp/key" >/dev/null
g init -q -b devel
g config user.email test@example.com; g config user.name test
g config gpg.format ssh; g config user.signingkey "$tmp/key.pub"
echo "test@example.com $(cat "$tmp/key.pub")" >"$tmp/allowed"; g config gpg.ssh.allowedSignersFile "$tmp/allowed"
printf 'module demo\n\ngo 1.22\n' >"$repo/go.mod"
printf 'package demo\n\nfunc Guard(n int) bool { return n > 3 }\n\nfunc Loop() {}\n' >"$repo/g.go"
printf 'package demo\n\nimport "testing"\n\nfunc TestGuard(t *testing.T) {\n\tLoop()\n\tif Guard(2) || !Guard(5) {\n\t\tt.Fatal("guard")\n\t}\n}\n' >"$repo/g_test.go"
printf 'a:\n  b: 1\n' >"$repo/conf.yaml"
mkdir -p "$repo/sub"
printf 'package sub\n\nfunc Allow(role string) bool { return role == "admin" }\n' >"$repo/sub/s.go"
printf 'package sub\n\nimport "testing"\n\nfunc TestAllow(t *testing.T) {\n\tif Allow("user") {\n\t\tt.Fatal("user allowed")\n\t}\n}\n' >"$repo/sub/s_test.go"
commit base; g tag base
printf 'safe: 169.254.169.254, 127.0.0.1, 203.0.113.7, fd00:ec2::254, sha256:%064d, a ++ line\n' 0 >"$repo/clean.txt"
commit clean; g tag clean
(umask 077; printf 'my-infra-xyz12\nab12\n' >"$tmp/patterns")

echo "== a clean, signed range"
run base..clean
code 0 "every check passes"
expect "signatures: 1/1 G" "a signed commit is G"
expect "sensitive values: none" "metadata, loopback, documentation addresses and digests are not reported"

echo "== sensitive values, in every commit"
printf 'account 123456789012 and 1234-5678-9012\nip 198.18.7.42.\nv6 2a01:aaaa:bbbb::10\nvpc-0abc1234 arn:aws:iam::123456789012:role/x\nmy-infra-xyz12 and ab12\n' >"$repo/notes.txt"
printf 'aws_access_key_id = %s%s\n' AKIA Z4QXJ7R2LM5NOPQR >"$repo/creds.ini"
commit leaky
g rm -q notes.txt creds.ini && g commit -q -S -m "removed; was on 198.18.7.44"; g tag removed
run clean..removed
code 1 "gitleaks finds the key added then removed"
expect "FAIL] gitleaks" "gitleaks scans every commit"
expect "AWS access key id: AKIA… (20 chars)" "an access key id is masked: type, 4 characters, length"
refuse "Z4QXJ7R2LM5NOPQR" "the key itself is not printed"
expect "AWS account id: 1234… (12 chars)" "an account id is reported although a later commit removed it"
expect "AWS account id: 1234… (14 chars)" "a dashed account id is reported"
expect "IPv4: 198.… (11 chars)" "an IP at the end of a sentence is reported"
expect "IPv6: 2a01" "a global IPv6 is reported"
expect "AWS resource id: vpc-" "a resource id is reported"
expect "local pattern #1 (my-i…)" "a long local pattern is reported, shortened"
expect "local pattern #2" "a short local pattern is reported"
refuse "ab12" "a short local pattern is fully masked"
expect ":notes.txt:2:" "a finding names commit, file and line"
expect "(message):1: IPv4" "a commit message is scanned"
run --show-values clean..removed
code 1 "--show-values does not change the verdict"
expect "IPv4: 198.18.7.42" "--show-values prints the value"

echo "== what gitleaks can be told to ignore"
g reset -q --hard clean
printf 'token = %s%s # gitleaks:allow\n' AKIA Z4QXJ7R2LM5NOPQS >"$repo/allowed.ini"
echo "anything" >"$repo/.gitleaksignore"
commit silenced; g tag silenced
run clean..silenced
code 1 "gitleaks:allow and a .gitleaksignore in the range do not silence gitleaks"
expect "a gitleaks:allow comment" "a new gitleaks:allow is listed"
expect ".gitleaksignore" "a change to .gitleaksignore is listed"

echo "== a .gitleaksignore outside the range cannot silence gitleaks"
fp="$(g rev-parse leaky 2>/dev/null || true)"
g reset -q --hard removed
leakfile="creds.ini"; leakline=1
fingerprint="$(g rev-parse HEAD~1):$leakfile:aws-access-token:$leakline"
echo "$fingerprint" >"$repo/.gitleaksignore"          # untracked, in the working tree
run clean..removed
code 1 "an untracked .gitleaksignore with the real fingerprint does not silence gitleaks"
expect "gitleaks: " "the finding is reported"
expect ":creds.ini:1: " "a gitleaks finding names commit, file and line"
rm -f "$repo/.gitleaksignore"
echo "$fingerprint" >"$repo/.git/.gitleaksignore"     # in the git directory
run clean..removed
code 1 "a .gitleaksignore in the git directory is refused"
expect ".gitleaksignore exists" "the git directory ignore file is named"
rm -f "$repo/.git/.gitleaksignore"
g reset -q --hard clean

echo "== local attributes cannot hide a change"
printf '* -diff\n' >"$repo/.git/info/attributes"
run clean..removed
code 1 "a non-empty \$GIT_DIR/info/attributes is a failure"
expect "info/attributes is not empty" "the attributes file is named"
expect "AWS account id: 1234" "the value scan still reads the change (--text)"
expect "FAIL] gitleaks" "gitleaks still reads the change (--text)"
: >"$repo/.git/info/attributes"
g checkout -q -b attrs clean
printf 'creds.ini -diff\n' >"$repo/.gitattributes" && commit attrs
run clean..attrs
code 3 "a .gitattributes in the range is to judge"
expect ":.gitattributes" "a change to .gitattributes is listed with what silences gitleaks"
g checkout -q devel

echo "== a textconv driver from elsewhere cannot hide a change"
printf '* diff=hide\n' >"$tmp/attrs"
g config core.attributesFile "$tmp/attrs"; g config diff.hide.textconv "sh -c ': >/dev/null'"
run clean..removed
code 1 "a textconv driver does not silence the checks"
expect "FAIL] gitleaks" "gitleaks still reads the change (--no-textconv)"
expect "AWS account id: 1234" "the scan still reads the change (--no-textconv)"
g config --unset core.attributesFile; g config --remove-section diff.hide
g config i18n.logOutputEncoding UTF-16
run clean..removed
expect "(message):1: IPv4" "a UTF-16 log output encoding in the repository does not blind the message scan"
g config --unset i18n.logOutputEncoding

echo "== an altered history is refused"
printf '%s %s\n' "$(g rev-parse removed)" "$(g rev-parse clean)" >"$repo/.git/info/grafts"
run clean..removed
code 1 "grafts are refused"
expect "info/grafts exists" "the grafts file is named"
expect "FAIL] gitleaks" "with grafts, gitleaks still sees the real commits"
rm -f "$repo/.git/info/grafts"
g replace "$(g rev-parse removed)" "$(g rev-parse clean)"
run clean..removed
code 1 "replacement refs are refused"
expect "replacement refs: refs/replace/" "the replacement ref is named"
expect "AWS account id: 1234" "with a replacement ref, the scan still reads the real commits"
expect "FAIL] gitleaks" "with a replacement ref, gitleaks still reads the real commits"
expect "PARTIAL: the history is altered" "results after a history failure are labelled partial"
g replace -d "$(g rev-parse removed)" >/dev/null
g rev-parse base >"$repo/.git/shallow"
run clean..removed
code 1 "a shallow clone is refused"
expect "shallow exists" "the shallow file is named"
rm -f "$repo/.git/shallow"

echo "== a root commit in the range is read"
g checkout -q --orphan orphan
g rm -rqf . >/dev/null
printf 'k %s%s\naccount 123456789012\n' AKIA Z4QXJ7R2LM5NOPQU >"$repo/root.ini" && commit orphanroot
g checkout -q -b withroot clean
g -c commit.gpgsign=true merge -q -S --allow-unrelated-histories -m "merge the orphan" orphan >/dev/null 2>&1
run clean..withroot
g -c log.showRoot=false log -1 >/dev/null
code 1 "a key in an orphan root commit merged into the range fails"
expect "FAIL] gitleaks" "gitleaks reads the root commit"
expect "AWS account id: 1234" "the scan reads the root commit"
g config log.showRoot false
run clean..withroot
expect "FAIL] gitleaks" "log.showRoot=false in the repository changes nothing (gitleaks)"
expect "AWS account id: 1234" "log.showRoot=false in the repository changes nothing (scan)"
g config --unset log.showRoot
g checkout -q devel

echo "== an access key in a path that gitleaks allows is still a failure"
g checkout -q -b binkey clean
printf 'key %s%s\n' AKIA Z4QXJ7R2LM5NOPQT >"$repo/doc.pdf" && commit binkey
run clean..binkey
code 1 "an access key id found by the scan is a failure, whatever its path"
expect "FAIL] AWS access key ids" "the scan reports it as a failure"
g checkout -q devel

echo "== binary files, non-UTF-8 text, a ++ content line"
g reset -q --hard clean
printf '\x00\x01\x02binary' >"$repo/blob.bin"
printf 'caf\xe9 198.18.7.42\n++ not a header 198.18.7.43\n' >"$repo/latin1.txt"
commit odd; g tag odd
run clean..odd
code 3 "findings to judge give exit 3"
expect "binary files" "a binary file is a JUDGE"
expect "latin1.txt:1: IPv4" "a non-UTF-8 line is scanned"
expect "latin1.txt:2: IPv4" "a ++ content line is content, not a header"

echo "== patch-ids after a rebase"
g reset -q --hard clean
g checkout -q -b rebased base
g cherry-pick -S clean >/dev/null
printf 'a:\n    b: 1\n' >"$repo/conf.yaml" && commit reindent
g commit -q -S --allow-empty -m empty
printf 'new\n' >"$repo/new.txt" && commit new
run --base base..clean base..rebased
code 3 "new commits after a rebase are to judge"
expect " = " "a rebased commit matches its patch-id"
expect "patch-ids (verbatim)" "patch-ids are verbatim"
refuse "Traceback" "an empty commit does not crash the patch-id table"
reindent="$(g log -1 --format=%h HEAD~2)"
expect "NEW     $reindent" "a re-indent is a change (verbatim)"
run --base base..rebased base..clean
code 3 "a gone commit is to judge"
expect "GONE" "a commit of the base missing from the range is GONE"
run --base base..clean base..clean
code 0 "the same range as its base is ok"
g checkout -q devel; g reset -q --hard clean

echo "== the patterns file"
chmod 644 "$tmp/patterns"; run base..clean
code 1 "a patterns file readable by others is refused"
chmod 600 "$tmp/patterns"
out="$(LSN_WORKSPACE="$ws" LSN_REVIEW_PATTERNS="$tmp/none" "$here/lsn-security-review.sh" --no-fetch demo base..clean 2>&1)"; rc=$?
code 3 "a missing patterns file is a JUDGE"

echo "== tests and mutations"
printf '%s\t%s\t%s\t%s\t%s\n' \
  caught g.go 'return n > 3' 'return true' ./ \
  survives g.go 'func Loop() {}' 'func Loop() { _ = 0 }' ./ \
  nobuild g.go 'return n > 3' 'return n >' ./ \
  timeout g.go 'func Loop() {}' 'func Loop() { for {} }' ./ \
  modbreak go.mod 'go 1.22' 'go one' ./ \
  empty g.go 'func Guard(n int) bool { return n > 3 }' '' ./ \
  absent g.go 'not in the file' x ./ \
  subpkg sub/s.go 'return role == "admin"' 'return true' ./sub \
  literal g.go 'func Loop() {}' 'func Loop() { _ = "a\\\\nb" }' ./ >"$tmp/m.tsv"
printf 'last\tg.go\treturn n > 3\treturn false\t./' >>"$tmp/m.tsv"   # no newline at the end
run --tests --timeout 20 --mutations "$tmp/m.tsv" base..clean
code 1 "a run with surviving or inconclusive mutations fails"
expect "go test (2 packages, 0 excluded" "the tests run in a clean environment"
expect "caught: caught (TestGuard)" "a mutation that breaks the guard is caught by a named test"
expect "caught: last" "the last line without a newline is read"
expect "mutation survives: SURVIVED" "a mutation that no test sees survives"
expect "mutation nobuild: INCONCLUSIVE (build" "a build failure is inconclusive, not caught"
expect "mutation timeout: INCONCLUSIVE (timeout" "a timeout is inconclusive, not caught"
expect "mutation modbreak: INCONCLUSIVE" "a broken go.mod is inconclusive, not caught"
expect "mutation empty: INCONCLUSIVE (build" "an empty new text is kept as a field (here it breaks the build)"
expect "mutation absent: INCONCLUSIVE (the old text is absent" "an absent old text is inconclusive"
expect "caught: subpkg (TestAllow)" "a mutation in a subpackage runs the tests of that package"
expect "mutation literal: SURVIVED" "a literal backslash-n is kept (\\\\n)"
untouched

echo "== a failing test in a subpackage"
g checkout -q -b subfail clean
printf 'package sub\n\nimport "testing"\n\nfunc TestBad(t *testing.T) { t.Fatal("bad") }\n' >"$repo/sub/bad_test.go" && commit subfail
run --tests base..subfail
code 1 "a failing test in a subpackage fails --tests"
expect "fail-test: TestBad" "the failing subpackage test is named"
g checkout -q devel

echo "== a broken baseline"
g checkout -q -b broken clean
printf 'package demo\n\nimport "testing"\n\nfunc TestBroken(t *testing.T) { t.Fatal("always") }\n' >"$repo/b_test.go" && commit broken
printf 'harmless\tg.go\tfunc Loop() {}\tfunc Loop() { _ = 1 }\t./\n' >"$tmp/h.tsv"
run --mutations "$tmp/h.tsv" base..broken
code 1 "a failing baseline is a failure"
expect "baseline of ./ does not pass" "a failing baseline makes its mutations inconclusive"
refuse "caught: harmless" "a harmless mutation is not caught against a failing baseline"
g checkout -q devel

echo "== mutations cannot write outside the worktree"
ln -s g.go "$repo/link.txt"; commit link; g tag link
printf 'abs\t%s\treturn n > 3\treturn true\t./\n' "$repo/g.go" >"$tmp/abs.tsv"
run --mutations "$tmp/abs.tsv" base..link
code 2 "an absolute path is a usage error"
printf 'up\t../lsn-demo/g.go\treturn n > 3\treturn true\t./\n' >"$tmp/up.tsv"
run --mutations "$tmp/up.tsv" base..link
code 2 "a path with .. is a usage error"
printf 'sym\tlink.txt\treturn n > 3\treturn true\t./\n' >"$tmp/sym.tsv"
run --mutations "$tmp/sym.tsv" base..link
code 1 "a symlink target is a failure"
expect "not a regular file inside the worktree" "a symlink is not followed"
printf 'all\tg.go\treturn n > 3\treturn true\t./...\n' >"$tmp/all.tsv"
run --mutations "$tmp/all.tsv" base..link
code 2 "a package with ... is a usage error (it could reach the end-to-end suites)"
printf 'gitdir\t.git/config\tbare\tx\t./\n' >"$tmp/gitdir.tsv"
run --mutations "$tmp/gitdir.tsv" base..link
code 2 "a target inside .git is a usage error"
printf 'e2e\tg.go\treturn n > 3\treturn true\t./test/e2e\n' >"$tmp/e2e.tsv"
run --mutations "$tmp/e2e.tsv" base..link
code 2 "a mutation in an end-to-end package is a usage error"
printf 'flag\tg.go\treturn n > 3\treturn true\t-exec=/bin/false\n' >"$tmp/flag.tsv"
run --mutations "$tmp/flag.tsv" base..link
code 2 "a package that is not ./ is a usage error"
untouched

echo "== another run's worktree is never pruned"
live="$(mktemp -d "${TMPDIR:-/tmp}/lsn-review.XXXXXX")"; rmdir "$live"
dead="$(mktemp -d "${TMPDIR:-/tmp}/lsn-review.XXXXXX")"; rmdir "$dead"
reason() { echo "lsn-security-review host=$(uname -n) pidns=$(readlink /proc/self/ns/pid) pid=$1 start=$(awk '{print $22}' "/proc/$1/stat" 2>/dev/null || echo gone)"; }
sleep 300 & keeper=$!
livereason="$(reason "$keeper")"
true & gonepid=$!; wait "$gonepid"
g worktree add -q --detach --lock --reason "$livereason" "$live" clean
g worktree add -q --detach --lock --reason "lsn-security-review host=$(uname -n) pidns=$(readlink /proc/self/ns/pid) pid=$gonepid start=1" "$dead" clean
elsewhere="$(mktemp -d "${TMPDIR:-/tmp}/lsn-review.XXXXXX")"; rmdir "$elsewhere"
g worktree add -q --detach --lock --reason "lsn-security-review host=another-host pidns=$(readlink /proc/self/ns/pid) pid=$gonepid start=1" "$elsewhere" clean
reused="$(mktemp -d "${TMPDIR:-/tmp}/lsn-review.XXXXXX")"; rmdir "$reused"
g worktree add -q --detach --lock --reason "lsn-security-review host=$(uname -n) pidns=$(readlink /proc/self/ns/pid) pid=$keeper start=1" "$reused" clean
outside="$tmp/outside/lsn-review.out"; mkdir -p "$tmp/outside"
g worktree add -q --detach --lock --reason "lsn-security-review host=$(uname -n) pidns=$(readlink /proc/self/ns/pid) pid=$gonepid start=1" "$outside" clean
cp "$tmp/m.tsv" "$tmp/one.tsv"; printf 'caught\tg.go\treturn n > 3\treturn true\t./\n' >"$tmp/one.tsv"
run --mutations "$tmp/one.tsv" base..clean
code 0 "a run with another run's worktree registered still passes"
if g worktree list | grep -qF "$live"; then echo "ok   a live run's worktree is kept"; else echo "FAIL a live run's worktree was pruned"; fails=$((fails + 1)); fi
if g worktree list | grep -qF "$dead"; then echo "FAIL a dead run's worktree is left"; fails=$((fails + 1)); else echo "ok   a dead run's worktree is pruned"; fi
if g worktree list | grep -qF "$elsewhere"; then echo "ok   a lock from another host is never judged dead"; else echo "FAIL a lock from another host was pruned"; fails=$((fails + 1)); fi
if g worktree list | grep -qF "$reused"; then echo "FAIL a lock whose pid was reused (other start time) is left"; fails=$((fails + 1)); else echo "ok   a lock whose pid now belongs to another process is pruned"; fi
if g worktree list | grep -qF "$outside"; then echo "ok   a dead lock outside the temporary folder is never removed"; else echo "FAIL a worktree outside the temporary folder was removed"; fails=$((fails + 1)); fi
kill "$keeper" 2>/dev/null; wait "$keeper" 2>/dev/null
for w in "$live" "$elsewhere" "$outside"; do g worktree unlock "$w"; g worktree remove --force "$w"; done

echo "== SIGTERM cleans up"
g checkout -q -b slow clean
printf 'package demo\n\nimport (\n\t"testing"\n\t"time"\n)\n\nfunc TestSlow(t *testing.T) { time.Sleep(60 * time.Second) }\n' >"$repo/slow_test.go" && commit slow
LSN_WORKSPACE="$ws" LSN_REVIEW_PATTERNS="$tmp/patterns" "$here/lsn-security-review.sh" --no-fetch --tests demo base..slow >/dev/null 2>&1 &
pid=$!
for _ in $(seq 1 60); do g worktree list | grep -q lsn-review. && break; sleep 0.5; done
sleep 2; kill -TERM "$pid"; wait "$pid"; rc=$?
code 1 "SIGTERM ends the run with a failure"
left="$(find "${TMPDIR:-/tmp}" -maxdepth 1 -newer "$tmp/key" \( -name 'lsn-review-tmp.*' -o -name 'lsn-review-home.*' \) -user "$(id -u)" 2>/dev/null | wc -l)"
if [[ "$left" == 0 ]]; then echo "ok   no temporary directory is left after SIGTERM"; else echo "FAIL $left temporary directories left"; fails=$((fails + 1)); fi
# A second TERM right after the first must not skip the killing of the tests.
LSN_WORKSPACE="$ws" LSN_REVIEW_PATTERNS="$tmp/patterns" "$here/lsn-security-review.sh" --no-fetch --tests demo base..slow >/dev/null 2>&1 &
pid2=$!
for _ in $(seq 1 120); do pgrep -f '[/]demo[.]test( |$)' >/dev/null && break; sleep 0.5; done
kill -TERM "$pid2"; kill -TERM "$pid2" 2>/dev/null; wait "$pid2"
alive=1; for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -f '[/]demo[.]test( |$)' >/dev/null || { alive=0; break; }; sleep 0.5; done
if ((alive)); then echo "FAIL a test binary outlived the run"; fails=$((fails + 1)); else echo "ok   no test binary outlives the run"; fi
g checkout -q devel
untouched

echo "== usage"
run --timeout 0 base..clean
code 2 "--timeout 0 is a usage error"
printf 'bad\xff\tg.go\tx\ty\t./\n' >"$tmp/latin.tsv"
run --mutations "$tmp/latin.tsv" base..clean
code 2 "a mutation file that is not UTF-8 is a usage error"
run base..
code 2 "an open range is a usage error"
run nosuchref..clean
code 2 "an unknown ref is a usage error"
out="$("$here/lsn-security-review.sh" --nope 2>&1)"; rc=$?
code 2 "an unknown option is a usage error"

if ((fails)); then echo "$fails test(s) failed"; exit 1; fi
echo "all tests passed"
