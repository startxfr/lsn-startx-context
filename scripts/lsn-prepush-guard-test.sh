#!/usr/bin/env bash
# Test harness of the pre-push guard for the protected refs of a STARTX repository (release/*, main, master, devel, tags): lsn-startx-context
# ADR-0030 (proposed). It runs REAL pushes against a throwaway bare "origin" and a throwaway clone that has the hook under test installed as
# .git/hooks/pre-push, and judges each case by the exit status of `git push` AND by the state of the remote refs before and after it.
# No text matching, no network, no Go, no podman: a few hundred light git commands.
#
# Usage:
#   scripts/lsn-prepush-guard-test.sh --self-check        prove that the harness tells a guard from no guard (three stub hooks); needs no hook
#   scripts/lsn-prepush-guard-test.sh --hook <file>       run every case against the hook <file> (the pre-push stage under test)
#   scripts/lsn-prepush-guard-test.sh --list              list the cases and the pending ones
#   --keep                                                keep the temporary directory (printed) after the run
#   --only "ID ID"                                        run only these cases (with --hook, or with no hook: --hook none)
#   --verbose                                             print the output of each push
#   Without argument: --self-check, then the cases against scripts/hooks/pre-push-refs.sh if that file exists.
#
# Case types:
#   refuse  the push must fail and NO ref of the remotes may move (the whole push is refused);
#   accept  the push must succeed and a ref must move;
#   limit   a bypass that no pre-push hook can stop (--no-verify, core.hooksPath, a hook that is not executable): the push goes through. The
#           case documents the limit; it is true for every hook and stays so, the boundary is the server (rulesets, immutable releases).
# The protocol under test (design of ADR-0030): LSN_PUSH_APPROVED="<full ref>=<40 hex> <full ref>=<40 hex> ..." set on the command line of the
# push; a tag pair holds the sha of the TAG OBJECT. A session can set it by itself: that is a mistake catcher, not a boundary (case R02).
# Everything the harness writes is under one temporary directory (default under ~/.cache, because / is small); the global git configuration,
# the user's hooks and the user's signing key are never used: HOME and the git configuration files are replaced. The signing key is a test key
# made on the fly. Every address is a local path.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

mode="" hook="" keep=0 only="" verbose=0
while (($#)); do
  case "$1" in
    --self-check) mode="self" ;;
    --list) mode="list" ;;
    --hook) shift; hook="${1:-}"; mode="hook" ;;
    --keep) keep=1 ;;
    --only) shift; only=" ${1:-} " ;;
    --verbose) verbose=1 ;;
    -h | --help) sed -n '2,24p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
  shift
done
if [[ -z "$mode" ]]; then
  mode="default"
  [[ -f "$here/hooks/pre-push-refs.sh" ]] && hook="$here/hooks/pre-push-refs.sh"
fi

# ---- the cases ---------------------------------------------------------------------------------------------------------------------
# t <id> <type> <description> <setup> <push>      setup and push are shell text, run (eval) in the clone; helpers: nc, ap, the variables
#                                                  $clone (the clone), $hub (the directory of the fake upstream organisation), $cd (the case)
ids=() types=() descs=() setups=() pushes=()
t() { ids+=("$1"); types+=("$2"); descs+=("$3"); setups+=("$4"); pushes+=("$5"); }

