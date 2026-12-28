#!/usr/bin/env bash
# Tests of the list of upstream organisations: `gristlabs` is one of them (ADR-0028), so that lsn-fork.sh accepts a fork
# of gristlabs/grist-core and that every protection of suitenumerique and suiteterritoriale covers it. Offline: the gh
# command of the fork test is a stub that records its calls and fails. Usage: scripts/lsn-upstream-orgs-test.sh
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/lsn-orgs-test.XXXXXX")"
trap '[[ -n "${KEEP:-}" ]] || rm -rf "$tmp"' EXIT
fails=0 out="" rc=0

pass() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }
want_rc() { [[ "$rc" == "$1" ]] && pass "exit $1: $2" || bad "$2 (exit $rc, want $1)"; }
has() { grep -qF -- "$1" <<<"$out" && pass "$2" || bad "$2 (no \"$1\")"; }
hasnt() { grep -qF -- "$1" <<<"$out" && bad "$2 (found \"$1\")" || pass "$2"; }

# --- the list of lib.sh ------------------------------------------------------------------------------
is_org() { (source "$here/lib.sh"; lsn_is_upstream_org "$1"); }
for o in suitenumerique suiteterritoriale gristlabs numerique-gouv; do is_org "$o" && pass "$o is an upstream organisation" || bad "$o is not in the list"; done
for o in startxfr acme gristlabs-fork xgristlabs Gristlabs ""; do is_org "$o" && bad "'$o' must not be an upstream organisation" || pass "'$o' is not an upstream organisation"; done

# --- the pre-push guard embeds the same list (it runs from .git/hooks/lsn, where lib.sh is not) -------------------------------------
hook_orgs="$(sed -n 's/^upstream_orgs=(\(.*\))$/\1/p' "$here/hooks/pre-push-refs.sh")"
lib_orgs="$(source "$here/lib.sh"; echo "${LSN_UPSTREAM_ORGS[*]}")"
[[ -n "$hook_orgs" && "$hook_orgs" == "$lib_orgs" ]] && pass "the list of the pre-push guard equals LSN_UPSTREAM_ORGS" || bad "the list of the pre-push guard ($hook_orgs) differs from LSN_UPSTREAM_ORGS ($lib_orgs)"

# --- lsn-fork.sh: the owner check ----------------------------------------------------------------------
bin="$tmp/bin"; mkdir -p "$bin"; log="$tmp/gh.log"; : >"$log"
printf '#!/usr/bin/env bash\necho "$*" >>"%s"\nexit 1\n' "$log" >"$bin/gh"; chmod +x "$bin/gh"
fork() { out="$(PATH="$bin:$PATH" LSN_WORKSPACE="$tmp/ws" "$here/lsn-fork.sh" "$1" 2>&1)"; rc=$?; }
fork acme/widgets; want_rc 1 "a fork of an owner outside the list is refused"; has "is not an upstream organisation" "the refusal says why"
[[ ! -s "$log" ]] && pass "nothing was asked of GitHub for it" || bad "gh was called for a refused owner"
fork gristlabs/grist-core; hasnt "is not an upstream organisation" "gristlabs/grist-core passes the owner check"
grep -q 'fork' "$log" && bad "a fork was started (the stub gh must fail first)" || pass "no fork was created by the test"

