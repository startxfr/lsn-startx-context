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
g rm -q notes.txt creds.ini && commit removed; g tag removed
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
run --show-values clean..removed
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
expect " = " "a rebased commit matches its patch-id"
expect "patch-ids (verbatim)" "patch-ids are verbatim"
refuse "Traceback" "an empty commit does not crash the patch-id table"
reindent="$(g log -1 --format=%h HEAD~2)"
expect "NEW     $reindent" "a re-indent is a change (verbatim)"
run --base base..rebased base..clean
expect "GONE" "a commit of the base missing from the range is GONE"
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
  absent g.go 'not in the file' x ./ >"$tmp/m.tsv"
printf 'last\tg.go\treturn n > 3\treturn false\t./' >>"$tmp/m.tsv"   # no newline at the end
run --tests --timeout 20 --mutations "$tmp/m.tsv" base..clean
code 1 "a run with surviving or inconclusive mutations fails"
expect "go test ./...: ok" "the tests run in a clean environment"
expect "caught: caught (TestGuard)" "a mutation that breaks the guard is caught by a named test"
expect "caught: last" "the last line without a newline is read"
expect "mutation survives: SURVIVED" "a mutation that no test sees survives"
expect "mutation nobuild: INCONCLUSIVE (build" "a build failure is inconclusive, not caught"
expect "mutation timeout: INCONCLUSIVE (timeout" "a timeout is inconclusive, not caught"
expect "mutation modbreak: INCONCLUSIVE" "a broken go.mod is inconclusive, not caught"
expect "mutation empty: INCONCLUSIVE (build" "an empty new text is kept as a field (here it breaks the build)"
expect "mutation absent: INCONCLUSIVE (the old text is absent" "an absent old text is inconclusive"
untouched

echo "== a broken baseline"
g checkout -q -b broken clean
printf 'package demo\n\nimport "testing"\n\nfunc TestBroken(t *testing.T) { t.Fatal("always") }\n' >"$repo/b_test.go" && commit broken
printf 'harmless\tg.go\tfunc Loop() {}\tfunc Loop() { _ = 1 }\t./\n' >"$tmp/h.tsv"
run --mutations "$tmp/h.tsv" base..broken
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
expect "not a regular file inside the worktree" "a symlink is not followed"
printf 'flag\tg.go\treturn n > 3\treturn true\t-exec=/bin/false\n' >"$tmp/flag.tsv"
run --mutations "$tmp/flag.tsv" base..link
code 2 "a package that is not ./ is a usage error"
untouched

echo "== usage"
run base..
code 2 "an open range is a usage error"
run nosuchref..clean
code 2 "an unknown ref is a usage error"
out="$("$here/lsn-security-review.sh" --nope 2>&1)"; rc=$?
code 2 "an unknown option is a usage error"

if ((fails)); then echo "$fails test(s) failed"; exit 1; fi
echo "all tests passed"