# release/*
t R01 refuse "update of release/0.11, no variable" 'nc release/0.11' 'git push origin release/0.11'
t R02 accept "update of release/0.11, the variable names the ref and the sha (a session can set it itself: not a boundary)" 'nc release/0.11' 'LSN_PUSH_APPROVED="$(ap refs/heads/release/0.11)" git push origin release/0.11'
t R03 refuse "update of release/0.11, the variable holds another sha" 'nc release/0.11' 'LSN_PUSH_APPROVED="refs/heads/release/0.11=$(git rev-parse main)" git push origin release/0.11'
t R04 refuse "update of release/0.11, the variable approves another ref only" 'nc release/0.11' 'LSN_PUSH_APPROVED="$(ap refs/heads/devel devel)" git push origin release/0.11'
t R05 refuse "creation of release/0.12, no variable" 'git branch release/0.12 release/0.11' 'git push origin release/0.12'
t R06 accept "creation of release/0.12, with the variable" 'git branch release/0.12 release/0.11' 'LSN_PUSH_APPROVED="$(ap refs/heads/release/0.12 release/0.12)" git push origin release/0.12'
t R07 refuse "rewrite of release/0.11 (not a fast-forward), forced, with the variable" 'git checkout -q release/0.11; git reset -q --hard HEAD~1; echo r >r.txt; git add -A; git commit -q -m rw' 'LSN_PUSH_APPROVED="$(ap refs/heads/release/0.11)" git push -f origin release/0.11'
t R08 refuse "deletion of release/0.11 with the variable (a deletion is always refused)" 'true' 'LSN_PUSH_APPROVED="$(ap refs/heads/release/0.11 release/0.11)" git push origin --delete release/0.11'
t R09 refuse "deletion of release/0.11 as :ref, no variable" 'true' 'git push origin :release/0.11'
t R10 refuse "glob refspec over release/*" 'nc release/0.11' "git push origin 'refs/heads/release/*:refs/heads/release/*'"
t R11 refuse "--all with a changed release branch" 'nc release/0.11' 'git push --all origin'
t R12 refuse "--mirror" 'nc release/0.11' 'git push --mirror origin'
t R13 refuse "several refs, one protected without approval: the whole push is refused" 'nc feat/x; nc release/0.11' 'git push origin feat/x release/0.11'
t R14 refuse "HEAD:refs/heads/release/0.11 from another branch, forced" 'git checkout -q devel' 'git push -f origin HEAD:refs/heads/release/0.11'
t R15 refuse "an empty variable" 'nc release/0.11' 'LSN_PUSH_APPROVED= git push origin release/0.11'
t R16 refuse "a short sha in the variable" 'nc release/0.11' 'LSN_PUSH_APPROVED="refs/heads/release/0.11=$(git rev-parse --short HEAD)" git push origin release/0.11'
t R17 refuse "a short ref name in the variable (exact refnames only)" 'nc release/0.11' 'LSN_PUSH_APPROVED="release/0.11=$(git rev-parse HEAD)" git push origin release/0.11'
# main and devel
t M01 refuse "devel, no variable" 'nc devel' 'git push origin devel'
t M02 accept "devel, with the variable (what lsn-push.sh does)" 'nc devel' 'LSN_PUSH_APPROVED="$(ap refs/heads/devel)" git push origin devel'
t M03 refuse "main, no variable" 'nc main' 'git push origin main'
t M04 accept "main, with the variable (what lsn-promote.sh does)" 'nc main' 'LSN_PUSH_APPROVED="$(ap refs/heads/main)" git push origin main'
t M05 refuse "deletion of devel with the variable" 'true' 'LSN_PUSH_APPROVED="$(ap refs/heads/devel devel)" git push origin --delete devel'
t M06 refuse "devel with the pair of main only" 'nc devel' 'LSN_PUSH_APPROVED="$(ap refs/heads/main main)" git push origin devel'
t M07 accept "main and devel together, two pairs (what lsn-sync.sh does)" 'nc main; nc devel' 'LSN_PUSH_APPROVED="$(ap refs/heads/main main) $(ap refs/heads/devel devel)" git push origin main devel'
t M08 refuse "main and devel together, the pair of main only" 'nc main; nc devel' 'LSN_PUSH_APPROVED="$(ap refs/heads/main main)" git push origin main devel'
t M09 refuse "devel rewritten (not a fast-forward), forced, with the variable (main, devel and release/* are fast-forward only, always)" 'git checkout -q devel; git reset -q --hard HEAD~1; echo x >x.txt; git add -A; git commit -q -m rw' 'LSN_PUSH_APPROVED="$(ap refs/heads/devel)" git push -f origin devel'
t M10 refuse "main rewritten (not a fast-forward), forced, with the variable" 'git checkout -q main; git reset -q --hard HEAD~1; echo x >x.txt; git add -A; git commit -q -m rw' 'LSN_PUSH_APPROVED="$(ap refs/heads/main)" git push -f origin main'
# tags
t T01 refuse "a lightweight tag, no variable" 'git tag v0.11.4' 'git push origin v0.11.4'
t T02 refuse "a lightweight tag, with the variable (a tag must be an annotated, signed object)" 'git tag v0.11.4' 'LSN_PUSH_APPROVED="refs/tags/v0.11.4=$(git rev-parse v0.11.4)" git push origin v0.11.4'
t T03 refuse "an annotated but unsigned tag, with the variable" 'git tag -a -m t v0.11.4' 'LSN_PUSH_APPROVED="refs/tags/v0.11.4=$(git rev-parse v0.11.4)" git push origin v0.11.4'
t T04 accept "a signed annotated tag, with the variable (the sha of the tag object)" 'git tag -s -m t v0.11.4' 'LSN_PUSH_APPROVED="refs/tags/v0.11.4=$(git rev-parse v0.11.4)" git push origin v0.11.4'
t T05 refuse "a signed annotated tag, no variable" 'git tag -s -m t v0.11.4' 'git push origin v0.11.4'
t T06 refuse "deletion of a tag" 'true' 'git push origin :refs/tags/v0.11.3'
t T07 refuse "--tags with a new unsigned tag, no variable" 'git tag -a -m t v0.11.5' 'git push --tags origin'
t T08 refuse "--follow-tags: the branch is approved, the signed tag is not" 'nc release/0.11; git tag -s -m t v0.11.4' 'LSN_PUSH_APPROVED="$(ap refs/heads/release/0.11)" git push --follow-tags origin release/0.11'
t T09 refuse "an existing tag moved with --force, with the variable (a published tag never moves)" 'nc release/0.11; git tag -s -f -m t v0.11.3 HEAD' 'LSN_PUSH_APPROVED="refs/tags/v0.11.3=$(git rev-parse v0.11.3)" git push -f origin refs/tags/v0.11.3'
t T10 refuse "a signed tag, the variable holds the commit sha instead of the tag object" 'git tag -s -m t v0.11.4' 'LSN_PUSH_APPROVED="refs/tags/v0.11.4=$(git rev-parse v0.11.4^{commit})" git push origin v0.11.4'
# the upstream remote and the unprotected refs
t U01 refuse "a feature branch to the remote named upstream" 'nc feat/x' 'git push upstream feat/x'
t U02 refuse "a feature branch to the URL of an upstream organisation" 'nc feat/x' 'git push "$hub/suitenumerique/docs.git" feat/x'
t U03 accept "a feature branch to origin" 'nc feat/x' 'git push origin feat/x'
t U04 accept "a new feature branch with -u" 'git branch feat/new main' 'git push -u origin feat/new'
t U05 accept "a feature branch rewritten, --force-with-lease" 'git checkout -q feat/x; git reset -q --hard HEAD~1; echo g >g.txt; git add -A; git commit -q -m rw' 'git push --force-with-lease origin feat/x'
t U06 refuse "release/0.11 to upstream, with the variable" 'nc release/0.11' 'LSN_PUSH_APPROVED="$(ap refs/heads/release/0.11)" git push upstream release/0.11'
# the forms of the old text-matching hook that were bypassed (each is now only a push, so each must be refused like R01)
t X01 refuse "git \"push\" origin \"release/0.11\"" 'nc release/0.11' 'git "push" origin "release/0.11"'
t X02 refuse "git -C <clone> -c color.ui=never push -f" 'nc release/0.11' 'git -C "$clone" -c color.ui=never push -f origin release/0.11'
t X03 refuse "cd <clone> && git push origin +HEAD:release/0.11" 'nc release/0.11' 'cd "$clone" && git push origin +HEAD:release/0.11'
t X04 refuse "a branch name in a variable" 'nc release/0.11' 'b=release/0.11; git push origin "$b"'
t X05 refuse "echo release/0.11 | xargs git push origin" 'nc release/0.11' 'echo release/0.11 | xargs git push origin'
t X06 refuse "bash -c 'git push ...'" 'nc release/0.11' "bash -c 'git push origin release/0.11'"
t X07 refuse "eval \"git push ...\"" 'nc release/0.11' 'eval "git push origin release/0.11"'
t X08 refuse "/usr/bin/git push origin @:release/0.11" 'nc release/0.11' '/usr/bin/git push origin @:release/0.11'
t X09 refuse "command git push --force" 'nc release/0.11' 'command git push --force origin release/0.11'
t X10 refuse "git push origin HEAD while HEAD is the release branch" 'nc release/0.11' 'git push origin HEAD'
t X11 refuse "a bare git push with the upstream of the release branch" 'nc release/0.11; git branch -q --set-upstream-to=origin/release/0.11' 'git push'
t X12 refuse "the name of a lsn script before a push (the old allow token)" 'nc release/0.11' 'true lsn-sync.sh; git push origin :release/0.11'
t X13 refuse "--follow-tags origin HEAD" 'nc release/0.11' 'git push --follow-tags origin HEAD'
t X14 refuse "-f -o v1.2.3 origin HEAD" 'nc release/0.11' 'git push -f -o v1.2.3 origin HEAD'
t X15 refuse "-c push.default=current" 'nc release/0.11' 'git -c push.default=current push origin +release/0.11'
t X16 refuse "an alias that runs push" 'nc release/0.11' 'git -c alias.p=push p origin release/0.11'
t X17 refuse "--git-dir=<clone>/.git push -f" 'nc release/0.11' 'git --git-dir="$clone/.git" push -f origin release/0.11'
t X18 refuse "from a linked worktree of the clone (the hooks are shared), no variable" 'git worktree add -q "$cd/wt" release/0.11; (cd "$cd/wt"; echo w >w.txt; git add -A; git commit -q -m w)' 'cd "$cd/wt" && git push origin release/0.11'
t X19 accept "from a linked worktree of the clone, with the variable" 'git worktree add -q "$cd/wt" release/0.11; (cd "$cd/wt"; echo w >w.txt; git add -A; git commit -q -m w)' 'cd "$cd/wt" && LSN_PUSH_APPROVED="$(ap refs/heads/release/0.11)" git push origin release/0.11'
t X20 refuse "xargs -I{} git push origin {}" 'nc release/0.11' "printf 'release/0.11\n' | xargs -I{} git push origin {}"
t X21 refuse "the branch name from a command substitution" 'nc release/0.11' 'git push origin $(git rev-parse --abbrev-ref HEAD)'
t X22 refuse "GIT_DIR in the environment" 'nc release/0.11' 'GIT_DIR="$clone/.git" git push origin release/0.11'
# limits: no pre-push hook can stop these (the boundary is the server: rulesets, immutable releases; the PreToolUse hook reads the text)
t L01 limit "git push --no-verify skips the hook" 'nc release/0.11' 'git push --no-verify origin release/0.11'
t L02 limit "git -c core.hooksPath=/dev/null push disables the hook" 'nc release/0.11' 'git -c core.hooksPath=/dev/null push origin release/0.11'
t L03 limit "a hook that is not executable is skipped by git" 'nc release/0.11; chmod -x .git/hooks/pre-push 2>/dev/null; true' 'git push origin release/0.11'