# --- the guard hook --------------------------------------------------------------------------------------
if command -v jq >/dev/null; then
  guard() { out="$(jq -cn --arg c "$1" --arg d "$tmp" '{tool_input:{command:$c},cwd:$d}' | "$here/hooks/guard-upstream.sh" 2>&1)"; rc=$?; }
  # writes to gristlabs are refused, like the writes to the two other organisations
  guard "git push https://github.com/gristlabs/grist-core.git feat/x"; want_rc 2 "a push to a gristlabs URL is refused"
  guard "git push git@github.com:gristlabs/grist-core.git feat/x"; want_rc 2 "a push to a gristlabs ssh URL is refused"
  guard "git -C /tmp/x push https://github.com/gristlabs/grist-core main"; want_rc 2 "git -C ... push to gristlabs is refused"
  guard "gh issue create --repo gristlabs/grist-core --title x"; want_rc 2 "a gh issue create on gristlabs is refused"
  guard "gh api -X POST repos/gristlabs/grist-core/issues -f title=x"; want_rc 2 "a gh api POST on gristlabs is refused"
  guard "gh api --method DELETE repos/gristlabs/grist-core/issues/1"; want_rc 2 "a gh api DELETE on gristlabs is refused"
  guard "gh repo sync gristlabs/grist-core"; want_rc 2 "a gh repo sync on gristlabs is refused"
  guard "gh pr create --repo gristlabs/grist-core --title x"; want_rc 2 "a pull request on gristlabs is refused (by hand only)"
  # the same for the other two, as before
  guard "gh issue create --repo suitenumerique/docs --title x"; want_rc 2 "a gh issue create on suitenumerique is still refused"
  guard "gh api -X POST repos/suiteterritoriale/messages/issues"; want_rc 2 "a gh api POST on suiteterritoriale is still refused"
  # reads and the fork itself are allowed
  guard "gh api repos/gristlabs/grist-core --jq .license"; want_rc 0 "a read of gristlabs/grist-core is allowed"
  guard "gh repo view gristlabs/grist-core"; want_rc 0 "gh repo view gristlabs/grist-core is allowed"
  guard "gh repo fork gristlabs/grist-core --clone=false --fork-name lsn-grist"; want_rc 0 "the fork of gristlabs/grist-core is allowed"
  guard "git clone https://github.com/startxfr/lsn-grist.git"; want_rc 0 "a clone of our own fork is allowed"
  guard "gh issue create --repo startxfr/lsn-grist --title x"; want_rc 0 "an issue on our own fork is not refused"
  guard "gh api -X POST repos/startxfr/lsn-grist/issues"; want_rc 0 "a gh api POST on our own fork is not refused"
  # (a) gh api turns into a POST as soon as it has fields or a body, with no -X (lsn-security, 2026-12-14)
  for org in gristlabs/grist-core suitenumerique/docs suiteterritoriale/messages; do
    for opt in "-f title=x" "-F title=x" "--field title=x" "--raw-field title=x" "--input body.json"; do
      guard "gh api repos/$org/issues $opt"; want_rc 2 "gh api on $org with '${opt%% *}' is a write: refused"
    done
  done
  guard "gh api repos/gristlabs/grist-core/issues -X GET -f per_page=5"; want_rc 0 "a read with parameters and an explicit -X GET is allowed"
  guard "gh api repos/gristlabs/grist-core/issues --method get -F per_page=5"; want_rc 0 "an explicit --method get (any case) is allowed"
  guard "gh api repos/gristlabs/grist-core/issues --jq length"; want_rc 0 "a plain read with --jq is allowed"
  guard "gh api repos/gristlabs/grist-core/issues -x post -f title=x"; want_rc 2 "a lower-case method is a write too"
  # (b) the owner is not case sensitive on GitHub
  guard "gh issue create --repo GristLabs/grist-core --title x"; want_rc 2 "GristLabs/ (case) is refused"
  guard "gh api -X POST repos/SUITENUMERIQUE/docs/issues"; want_rc 2 "SUITENUMERIQUE/ (case) is refused"
  guard "git push https://github.com/GristLabs/grist-core.git feat/x"; want_rc 2 "a push to GristLabs (case) is refused"
  guard "git push git@github.com:SuiteTerritoriale/messages.git feat/x"; want_rc 2 "a push to SuiteTerritoriale (case) is refused"
  # (c) a GraphQL mutation names a node id, not a repository: refused whatever the target
  guard "gh api graphql -f query='mutation { addComment(input: {subjectId: \"x\", body: \"y\"}) { clientMutationId } }'"; want_rc 2 "a GraphQL mutation is refused"
  guard "gh api graphql -f query='Mutation { x }'"; want_rc 2 "a GraphQL mutation in any case is refused"
  guard "gh api graphql --input query.json"; want_rc 2 "a GraphQL call with --input is refused (the body is not visible)"
  guard "gh api graphql -f query='query { viewer { login } }'"; want_rc 0 "a GraphQL query is allowed"
  # 1b (lsn-security, 2026-12-14): a short flag stuck to its value, graphql anywhere after api, a query read from a file
  for opt in "-ftitle=x" "-Fbody=@x" "-if title=x" "-Ftitle=x"; do
    guard "gh api repos/gristlabs/grist-core/issues $opt"; want_rc 2 "gh api with the stuck or grouped flag '${opt%% *}' is a write: refused"
  done
  guard "gh api repos/gristlabs/grist-core/issues -qlength"; want_rc 0 "a glued -q (no f) is a read: allowed"
  guard "gh api --method POST graphql -f query='mutation { x }'"; want_rc 2 "graphql after --method POST is refused"
  guard "gh api -H X:y graphql -f query='mutation { x }'"; want_rc 2 "graphql after -H is refused"
  guard "gh api --hostname github.com graphql -f query='Mutation { x }'"; want_rc 2 "graphql after --hostname is refused"
  guard "gh api graphql -F query=@file.graphql"; want_rc 2 "a GraphQL query read from a file is refused"
  guard "gh api graphql -f query=@q.graphql"; want_rc 2 "a GraphQL query read from a file (-f) is refused"
  guard "gh api -H X:y graphql -f query='query { viewer { login } }'"; want_rc 0 "a GraphQL query after -H is allowed"
  # known and accepted: the pattern is not anchored, so a lookalike owner is refused too (the safe direction)
  guard "gh issue create --repo xgristlabs/other --title x"; want_rc 2 "a lookalike owner is refused as well (not anchored, like the two others)"
else
  echo "skip the guard hook tests: jq is missing"
fi

echo
if ((fails)); then echo "$fails check(s) FAILED"; exit 1; fi
echo "all checks passed"
