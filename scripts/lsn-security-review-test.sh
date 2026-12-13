#!/usr/bin/env bash
# Tests of lsn-security-review.sh on a throwaway repository: each check must report what it is meant to find.
# Offline; needs git, gitleaks, go and python3. Usage: scripts/lsn-security-review-test.sh
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/lsn-review-test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
ws="$tmp/ws" repo="$tmp/ws/lsn-demo"
mkdir -p "$ws/lsn-startx-context" "$repo"
cp "$here/../.gitleaks.toml" "$ws/lsn-startx-context/"
git -C "$repo" init -q -b devel
git -C "$repo" config user.email test@example.com
git -C "$repo" config user.name test
git -C "$repo" config commit.gpgsign false
printf 'module demo\n\ngo 1.22\n' >"$repo/go.mod"
printf 'package demo\n\nfunc Guard(n int) bool { return n > 3 }\n' >"$repo/g.go"
printf 'package demo\n\nimport "testing"\n\nfunc TestGuard(t *testing.T) {\n\tif Guard(2) || !Guard(5) {\n\t\tt.Fatal("guard")\n\t}\n}\n' >"$repo/g_test.go"
git -C "$repo" add -A && git -C "$repo" commit -qm base && git -C "$repo" tag base
printf 'safe text, 169.254.169.254 and 127.0.0.1 and a digest sha256:%064d\n' 0 >"$repo/clean.txt"
git -C "$repo" add -A && git -C "$repo" commit -qm clean && git -C "$repo" tag clean
printf 'account 123456789012\nip 203.0.113.7\nvpc-0abc1234 arn:aws:iam::x\nmy-infra-xyz12\n' >"$repo/notes.txt"
# A fake access key, assembled here so that this file itself holds no key-shaped string (ADR-0018 hook).
printf 'aws_access_key_id = %s%s\n' AKIA Z4QXJ7R2LM5NOPQR >"$repo/creds.ini"
git -C "$repo" add -A && git -C "$repo" commit -qm leaky
echo "my-infra-xyz12" >"$tmp/patterns"
printf '%s\t%s\t%s\t%s\t%s\n' \
  caught g.go 'return n > 3' 'return true' ./ \
  missing g.go 'not in the file' x ./ \
  survives g.go 'package demo\n' 'package demo\n\n// a comment\n' ./ \
  nobuild g.go 'return n > 3' 'return n >' ./ >"$tmp/mutations.tsv"

run() { # [options] <range>
  local range="${*: -1}"
  LSN_WORKSPACE="$ws" LSN_REVIEW_PATTERNS="$tmp/patterns" "$here/lsn-security-review.sh" --no-fetch "${@:1:$#-1}" demo "$range" 2>&1 || true
}
fails=0
expect() { # <output> <substring> <what>
  if grep -qF -- "$2" <<<"$1"; then echo "ok   $3"; else echo "FAIL $3 (no \"$2\")"; fails=$((fails + 1)); fi
}
refuse() { # <output> <substring> <what>
  if grep -qF -- "$2" <<<"$1"; then echo "FAIL $3 (found \"$2\")"; fails=$((fails + 1)); else echo "ok   $3"; fi
}

out="$(run base..clean)"
expect "$out" "FAIL signatures" "an unsigned commit fails the signature check"
expect "$out" "sensitive values: none" "metadata addresses, loopback and digests are not reported"
refuse "$out" "FAIL gitleaks" "a clean commit passes gitleaks"

out="$(run base..devel)"
expect "$out" "FAIL gitleaks" "gitleaks finds the access key"
expect "$out" "AWS access key id: AKIA" "an access key id is reported"
expect "$out" "AWS account id: 123456789012" "an account id is reported"
expect "$out" "IPv4: 203.0.113.7" "a public IP is reported"
expect "$out" "AWS resource id: vpc-0abc1234" "a resource id is reported"
expect "$out" "ARN: arn:aws:iam:" "an ARN is reported"
expect "$out" "local pattern: my-i" "a string of the local pattern file is reported, shortened"
refuse "$out" "my-infra-xyz12" "the local pattern itself is never printed"

out="$(run --tests --mutations "$tmp/mutations.tsv" base..devel)"
expect "$out" "go test ./...: ok" "the tests run in a worktree"
expect "$out" "caught: caught" "a mutation that breaks the guard is caught"
expect "$out" "mutation missing: INCONCLUSIVE (NOTFOUND" "a mutation whose text is absent is inconclusive"
expect "$out" "mutation survives: SURVIVED" "a mutation that no test sees survives"
expect "$out" "mutation nobuild: INCONCLUSIVE (build failed" "a mutation that does not compile is inconclusive"
[[ -z "$(git -C "$repo" status --porcelain)" ]] && echo "ok   the checkout is left untouched" || { echo "FAIL the checkout changed"; fails=$((fails + 1)); }
[[ "$(git -C "$repo" worktree list | wc -l)" == 1 ]] && echo "ok   the worktree is removed" || { echo "FAIL a worktree is left"; fails=$((fails + 1)); }

git -C "$repo" checkout -q -b rebased base
git -C "$repo" cherry-pick clean >/dev/null
printf 'new\n' >"$repo/new.txt" && git -C "$repo" add -A && git -C "$repo" commit -qm new
out="$(run --base base..clean base..rebased)"
expect "$out" "= " "a rebased commit matches its patch-id"
expect "$out" "NEW " "a new commit is listed as to read"

if ((fails)); then echo "$fails test(s) failed"; exit 1; fi
echo "all tests passed"