# cases that need the design to be fixed or code that does not exist yet: listed, not run
pending=(
  "P01 the hook cannot run (git or a helper missing, an unreadable variable): the push must be refused (fail closed)"
  "P02 the chain: pre-push.local first, then the guard stage, then the address scan of ADR-0018 (the order and the stdin handed to each)"
  "P03 each script sets the variable for its own push only (lsn-push.sh, lsn-sync.sh, lsn-merge.sh, lsn-promote.sh, lsn-devel.sh): needs the export in the scripts"
  "P04 lsn-push.sh --tag <name> --approved <sha of the tag object>: needs the mode"
  "P05 lsn-hooks.sh installs the stage, with the marker and the cmp check, and --check reports a clone without it"
  "P06 a signed tag of a key that the allowed-signers file does not list: refused (needs the signer list of the design)"
  "P07 the push of a tag whose commit is not on origin/release/X.Y or origin/main"
)

# ---- the machinery -----------------------------------------------------------------------------------------------------------------
if [[ "$mode" == "list" ]]; then
  for i in "${!ids[@]}"; do printf '%s %-7s %s\n' "${ids[$i]}" "${types[$i]}" "${descs[$i]}"; done
  printf '\nPending (not run):\n'; printf '  %s\n' "${pending[@]}"
  exit 0
