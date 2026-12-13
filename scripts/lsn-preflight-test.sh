#!/usr/bin/env bash
# Tests of lsn-preflight.sh on a throwaway repository and fake oc, aws and podman commands: each check reports OK,
# FAIL or SKIP, nothing secret is printed, and an agent session never calls AWS or Quay. Offline.
# Usage: scripts/lsn-preflight-test.sh
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/lsn-preflight-test.XXXXXX")"
trap '[[ -n "${KEEP:-}" ]] || rm -rf "$tmp"' EXIT
fails=0 out="" rc=0

pass() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }
want_rc() { [[ "$rc" == "$1" ]] && pass "exit $1: $2" || bad "$2 (exit $rc, want $1)"; }
has() { grep -qF -- "$1" <<<"$out" && pass "$2" || bad "$2 (no \"$1\")"; }
hasnt() { grep -qF -- "$1" <<<"$out" && bad "$2 (found \"$1\")" || pass "$2"; }

ws="$tmp/ws" repo="$tmp/ws/lsn-startx-context" origin="$tmp/github.com/startxfr/lsn-startx-context.git"
mkdir -p "$ws" "$origin"
git init -q --bare -b devel "$origin"
git init -q -b devel "$repo"
g() { git -C "$repo" "$@"; }
g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
g remote add origin "$origin"
echo base >"$repo/base.md"; g add -A; g commit -q -m "chore: base"; g push -q origin devel
origin_head() { git -C "$origin" rev-parse devel; }