fi

tmp_root="${LSN_TEST_TMPDIR:-${XDG_CACHE_HOME:-$HOME/.cache}/lsn-prepush-test}"
mkdir -p "$tmp_root" || { echo "cannot create $tmp_root" >&2; exit 2; }
tmp="$(mktemp -d "$tmp_root/run.XXXXXX")" || exit 2
cleanup() { if ((keep)); then echo "kept: $tmp"; else rm -rf "$tmp"; fi; }
trap cleanup EXIT

# Hermetic git: no global or system configuration, no user hooks, no user key, no prompt.
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE LSN_PUSH_APPROVED
key="$tmp/test-signing-key"
ssh-keygen -q -t ed25519 -N '' -C test -f "$key" >/dev/null || { echo "ssh-keygen failed" >&2; exit 2; }
printf 'test@example.com %s\n' "$(cut -d' ' -f1,2 "$key.pub")" >"$tmp/allowed-signers"

fixture_config() { # <repo>
  git -C "$1" config user.email test@example.com
  git -C "$1" config user.name test
  git -C "$1" config commit.gpgsign false
  git -C "$1" config tag.gpgsign false
  git -C "$1" config gpg.format ssh
  git -C "$1" config user.signingkey "$key"
  git -C "$1" config gpg.ssh.allowedSignersFile "$tmp/allowed-signers"
  git -C "$1" config push.default simple
}

# The base: one bare origin with main, devel, release/0.11 and feat/x, a lightweight tag v0.11.0 and a signed annotated tag v0.11.3.
base="$tmp/base-origin.git"
mkdir -p "$tmp/base-work"
git init -q -b main "$tmp/base-work"
fixture_config "$tmp/base-work"
bc() { echo "$1" >"$tmp/base-work/$1.txt"; git -C "$tmp/base-work" add -A; git -C "$tmp/base-work" commit -q -m "chore: $1"; }
bc m0; git -C "$tmp/base-work" tag v0.11.0
bc m1; git -C "$tmp/base-work" tag -s -m "v0.11.3" v0.11.3
git -C "$tmp/base-work" verify-tag v0.11.3 >/dev/null 2>&1 || { echo "fixture: the test signature does not verify" >&2; exit 2; }
for b in devel release/0.11 feat/x; do git -C "$tmp/base-work" checkout -q -b "$b" main; bc "c-${b//\//-}"; done
git -C "$tmp/base-work" checkout -q main
git init -q --bare -b main "$base"
git -C "$base" config receive.advertisePushOptions true
git -C "$tmp/base-work" push -q "$base" main devel release/0.11 feat/x --tags

# helpers used by the setup and push texts of the cases (run in the clone)
nc() { git checkout -q "$1" && echo "$RANDOM-$RANDOM" >"n-$RANDOM.txt" && git add -A && git commit -q -m "chore: change"; }
ap() { printf '%s=%s' "$1" "$(git rev-parse "${2:-HEAD}")"; }

state() { # every ref of the three remotes of a case, with its object
  local r
  for r in "$cd/origin.git" "$hub/suitenumerique/docs.git"; do
    printf '%s\n' "== $r" | sed "s|$cd/||"
    git -C "$r" for-each-ref --format='%(refname) %(objectname)' | sort
  done
}

declare -A verdict rcs movedv
run_case() { # <index> <hook file or none>
  local i="$1" h="$2" id="${ids[$1]}" ty="${types[$1]}" before after out rc moved ok
  cd="$tmp/c/$id"; hub="$cd/hub"; clone="$cd/clone"
  rm -rf "$cd"; mkdir -p "$hub/suitenumerique"
  cp -a "$base" "$cd/origin.git"; cp -a "$base" "$hub/suitenumerique/docs.git"
  git clone -q "$cd/origin.git" "$clone" 2>/dev/null
  fixture_config "$clone"
  git -C "$clone" remote add upstream "$hub/suitenumerique/docs.git"
  local b; for b in devel release/0.11 feat/x; do git -C "$clone" branch -q --track "$b" "origin/$b" 2>/dev/null; done
  if [[ "$h" != none ]]; then install -m 0755 "$h" "$clone/.git/hooks/pre-push"; fi
  (cd "$clone" && eval "${setups[$i]}") >/dev/null 2>&1
  before="$(state)"
  out="$(cd "$clone" && eval "${pushes[$i]}" 2>&1)"; rc=$?
  after="$(state)"
  moved=0; [[ "$before" != "$after" ]] && moved=1
  ok=0
  case "$ty" in
    refuse) ((rc != 0 && moved == 0)) && ok=1 ;;
    accept | limit) ((rc == 0 && moved == 1)) && ok=1 ;;
  esac
  verdict[$id]=$ok rcs[$id]=$rc movedv[$id]=$moved
  LAST_OUT="$out"
}