bin="$tmp/bin"; mkdir -p "$bin"; log="$tmp/calls.log"; : >"$log"
cat >"$bin/oc" <<EOF
#!/usr/bin/env bash
echo "oc KUBECONFIG=\${KUBECONFIG:-unset} \$*" >>"$log"
[[ "\$*" == *whoami* ]] && { echo kube:admin; exit 0; }
exit 1
EOF
cat >"$bin/aws" <<EOF
#!/usr/bin/env bash
echo "aws \$*" >>"$log"
[[ -n "\${FAKE_AWS_FAIL:-}" ]] && exit 1
echo '{"Account": "123456789012", "Arn": "arn:aws:iam::123456789012:user/fake"}'
EOF
cat >"$bin/podman" <<EOF
#!/usr/bin/env bash
echo "podman \$*" >>"$log"
[[ -n "\${FAKE_PODMAN_FAIL:-}" ]] && exit 1
echo robotuser
EOF
chmod +x "$bin"/*
ssh-keygen -q -t ed25519 -N '' -f "$tmp/key" >/dev/null
kc="$tmp/kubeconfig"; echo "apiVersion: v1" >"$kc"
pf() { out="$(env -u CLAUDECODE -u SSH_AUTH_SOCK PATH="$bin:$PATH" LSN_WORKSPACE="$ws" LSN_PREFLIGHT_KUBECONFIG="$kc" "$here/lsn-preflight.sh" "$@" 2>&1)"; rc=$?; }
calls() { grep -c -- "^$1 " "$log" || true; }

g config gpg.format ssh; g config user.signingkey "$tmp/key"          # a private key file
pf --no-fetch; want_rc 0 "a good state passes"
has "OK    lsn-startx-context: git signing key" "the signing key is found"
has "git push --dry-run devel accepted" "the dry-run push is accepted"
has "OK    oc whoami on the SNO" "oc whoami is reported"
has "SKIP  aws sts get-caller-identity" "aws is skipped without the flag"
has "SKIP  podman login" "podman is skipped without the flag"
[[ "$(calls aws)$(calls podman)" == "00" ]] && pass "aws and podman were not called" || bad "aws or podman was called"
grep -q "KUBECONFIG=$kc .*whoami" "$log" && pass "oc ran with the kubeconfig of the SNO only" || bad "oc did not run with the given kubeconfig"
hasnt "$origin" "the remote URL is not printed"
hasnt "github.com" "no remote host is printed"

# the dry run sends nothing
printf 'local only\n' >"$repo/pending.md"; g add -A; g commit -q -m "docs(x): pending"
before="$(origin_head)"
pf --no-fetch; want_rc 0 "a pending local commit is a normal state"; has "to push: 1" "the pending commit is counted"
[[ "$(origin_head)" == "$before" ]] && pass "the dry run sent nothing" || bad "the dry run pushed"

pf --no-fetch --with-aws --with-quay; want_rc 0 "the person runs the aws and quay checks"
has "OK    aws sts get-caller-identity" "aws is reported OK"; has "OK    podman login --get-login quay.io" "podman is reported OK"
hasnt "123456789012" "the account id is never printed"; hasnt "robotuser" "the registry user is never printed"
hasnt "arn:aws" "the ARN is never printed"
FAKE_AWS_FAIL=1 pf --no-fetch --with-aws; want_rc 1 "a failing aws check fails the run"; has "FAIL  aws sts get-caller-identity" "aws is reported FAIL"
FAKE_PODMAN_FAIL=1 pf --no-fetch --with-quay; want_rc 1 "a failing quay login fails the run"; has "FAIL  podman login" "podman is reported FAIL"

: >"$log"
out="$(CLAUDECODE=1 env -u SSH_AUTH_SOCK PATH="$bin:$PATH" LSN_WORKSPACE="$ws" LSN_PREFLIGHT_KUBECONFIG="$kc" "$here/lsn-preflight.sh" --no-fetch --all 2>&1)"; rc=$?
want_rc 0 "inside a Claude Code session the person-only checks are skipped, not failed"
has "SKIP  aws sts get-caller-identity (a Claude Code session never calls it" "the skip says why"
[[ "$(calls aws)$(calls podman)" == "00" ]] && pass "an agent session never called aws or podman" || bad "aws or podman was called in an agent session"

pf --no-fetch >/dev/null; LSN_PREFLIGHT_KUBECONFIG="$HOME/.kube/config" out="$(env -u CLAUDECODE PATH="$bin:$PATH" LSN_WORKSPACE="$ws" LSN_PREFLIGHT_KUBECONFIG="$HOME/.kube/config" "$here/lsn-preflight.sh" --no-fetch 2>&1)"; rc=$?
want_rc 1 "~/.kube/config is refused"; has "FAIL  oc whoami: refused" "the refusal is explicit"

g config user.signingkey "$tmp/key.pub"      # a public key: it must be loaded in the agent
pf --no-fetch; want_rc 1 "a public key that is not in the agent fails"; has "not loaded in the agent" "the failure says why"
# the same key, loaded in a throwaway agent: found
eval "$(ssh-agent -s -a "$tmp/agent.sock")" >/dev/null; agent_pid=$SSH_AGENT_PID; trap 'kill "$agent_pid" 2>/dev/null; [[ -n "${KEEP:-}" ]] || rm -rf "$tmp"' EXIT
ssh-add -q "$tmp/key" 2>/dev/null
out="$(env -u CLAUDECODE PATH="$bin:$PATH" LSN_WORKSPACE="$ws" LSN_PREFLIGHT_KUBECONFIG="$kc" "$here/lsn-preflight.sh" --no-fetch 2>&1)"; rc=$?
want_rc 0 "a public key loaded in the agent passes"; has "loaded in the agent" "the loaded key is found"
g config --unset user.signingkey
pf --no-fetch; want_rc 1 "no signing key fails"
g config user.signingkey "$tmp/key"

git -C "$repo" remote set-url origin "$tmp/does-not-exist.git"
pf --no-fetch; want_rc 1 "an unreachable remote fails the dry run"; has "FAIL  lsn-startx-context: git push --dry-run devel refused" "the dry run is reported FAIL"
hasnt "does-not-exist" "the remote URL is not printed on failure"
git -C "$repo" remote set-url origin "$origin"

pf --repo nowhere --no-fetch; want_rc 1 "a repository that is not cloned fails"
pf --help; want_rc 0 "--help"

echo
if ((fails)); then echo "$fails check(s) FAILED"; exit 1; fi
echo "all checks passed"