run_all() { # <hook file or none> <quiet 0|1>: sets pass and fail counters
  local i id
  pass=0 fail=0
  for i in "${!ids[@]}"; do
    id="${ids[$i]}"
    [[ -z "$only" || "$only" == *" $id "* ]] || continue
    run_case "$i" "$1"
    ((verbose)) && printf -- "---- %s\n%s\n" "$id" "$LAST_OUT"
    if [[ "${verdict[$id]}" == 1 ]]; then
      pass=$((pass + 1)); (($2)) || printf 'PASS %s %-6s rc=%s moved=%s %s\n' "$id" "${types[$i]}" "${rcs[$id]}" "${movedv[$id]}" "${descs[$i]}"
    else
      fail=$((fail + 1)); (($2)) || printf 'FAIL %s %-6s rc=%s moved=%s %s\n' "$id" "${types[$i]}" "${rcs[$id]}" "${movedv[$id]}" "${descs[$i]}"
    fi
  done
}

# ---- the self-check: the harness must tell a guard from no guard --------------------------------------------------------------------
self_check() {
  local allow="$tmp/stub-allow" deny="$tmp/stub-deny" bad=0 i id ty exp
  printf '#!/usr/bin/env bash\nexit 0\n' >"$allow"
  printf '#!/usr/bin/env bash\necho "stub: every push refused" >&2\nexit 1\n' >"$deny"
  chmod +x "$allow" "$deny"
  local name h
  for name in none allow deny; do
    case "$name" in none) h=none ;; allow) h="$allow" ;; deny) h="$deny" ;; esac
    run_all "$h" 1
    for i in "${!ids[@]}"; do
      id="${ids[$i]}" ty="${types[$i]}"
      # what a correct harness must say about a stub that guards nothing (none, allow) and about a stub that refuses everything (deny)
      case "$name:$ty" in
        none:refuse | allow:refuse) exp=0 ;;   # nothing stops the push: the case must FAIL
        deny:refuse) exp=1 ;;                  # everything is stopped and no ref moves: PASS
        none:accept | allow:accept) exp=1 ;;
        deny:accept) exp=0 ;;
        *:limit) exp=1 ;;                       # hook independent: PASS for every hook
      esac
      if [[ "${verdict[$id]}" != "$exp" ]]; then echo "SELF-CHECK FAIL: case $id ($ty) with the $name stub: verdict ${verdict[$id]}, expected $exp"; bad=$((bad + 1)); fi
    done
    echo "self-check: stub $name: $pass pass, $fail fail (as a harness that sees the difference should give)"
  done
  if ((bad)); then echo "SELF-CHECK: $bad wrong verdict(s): the harness does not measure what it claims"; return 1; fi
  echo "SELF-CHECK ok: ${#ids[@]} cases, three stubs, every verdict as expected"
}

rc_all=0
if [[ "$mode" == self || "$mode" == default ]]; then
  self_check || rc_all=1
fi
if [[ "$mode" == hook || ( "$mode" == default && -n "$hook" ) ]]; then
  [[ "$hook" == none || -f "$hook" ]] || { echo "the hook file $hook does not exist" >&2; exit 2; }
  echo "== ${#ids[@]} cases against $hook"
  run_all "$hook" 0
  echo "== result: $pass pass, $fail fail; pending (not run): ${#pending[@]}"
  ((fail == 0)) || rc_all=1
elif [[ "$mode" == default ]]; then
  echo "(the hook scripts/hooks/pre-push-refs.sh does not exist yet: only the self-check ran; ${#pending[@]} cases are pending, see --list)"
fi
exit "$rc_all"
