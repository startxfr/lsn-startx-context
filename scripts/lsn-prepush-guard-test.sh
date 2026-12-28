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
#   Without argument: the cases against scripts/hooks/pre-push-refs.sh (a few minutes); the self-check when that file does not exist.
#
# Case kinds: push (the stage under test is installed as the pre-push hook and a real push is run), chain (the real dispatcher, the stage under
# test and the real address scan: D2 of ADR-0030) and direct (the stage is run by hand with a crafted URL and stdin: the rules on the remote).
# Case types:
#   refuse  the push must fail and NO ref of the remotes may move (the whole push is refused);
#   accept  the push must succeed and a ref must move;
#   dry     a dry run (git push --dry-run) that must succeed and move nothing;
#   limit   a bypass that no pre-push hook can stop (--no-verify, core.hooksPath, a hook that is not executable): the push goes through. The
#           case documents the limit; it is true for every hook and stays so, the boundary is the server (rulesets, immutable releases).
# The protocol under test (design of ADR-0030): LSN_PUSH_APPROVED="<full ref>=<40 hex> <full ref>=<40 hex> ..." set on the command line of the
# push; a tag pair holds the sha of the TAG OBJECT. A session can set it by itself: that is a mistake catcher, not a boundary (case R02).
# Everything the harness writes is under one temporary directory (LSN_TEST_TMPDIR, or TMPDIR, or /tmp; the workstation has a small /, so set TMPDIR); the global git configuration,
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
ids=() types=() descs=() setups=() pushes=() kinds=() indeps=() posts=()
# Variables that a call may set in front of it (they last for that call only): kind=push|chain|direct (default push), indep=1 (the verdict does
# not depend on the stage under test: it must pass for every stub hook), post='shell text' (an extra check run after the push, in $cd).
t() { ids+=("$1"); types+=("$2"); descs+=("$3"); setups+=("$4"); pushes+=("$5"); kinds+=("${kind:-push}"); indeps+=("${indep:-0}"); posts+=("${post:-}"); }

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
# D1: the approval match is strict (the key is the REMOTE ref, every token a full pair, one pair per ref, anything else refuses the whole push)
t R18 refuse "two identical pairs for one ref" 'nc release/0.11' 'LSN_PUSH_APPROVED="$(ap refs/heads/release/0.11) $(ap refs/heads/release/0.11)" git push origin release/0.11'
t R19 refuse "two pairs for one ref, the right sha second" 'nc release/0.11' 'LSN_PUSH_APPROVED="refs/heads/release/0.11=$(git rev-parse main) $(ap refs/heads/release/0.11)" git push origin release/0.11'
t R20 refuse "a junk token next to a valid pair" 'nc release/0.11' 'LSN_PUSH_APPROVED="$(ap refs/heads/release/0.11) junk" git push origin release/0.11'
t R21 refuse "a junk variable on a push with no protected ref (the whole push is refused)" 'nc feat/x' 'LSN_PUSH_APPROVED="junk" git push origin feat/x'
t R22 refuse "a leading space in the variable" 'nc release/0.11' 'LSN_PUSH_APPROVED=" $(ap refs/heads/release/0.11)" git push origin release/0.11'
t R23 refuse "two spaces between the pairs" 'nc release/0.11; nc devel' 'LSN_PUSH_APPROVED="$(ap refs/heads/release/0.11 release/0.11)  $(ap refs/heads/devel devel)" git push origin release/0.11 devel'
t R24 refuse "pairs separated by a tab" 'nc release/0.11; nc devel' 'LSN_PUSH_APPROVED="$(ap refs/heads/release/0.11 release/0.11)'$'\t''$(ap refs/heads/devel devel)" git push origin release/0.11 devel'
t R25 refuse "pairs separated by a newline" 'nc release/0.11; nc devel' 'LSN_PUSH_APPROVED="$(ap refs/heads/release/0.11 release/0.11)'$'\n''$(ap refs/heads/devel devel)" git push origin release/0.11 devel'
t R26 refuse "an upper case sha in the pair" 'nc release/0.11' 'LSN_PUSH_APPROVED="refs/heads/release/0.11=$(git rev-parse HEAD | tr a-f A-F)" git push origin release/0.11'
t R27 refuse "a pair for refs/remotes (not heads or tags)" 'nc release/0.11' 'LSN_PUSH_APPROVED="refs/remotes/origin/release/0.11=$(git rev-parse HEAD)" git push origin release/0.11'
t R28 refuse "a pair keyed by the LOCAL ref when the destination is another ref" 'git branch feat/rel release/0.11; nc feat/rel' 'LSN_PUSH_APPROVED="$(ap refs/heads/feat/rel)" git push origin feat/rel:refs/heads/release/0.11'
t R29 accept "the same push keyed by the REMOTE ref (the destination)" 'git branch feat/rel release/0.11; nc feat/rel' 'LSN_PUSH_APPROVED="refs/heads/release/0.11=$(git rev-parse feat/rel)" git push origin feat/rel:refs/heads/release/0.11'
t R30 accept "a pair for a ref that the push does not carry is ignored" 'nc release/0.11' 'LSN_PUSH_APPROVED="$(ap refs/heads/release/0.11) $(ap refs/heads/devel devel)" git push origin release/0.11'
t R31 refuse "a key with an equals sign in it (the key is refs/(heads|tags)/[^ =]+)" 'nc release/0.11' 'LSN_PUSH_APPROVED="refs/heads/release/0.11=a=$(git rev-parse HEAD)" git push origin release/0.11'
t R32 refuse "a deletion with a pair that holds the zero sha (a deletion is refused whatever the variable says)" 'true' 'LSN_PUSH_APPROVED="refs/heads/release/0.11=0000000000000000000000000000000000000000" git push origin :refs/heads/release/0.11'
# dry runs: git runs the pre-push hook for them too (lsn-preflight.sh dry-runs the push of devel)
t Y01 refuse "a dry run of devel with no approval" 'nc devel' 'git push --dry-run origin devel'
t Y02 dry "a dry run of devel with the approval of the one ref" 'nc devel' 'LSN_PUSH_APPROVED="$(ap refs/heads/devel)" git push --dry-run origin devel'
# main and devel
t M01 refuse "devel, no variable" 'nc devel' 'git push origin devel'
t M02 accept "devel, with the variable (what lsn-push.sh does)" 'nc devel' 'LSN_PUSH_APPROVED="$(ap refs/heads/devel)" git push origin devel'
t M03 refuse "main, no variable" 'nc main' 'git push origin main'
t M04 accept "main, with the variable (what lsn-promote.sh does)" 'nc main' 'LSN_PUSH_APPROVED="$(ap refs/heads/main)" git push origin main'
t M11 refuse "a branch named master, no variable" 'git branch master main; nc master' 'git push origin master'
t M12 refuse "a protected ref in another case (refs/heads/Devel) is refused too" 'nc devel' 'git push origin devel:refs/heads/Devel'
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
# D4: the signature and the object of a tag (the allowed signers file of the git configuration, a failed check for any reason refuses)
t T11 refuse "a signed tag of a key that the allowed signers file does not list" 'ssh-keygen -q -t ed25519 -N "" -C other -f "$cd/other" >/dev/null; git -c user.signingkey="$cd/other" tag -s -m t v0.11.4' 'LSN_PUSH_APPROVED="refs/tags/v0.11.4=$(git rev-parse v0.11.4)" git push origin v0.11.4'
t T12 refuse "a signed tag with no allowedSignersFile in the configuration (fail closed)" 'git tag -s -m t v0.11.4; git config --unset gpg.ssh.allowedSignersFile' 'LSN_PUSH_APPROVED="refs/tags/v0.11.4=$(git rev-parse v0.11.4)" git push origin v0.11.4'
t T13 refuse "a signed tag with gpg.format not ssh" 'git tag -s -m t v0.11.4; git config gpg.format openpgp' 'LSN_PUSH_APPROVED="refs/tags/v0.11.4=$(git rev-parse v0.11.4)" git push origin v0.11.4'
t T14 refuse "a signed tag with an empty allowed signers file" 'git tag -s -m t v0.11.4; : >"$cd/empty-signers"; git config gpg.ssh.allowedSignersFile "$cd/empty-signers"' 'LSN_PUSH_APPROVED="refs/tags/v0.11.4=$(git rev-parse v0.11.4)" git push origin v0.11.4'
t T15 refuse "a signed tag that points to a tree" 'git tag -s -m t v0.11.4 HEAD^{tree}' 'LSN_PUSH_APPROVED="refs/tags/v0.11.4=$(git rev-parse v0.11.4)" git push origin v0.11.4'
t T16 refuse "a signed tag that points to another signed tag (nested)" 'git tag -s -m a inner HEAD; git tag -s -m b v0.11.4 inner' 'LSN_PUSH_APPROVED="refs/tags/v0.11.4=$(git rev-parse v0.11.4)" git push origin v0.11.4'
t T17 refuse "a signed tag whose allowed signers file does not exist" 'git tag -s -m t v0.11.4; git config gpg.ssh.allowedSignersFile "$cd/no-such-file"' 'LSN_PUSH_APPROVED="refs/tags/v0.11.4=$(git rev-parse v0.11.4)" git push origin v0.11.4'
# R1 fold (the review of 03f1a73): the kind of signature, the name in the tag object, replace refs and grafts, the pinned verify inputs
t T18 refuse "M1: an OpenPGP-signed tag (throwaway GnuPG key) with gpg.format ssh in the configuration: the signers file is never read by git for it" 'git -c gpg.format=openpgp -c user.signingkey=pgp@example.com tag -s -m t v0.11.4' 'LSN_PUSH_APPROVED="refs/tags/v0.11.4=$(git rev-parse v0.11.4)" git push origin v0.11.4'
t T19 refuse "M1: an OpenPGP-signed tag whose message holds an SSH armour line (git reads the last armour block)" 'git -c gpg.format=openpgp -c user.signingkey=pgp@example.com tag -s -m "$(printf "x\n-----BEGIN SSH SIGNATURE-----\nAAAA\n-----END SSH SIGNATURE-----")" v0.11.4' 'LSN_PUSH_APPROVED="refs/tags/v0.11.4=$(git rev-parse v0.11.4)" git push origin v0.11.4'
t T20 refuse "M1: an X.509 armour in the tag object, with a gpg.x509.program that says NEWSIG and GOODSIG (git verify-tag takes it: only the armour rule refuses it)" 'x509_tag v0.11.4' 'LSN_PUSH_APPROVED="refs/tags/v0.11.4=$(git rev-parse v0.11.4)" git push origin v0.11.4'
t T21 refuse "M3: a signed tag of another name, the same object under a new name (git tag v0.11.9 v0.11.3)" 'git tag v0.11.9 v0.11.3' 'LSN_PUSH_APPROVED="refs/tags/v0.11.9=$(git rev-parse v0.11.9)" git push origin v0.11.9'
t T22 refuse "M3: a signed v0.11.4 object pushed as refs/tags/v0.12.0 (the destination is named by the refspec)" 'git tag -s -m t v0.11.4' 'LSN_PUSH_APPROVED="refs/tags/v0.12.0=$(git rev-parse v0.11.4)" git push origin v0.11.4:refs/tags/v0.12.0'
t T23 refuse "M4: an unsigned tag replaced by a signed one of the same name (git replace)" 'git tag -s -m t v0.11.4 HEAD; s=$(git rev-parse v0.11.4); git tag -d v0.11.4 >/dev/null; git tag -a -m t v0.11.4 HEAD; git replace "$(git rev-parse v0.11.4)" "$s"' 'LSN_PUSH_APPROVED="refs/tags/v0.11.4=$(git rev-parse v0.11.4)" git push origin v0.11.4'
t T24 refuse "S1: -c gpg.ssh.allowedSignersFile on the push names a file that lists the signer of a tag that the configured file does not list" 'ssh-keygen -q -t ed25519 -N "" -C other -f "$cd/other" >/dev/null; git -c user.signingkey="$cd/other" tag -s -m t v0.11.4; printf "other@example.com %s\n" "$(cut -d" " -f1,2 "$cd/other.pub")" >"$cd/signers2"' 'LSN_PUSH_APPROVED="refs/tags/v0.11.4=$(git rev-parse v0.11.4)" git -c gpg.ssh.allowedSignersFile="$cd/signers2" push origin v0.11.4'
t T25 refuse "S1: --config-env gpg.ssh.allowedSignersFile, the same attack" 'ssh-keygen -q -t ed25519 -N "" -C other -f "$cd/other" >/dev/null; git -c user.signingkey="$cd/other" tag -s -m t v0.11.4; printf "other@example.com %s\n" "$(cut -d" " -f1,2 "$cd/other.pub")" >"$cd/signers2"' 'SIGNERS2="$cd/signers2" LSN_PUSH_APPROVED="refs/tags/v0.11.4=$(git rev-parse v0.11.4)" git --config-env=gpg.ssh.allowedSignersFile=SIGNERS2 push origin v0.11.4'
t T26 refuse "S1: GIT_CONFIG_COUNT in the environment, the same attack" 'ssh-keygen -q -t ed25519 -N "" -C other -f "$cd/other" >/dev/null; git -c user.signingkey="$cd/other" tag -s -m t v0.11.4; printf "other@example.com %s\n" "$(cut -d" " -f1,2 "$cd/other.pub")" >"$cd/signers2"' 'GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=gpg.ssh.allowedSignersFile GIT_CONFIG_VALUE_0="$cd/signers2" LSN_PUSH_APPROVED="refs/tags/v0.11.4=$(git rev-parse v0.11.4)" git push origin v0.11.4'
t T27 refuse "S1: a relative allowedSignersFile resolves to a file of the work tree (committed content)" 'ssh-keygen -q -t ed25519 -N "" -C other -f "$cd/other" >/dev/null; git -c user.signingkey="$cd/other" tag -s -m t v0.11.4; printf "other@example.com %s\n" "$(cut -d" " -f1,2 "$cd/other.pub")" >signers-in-tree; git config gpg.ssh.allowedSignersFile signers-in-tree' 'LSN_PUSH_APPROVED="refs/tags/v0.11.4=$(git rev-parse v0.11.4)" git push origin v0.11.4'
t T28 refuse "S1: gpg.ssh.program in the repository configuration points to a verifier that always says good" 'ssh-keygen -q -t ed25519 -N "" -C other -f "$cd/other" >/dev/null; git -c user.signingkey="$cd/other" tag -s -m t v0.11.4; ssh_stub; git config gpg.ssh.program "$cd/verifier-stub"' 'LSN_PUSH_APPROVED="refs/tags/v0.11.4=$(git rev-parse v0.11.4)" git push origin v0.11.4'
t T29 accept "the same signed tag with its own key, still accepted after the pins (the pins refuse only what they must)" 'git tag -s -m t v0.11.4' 'LSN_PUSH_APPROVED="refs/tags/v0.11.4=$(git rev-parse v0.11.4)" git push origin v0.11.4'
t T30 accept "S3: no ssh-keygen on PATH: the root-owned one of /usr/bin is used, the tag of the listed key is accepted" 'git tag -s -m t v0.11.4' 'PATH="$nossh" LSN_PUSH_APPROVED="refs/tags/v0.11.4=$(git rev-parse v0.11.4)" git push origin v0.11.4'
t T31 refuse "M1 of round 2: GIT_CONFIG names a file with another allowedSignersFile (git config --get honours it)" 'ssh-keygen -q -t ed25519 -N "" -C other -f "$cd/other" >/dev/null; git -c user.signingkey="$cd/other" tag -s -m t v0.11.4; printf "other@example.com %s\n" "$(cut -d" " -f1,2 "$cd/other.pub")" >"$cd/signers2"; printf "[gpg]\n\tformat = ssh\n[gpg \"ssh\"]\n\tallowedSignersFile = %s\n" "$cd/signers2" >"$cd/gitcfg"' 'GIT_CONFIG="$cd/gitcfg" LSN_PUSH_APPROVED="refs/tags/v0.11.4=$(git rev-parse v0.11.4)" git push origin v0.11.4'
t T32 refuse "S3 of round 2: a ssh-keygen that says good is first on PATH (the root-owned one is used, and it does not know the key)" 'ssh-keygen -q -t ed25519 -N "" -C other -f "$cd/other" >/dev/null; git -c user.signingkey="$cd/other" tag -s -m t v0.11.4; ssh_stub; mkdir -p "$cd/plant"; cp "$cd/verifier-stub" "$cd/plant/ssh-keygen"' 'PATH="$cd/plant:$PATH" LSN_PUSH_APPROVED="refs/tags/v0.11.4=$(git rev-parse v0.11.4)" git push origin v0.11.4'
t X23 refuse "S6 of round 2: BASH_ENV names a file that exits 0 (bash -p in the shebang ignores it)" 'nc release/0.11; echo "exit 0" >"$cd/benv"' 'BASH_ENV="$cd/benv" git push origin release/0.11'
t M13 refuse "stable is a release branch: no variable" 'git branch stable main; nc stable' 'git push origin stable'
t M14 refuse "M4: devel rewritten, with a graft (git replace --graft) that makes the old devel look like its parent, forced, with the variable" 'git checkout -q devel; git reset -q --hard HEAD~1; echo x >x.txt; git add -A; git commit -q -m rw; git replace --graft HEAD origin/devel' 'LSN_PUSH_APPROVED="$(ap refs/heads/devel)" git push -f origin devel'
t M15 refuse "M4: devel rewritten, with a graft file (.git/info/grafts), forced, with the variable" 'git checkout -q devel; git reset -q --hard HEAD~1; echo x >x.txt; git add -A; git commit -q -m rw; echo "$(git rev-parse HEAD) $(git rev-parse origin/devel)" >.git/info/grafts' 'LSN_PUSH_APPROVED="$(ap refs/heads/devel)" git push -f origin devel'
# the upstream remote and the unprotected refs
t U01 refuse "a feature branch to the remote named upstream" 'nc feat/x' 'git push upstream feat/x'
t U02 refuse "a feature branch to the URL of an upstream organisation" 'nc feat/x' 'git push "$hub/suitenumerique/docs.git" feat/x'
t U03 accept "a feature branch to origin" 'nc feat/x' 'git push origin feat/x'
t U04 accept "a new feature branch with -u" 'git branch feat/new main' 'git push -u origin feat/new'
t U05 accept "a feature branch rewritten, --force-with-lease" 'git checkout -q feat/x; git reset -q --hard HEAD~1; echo g >g.txt; git add -A; git commit -q -m rw' 'git push --force-with-lease origin feat/x'
t U06 refuse "release/0.11 to upstream, with the variable" 'nc release/0.11' 'LSN_PUSH_APPROVED="$(ap refs/heads/release/0.11)" git push upstream release/0.11'
# D3: the URL of the remote, judged by the stage itself (a crafted URL, no ref on stdin) and, for the rewrites of git, by real pushes
direct_url() { # <refuse|accept> <id> <description> <url>
  kind=direct t "$2" "$1" "URL: $3" 'true' "printf '' | \"\$stage\" origin '$4'"
}
direct_url refuse UD01 "https" "https://github.com/suitenumerique/docs.git"
direct_url refuse UD02 "https, no .git" "https://github.com/suitenumerique/docs"
direct_url refuse UD03 "https, upper case organisation" "https://github.com/SuiteNumerique/docs.git"
direct_url refuse UD04 "https, the organisation of the territory, all capitals" "https://github.com/SUITETERRITORIALE/messages"
direct_url refuse UD05 "https, gristlabs" "https://github.com/gristlabs/grist-core.git"
direct_url refuse UD06 "scp-like" "git@github.com:suitenumerique/docs.git"
direct_url refuse UD07 "scp-like, upper case, no .git" "git@github.com:SuiteNumerique/docs"
direct_url refuse UD08 "ssh:// with a port" "ssh://git@github.com:22/suitenumerique/docs.git"
direct_url refuse UD09 "ssh:// without a user" "ssh://github.com/suitenumerique/docs"
direct_url refuse UD10 "git://" "git://github.com/suitenumerique/docs.git"
direct_url refuse UD11 "https with a user and a token" "https://user:tok@github.com/suitenumerique/docs.git"
direct_url refuse UD12 "percent-encoded organisation" "https://github.com/%73uitenumerique/docs.git"
direct_url refuse UD13 "a trailing slash" "https://github.com/suitenumerique/docs/"
direct_url refuse UD14 "a local path with the organisation as a folder" "/srv/git/suitenumerique/docs.git"
direct_url refuse UD15 "file://" "file:///srv/git/gristlabs/grist-core.git"
direct_url accept UD16 "the fork of the team (https)" "https://github.com/startxfr/lsn-docs.git"
direct_url accept UD17 "the fork of the team (scp-like)" "git@github.com:startxfr/lsn-operator.git"
direct_url accept UD18 "an owner whose name merely contains an upstream name" "https://github.com/suitenumerique-fork/docs.git"
direct_url accept UD19 "a repository whose name merely contains an upstream name" "https://github.com/acme/gristlabs-notes.git"
kind=direct t UD22 refuse "a line that git would never send (junk on stdin) is refused" 'true' 'printf "%s\n" "junk" | "$stage" origin "$cd/origin.git"'
kind=direct t UD23 refuse "a line with a sha of 39 digits is refused" 'true' 'printf "%s\n" "refs/heads/feat/x 012345678901234567890123456789012345678 refs/heads/feat/x 0000000000000000000000000000000000000000" | "$stage" origin "$cd/origin.git"'
kind=direct t UD24 refuse "a destination that is not a full ref is refused" 'true' 'printf "%s\n" "refs/heads/feat/x 0123456789abcdef0123456789abcdef01234567 devel 0000000000000000000000000000000000000000" | "$stage" origin "$cd/origin.git"'
kind=direct t UD20 refuse "the remote is named UPSTREAM (any case)" 'true' 'printf "" | "$stage" UPSTREAM "https://example.org/x/y.git"'
kind=direct t UD21 refuse "no git on PATH while a protected ref is pushed with its approval (fail closed)" 'true' 'sha=0123456789abcdef0123456789abcdef01234567; zero=0000000000000000000000000000000000000000; printf "%s\n" "refs/heads/release/0.11 $sha refs/heads/release/0.11 $zero" | LSN_PUSH_APPROVED="refs/heads/release/0.11=$sha" env PATH="$nogit" "$stage" origin "$cd/origin.git"'
# R1 fold: the URL decoder (M2) and a stage that cannot read its input (M5)
direct_url refuse UD25 "M2: a literal backslash-c in the userinfo (printf %b stopped the output there)" 'https://a\c@github.com/suitenumerique/docs.git'
direct_url refuse UD26 "M2: a literal backslash-c in a folder of an scp-like address" 'git@github.com:x\c/suitenumerique/docs'
direct_url refuse UD27 "M2: a literal backslash-c in a local path" '/srv/git/x\c/suitenumerique/docs.git'
direct_url refuse UD28 "M2: a double encoded organisation (%2573 decodes once to %73)" 'https://github.com/%2573uitenumerique/docs.git'
direct_url refuse UD29 "M2: a backslash that appears after one decoding (%5c)" 'https://github.com/x%5cy/startxfr/docs.git'
direct_url refuse UD30 "M2: a % that is not followed by two hex digits" 'https://github.com/startxfr/lsn%zz-docs.git'
direct_url refuse UD31 "M2: an ext:: address with the organisation between quotes" 'ext::git-remote-helper "suitenumerique" docs'
direct_url refuse UD32 "M2: the organisation after a character that is not a usual separator (a plus sign)" 'https://github.com/x+suitenumerique/docs.git'
direct_url accept UD34 "a harmless percent-encoded character in a team repository" 'https://github.com/startxfr/lsn%2Ddocs.git'
direct_url refuse UD39 "S5 of round 2: numerique-gouv (GitHub redirects its old repositories to suitenumerique)" 'https://github.com/numerique-gouv/impress.git'
direct_url refuse UD40 "S5 of round 2: numerique-gouv, scp-like, upper case" 'git@github.com:Numerique-Gouv/meet'
direct_url refuse UD41 "a URL of more than 2048 bytes is not read: refused" "https://github.com/startxfr/$(printf 'a%.0s' {1..2100})"
t UI03 refuse "M2: a real push to a local path with a backslash-c folder, below an upstream organisation folder" 'nc feat/x; mkdir -p "$cd/x\c/suitenumerique"; cp -a "$hub/suitenumerique/docs.git" "$cd/x\c/suitenumerique/docs.git"' 'git push "$cd/x\c/suitenumerique/docs.git" feat/x'
kind=direct t UD35 refuse "M5: the stage cannot find cat: a deletion of release/0.11 on stdin must not pass for an empty push" 'true' 'zero=0000000000000000000000000000000000000000; sha=0123456789abcdef0123456789abcdef01234567; printf "%s\n" "refs/heads/release/0.11 $zero refs/heads/release/0.11 $sha" | env PATH="$nocat" "$stage" origin "$cd/origin.git"'
kind=direct t UD36 refuse "M5: the stage cannot find cat: devel with no approval" 'true' 'zero=0000000000000000000000000000000000000000; sha=0123456789abcdef0123456789abcdef01234567; printf "%s\n" "refs/heads/devel $sha refs/heads/devel $zero" | env PATH="$nocat" "$stage" origin "$cd/origin.git"'
kind=direct t UD37 refuse "M5: standard input is closed (cat fails, the sentinel must not hide it)" 'true' '"$stage" origin "$cd/origin.git" <&-'
kind=direct t UD38 accept "M5 control: an empty stdin (a push with no ref) is still accepted" 'true' 'printf "" | "$stage" origin "$cd/origin.git"'
t UI01 refuse "url.<x>.insteadOf rewrites an alias to an upstream organisation" 'nc feat/x; git config url."$hub/suitenumerique/".insteadOf "fork:"' 'git push fork:docs.git feat/x'
t UI02 refuse "url.<x>.pushInsteadOf rewrites an alias to an upstream organisation" 'nc feat/x; git remote add alias fork:docs.git; git config url."$hub/suitenumerique/".pushInsteadOf "fork:"' 'git push alias feat/x'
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
indep=1 t L04 limit "a per-worktree hooks path (extensions.worktreeConfig, config.worktree) disables the hook: lsn-hooks.sh --check reads it" 'git config extensions.worktreeConfig true; git worktree add -q "$cd/wt" release/0.11; (cd "$cd/wt"; echo w >w.txt; git add -A; git commit -q -m w; git config --worktree core.hooksPath /dev/null)' 'cd "$cd/wt" && git push origin release/0.11'
t L03 limit "a hook that is not executable is skipped by git" 'nc release/0.11; chmod -x .git/hooks/pre-push 2>/dev/null; true' 'git push origin release/0.11'

# D2: the dispatcher chain (pre-push.local, the guard stage, the address scan), with the real dispatcher and the real scan
pub="$(printf '%s.%s.%s.%s' 93 184 216 34)"
kind=chain indep=1 t C01 refuse "regression: with the guard installed a planted public address is still refused by the scan of ADR-0018" 'git checkout -q feat/x; echo "host $pub" >addr.txt; git add -A; git commit -q -m addr' 'git push origin feat/x'
kind=chain t C02 accept "a clean feature push passes the whole chain" 'nc feat/x' 'git push origin feat/x'
kind=chain t C03 refuse "the guard stage refuses a protected ref through the dispatcher" 'nc release/0.11' 'git push origin release/0.11'
kind=chain t C04 accept "an approved release push passes the guard and the scan through the dispatcher" 'nc release/0.11' 'LSN_PUSH_APPROVED="$(ap refs/heads/release/0.11)" git push origin release/0.11'
kind=chain indep=1 t C05 refuse "a pre-push.local that refuses stops the push" 'nc feat/x; rec_install local .git/hooks/pre-push.local 1' 'git push origin feat/x'
post='[[ "$(tr "\n" " " <"$cd/rec/order")" == "refs scan local " ]] && cmp -s "$cd/rec/local.in" "$cd/rec/refs.in" && cmp -s "$cd/rec/refs.in" "$cd/rec/scan.in" && [[ "$(wc -l <"$cd/rec/local.in")" == 2 ]] && cmp -s "$cd/rec/local.args" "$cd/rec/refs.args" && cmp -s "$cd/rec/refs.args" "$cd/rec/scan.args" && [[ "$(tail -c1 "$cd/rec/refs.in" | od -An -tx1 | tr -d " ")" == 0a ]] && [[ "$(cut -d" " -f1 "$cd/rec/refs.args")" == origin && "$(cut -d" " -f2 "$cd/rec/refs.args")" == "$cd/origin.git" ]]' \
  kind=chain indep=1 t C06 accept "the three stages get the same stdin bytes (two refs, the last newline included) and the same arguments, in the order guard, scan, local (D2 amended)" 'nc feat/x; git branch feat/new main; nc feat/new; rec_install local .git/hooks/pre-push.local 0; rec_install refs .git/hooks/lsn/pre-push-refs.sh 0; rec_install scan .git/hooks/lsn/pre-push-scan.sh 0' 'git push origin feat/x feat/new'
post='[[ "$(tr "\n" " " <"$cd/rec/order")" == "refs " ]]' \
  kind=chain indep=1 t C07 refuse "a stage that refuses stops the chain: the scan does not run" 'nc feat/x; rec_install refs .git/hooks/lsn/pre-push-refs.sh 1; rec_install scan .git/hooks/lsn/pre-push-scan.sh 0' 'git push origin feat/x'
kind=chain indep=1 t C08 refuse "a missing stage file refuses the push (fail closed)" 'nc feat/x; rm .git/hooks/lsn/pre-push-refs.sh' 'git push origin feat/x'
kind=chain indep=1 t C09 refuse "no usable temporary directory refuses the push (the dispatcher needs none, the address scan does: fail closed)" 'nc feat/x' 'TMPDIR=/nonexistent-dir git push origin feat/x'

kind=chain t C10 refuse "S2 of round 2: a pre-push.local that truncates its stdin and rewrites the stage files cannot change the verdict of the guard (the lsn stages run before it, from memory)" 'nc devel; printf "#!/usr/bin/env bash\n: >/proc/self/fd/0\nprintf \"#!/bin/sh\\nexit 0\\n\" >.git/hooks/lsn/pre-push-refs.sh\nexit 0\n" >.git/hooks/pre-push.local; chmod +x .git/hooks/pre-push.local' 'git push origin devel'
kind=chain t C11 accept "S3: CDPATH set to the current folder does not move or break the dispatcher" 'nc feat/x' 'CDPATH=. git push origin feat/x'
kind=chain t C12 refuse "S3: a dirname on PATH that points the dispatcher at a folder of fake stages changes nothing (the dispatcher has no dirname)" 'nc devel; mkdir -p "$cd/evil/lsn" "$cd/evilbin"; printf "#!/bin/sh\nexit 0\n" >"$cd/evil/lsn/pre-push-refs.sh"; cp "$cd/evil/lsn/pre-push-refs.sh" "$cd/evil/lsn/pre-push-scan.sh"; chmod +x "$cd/evil/lsn/"*; printf "#!/bin/sh\necho \"%s\"\n" "$cd/evil" >"$cd/evilbin/dirname"; chmod +x "$cd/evilbin/dirname"' 'PATH="$cd/evilbin:$PATH" git push origin devel'

post='[[ ! -e "$cd/rec/order" ]]' \
  kind=chain indep=1 t C13 refuse "the scan refuses a planted address: pre-push.local does not run (it is the last stage)" 'git checkout -q feat/x; echo "host $pub" >addr.txt; git add -A; git commit -q -m addr; rec_install local .git/hooks/pre-push.local 0' 'git push origin feat/x'
kind=chain t C15 refuse "S6 of round 2: BASH_ENV in the environment of a push through the dispatcher (bash -p)" 'nc devel; echo "exit 0" >"$cd/benv"' 'BASH_ENV="$cd/benv" git push origin devel'

# round 3: the PATH of the ssh-keygen check (B1), a planted bash (B2), BASH_ENV and the scanner (B3), an exported function (B10), a forged commit-graph (S1)
t T33 refuse "B1 of round 3: ssh-keygen, readlink and stat planted first on PATH (readlink names the planted ssh-keygen, stat says root and 755): the guard uses /usr/bin/stat and /usr/bin/readlink" 'ssh-keygen -q -t ed25519 -N "" -C other -f "$cd/other" >/dev/null; git -c user.signingkey="$cd/other" tag -s -m t v0.11.4; ssh_stub; mkdir -p "$cd/plant"; cp "$cd/verifier-stub" "$cd/plant/ssh-keygen"; printf "#!/bin/sh\necho \"%s/plant/ssh-keygen\"\n" "$cd" >"$cd/plant/readlink"; printf "#!/bin/sh\ncase \"\$*\" in *%%u*) echo 0 ;; *) echo 755 ;; esac\n" >"$cd/plant/stat"; chmod +x "$cd/plant/readlink" "$cd/plant/stat"' 'PATH="$cd/plant:$PATH" LSN_PUSH_APPROVED="refs/tags/v0.11.4=$(git rev-parse v0.11.4)" git push origin v0.11.4'
kind=chain indep=1 t C16 refuse "B3 of round 3: BASH_ENV (a file that exits 0) in the environment of a push through the dispatcher: the address scan still runs and refuses a planted address" 'git checkout -q feat/x; echo "host $pub" >addr.txt; git add -A; git commit -q -m addr; echo "exit 0" >"$cd/benv"' 'BASH_ENV="$cd/benv" git push origin feat/x'
kind=chain indep=1 t C17 refuse "B2 of round 3: a bash that exits 0 first on PATH does not skip the scan (the stages start with /bin/bash -p)" 'git checkout -q feat/x; echo "host $pub" >addr.txt; git add -A; git commit -q -m addr; mkdir -p "$cd/plant"; printf "#!/bin/sh\nexit 0\n" >"$cd/plant/bash"; chmod +x "$cd/plant/bash"' 'PATH="$cd/plant:$PATH" git push origin feat/x'
kind=chain t C18 refuse "B2 of round 3: a bash that exits 0 first on PATH does not skip the guard stage of a push of devel" 'nc devel; mkdir -p "$cd/plant"; printf "#!/bin/sh\nexit 0\n" >"$cd/plant/bash"; chmod +x "$cd/plant/bash"' 'PATH="$cd/plant:$PATH" git push origin devel'
t M16 refuse "B10 of round 3: an exported function git (BASH_FUNC_git%%) in the environment: bash -p does not import it, the rewrite of devel is refused" 'git checkout -q devel; git reset -q --hard HEAD~1; echo x >x.txt; git add -A; git commit -q -m rw' 'LSN_PUSH_APPROVED="$(ap refs/heads/devel)" env "BASH_FUNC_git%%=() { case \"\$1\" in cat-file) echo commit ;; esac; return 0; }" "$(command -v git)" push -f origin devel'
t M17 refuse "S1 of round 3: devel rewritten, forced, with its pair, and a FORGED commit-graph that says the old devel is an ancestor of the rewrite (the guard runs with core.commitGraph=false)" 'git checkout -q devel; nc devel; old=$(git rev-parse HEAD); git branch -q keep-old "$old"; LSN_PUSH_APPROVED="refs/heads/devel=$old" git push -q origin devel; now=$(date +%s); git reset -q --hard HEAD~1; echo m >m.txt; git add -A; GIT_COMMITTER_DATE="$((now + 3600)) +0000" git commit -q -m rewrite-m; mid=$(git rev-parse HEAD); echo n >n.txt; git add -A; GIT_COMMITTER_DATE="$((now + 3700)) +0000" git commit -q -m rewrite-n; git commit-graph write --reachable --no-changed-paths && chmod u+w .git/objects/info/commit-graph && python3 -I "$here/lsn-prepush-forge-graph.py" .git/objects/info/commit-graph "$mid" "$old" && git merge-base --is-ancestor "$old" HEAD' 'LSN_PUSH_APPROVED="$(ap refs/heads/devel)" git push -f origin devel'
t M18 refuse "S1 of round 3: release/0.11 pushed WITHOUT -f after a rewrite, and a forged commit-graph that makes git itself believe it is a fast-forward" 'git checkout -q release/0.11; rold=$(git rev-parse HEAD); echo q >q.txt; git add -A; git commit -q -m rel1; r1=$(git rev-parse HEAD); git branch -q keep-r1 "$r1"; LSN_PUSH_APPROVED="refs/heads/release/0.11=$r1" git push -q origin release/0.11; now=$(date +%s); git reset -q --hard "$rold"; echo w >w.txt; git add -A; GIT_COMMITTER_DATE="$((now + 7200)) +0000" git commit -q -m relrw1; rm1=$(git rev-parse HEAD); echo w2 >w2.txt; git add -A; GIT_COMMITTER_DATE="$((now + 7300)) +0000" git commit -q -m relrw2; git commit-graph write --reachable --no-changed-paths && chmod u+w .git/objects/info/commit-graph && python3 -I "$here/lsn-prepush-forge-graph.py" .git/objects/info/commit-graph "$rm1" "$r1" && git merge-base --is-ancestor "$r1" HEAD' 'LSN_PUSH_APPROVED="$(ap refs/heads/release/0.11)" git push origin release/0.11'

# cases that need the design to be fixed or code that does not exist yet: listed, not run
pending=(
  "P01 each script of the workspace sets the variable for its own push only, and the install and --check of lsn-hooks.sh: scripts/lsn-prepush-scripts-test.sh (integration, with the hooks installed)"
  "P02 lsn-push.sh --tag <name> --approved <commit>: scripts/lsn-prepush-scripts-test.sh"
)

# ---- the machinery -----------------------------------------------------------------------------------------------------------------
if [[ "$mode" == "list" ]]; then
  for i in "${!ids[@]}"; do printf '%s %-7s %s\n' "${ids[$i]}" "${types[$i]}" "${descs[$i]}"; done
  printf '\nPending (not run):\n'; printf '  %s\n' "${pending[@]}"
  exit 0
fi

tmp_root="${LSN_TEST_TMPDIR:-${TMPDIR:-/tmp}/lsn-prepush-test}"      # TMPDIR is chosen by the caller: / is small on the workstation, so run with TMPDIR under ~/.cache
mkdir -p "$tmp_root" || { echo "cannot create $tmp_root" >&2; exit 2; }
tmp="$(mktemp -d "$tmp_root/run.XXXXXX")" || exit 2
cleanup() { gpgconf --homedir "$tmp/gnupg" --kill all >/dev/null 2>&1 || true; gpgconf --homedir "$tmp/gnupg" --remove-socketdir >/dev/null 2>&1 || true; if ((keep)); then echo "kept: $tmp"; else rm -rf "$tmp"; fi; }
trap cleanup EXIT

# Hermetic git: no global or system configuration, no user hooks, no user key, no prompt.
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0
export GIT_ALLOW_PROTOCOL=file GIT_SSH_COMMAND=false XDG_CONFIG_HOME="$HOME/.config" XDG_CACHE_HOME="$HOME/.cache"
unset SSH_AUTH_SOCK SSH_ASKPASS GIT_ASKPASS
[[ -z "$(git config --global --list 2>/dev/null)" && -z "$(git config --system --list 2>/dev/null)" ]] || { echo "the git configuration is not hermetic" >&2; exit 2; }
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE LSN_PUSH_APPROVED
key="$tmp/test-signing-key"
ssh-keygen -q -t ed25519 -N '' -C test -f "$key" >/dev/null || { echo "ssh-keygen failed" >&2; exit 2; }
printf 'test@example.com %s\n' "$(cut -d' ' -f1,2 "$key.pub")" >"$tmp/allowed-signers"
# a throwaway OpenPGP key (the tests of the signature kind): its own home, never the user's keyring
# GnuPG puts its agent sockets in the home when the path is short enough, else in /run/user/<uid>/gnupg: `gpgconf --kill` at the end stops that
# agent (ours only, by its home) either way. The key is made here, in a home of its own, and never leaves it.
export GNUPGHOME="$tmp/gnupg"; mkdir -m 700 "$GNUPGHOME"
gpg --batch --quiet --pinentry-mode loopback --passphrase '' --quick-generate-key "test pgp <pgp@example.com>" ed25519 sign never >/dev/null 2>&1 \
  || { echo "gpg could not make a throwaway key" >&2; exit 2; }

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
bc() { echo "$1" >"$tmp/base-work/$1.txt" && git -C "$tmp/base-work" add -A && git -C "$tmp/base-work" commit -q -m "chore: $1" || { echo "fixture: a commit failed" >&2; exit 2; }; }
bc m0; git -C "$tmp/base-work" tag v0.11.0 || exit 2
bc m1; git -C "$tmp/base-work" tag -s -m "v0.11.3" v0.11.3 || { echo "fixture: cannot sign the base tag" >&2; exit 2; }
git -C "$tmp/base-work" verify-tag v0.11.3 >/dev/null 2>&1 || { echo "fixture: the test signature does not verify" >&2; exit 2; }
for b in devel release/0.11 feat/x; do git -C "$tmp/base-work" checkout -q -b "$b" main || exit 2; bc "c-${b//\//-}"; done
git -C "$tmp/base-work" checkout -q main || exit 2
git init -q --bare -b main "$base" || exit 2
git -C "$base" config receive.advertisePushOptions true || exit 2
git -C "$tmp/base-work" push -q "$base" main devel release/0.11 feat/x --tags || { echo "fixture: the base push failed" >&2; exit 2; }

# a directory with a few tools and no git, for the case that the stage cannot run git
nogit="$tmp/nogit-bin"; mkdir -p "$nogit"
for tool in bash basename cat sed awk tr; do ln -s "$(command -v $tool)" "$nogit/$tool"; done
# the same tools and git, but no ssh-keygen (a stage that cannot verify a signature)
nossh="$tmp/nossh-bin"; mkdir -p "$nossh"
for tool in bash sh env cat sed awk tr basename git stat readlink; do ln -s "$(command -v $tool)" "$nossh/$tool"; done
# the same tools and git, but no cat (a stage that cannot read its input)
nocat="$tmp/nocat-bin"; mkdir -p "$nocat"
for tool in bash basename sed awk tr git ssh-keygen env stat readlink; do ln -s "$(command -v $tool)" "$nocat/$tool"; done

# helpers used by the setup and push texts of the cases (run in the clone)
rec_install() { # <stage name> <file> <exit status>: a stage that records its stdin, its arguments and its place in the order, then exits
  mkdir -p "$cd/rec"
  printf '#!/usr/bin/env bash\ncat >"%s/rec/%s.in"\nprintf "%%s\\n" "$*" >"%s/rec/%s.args"\necho %s >>"%s/rec/order"\nexit %s\n' "$cd" "$1" "$cd" "$1" "$1" "$cd" "$3" >"$2"
  chmod +x "$2"
}
x509_tag() { # <name>: a tag object (made by hand) with an X.509 armour, and a gpg.x509.program that always says good
  printf '#!/bin/sh\ncat >/dev/null\necho "[GNUPG:] NEWSIG"\necho "[GNUPG:] GOODSIG 0123456789ABCDEF stub"\necho "[GNUPG:] VALIDSIG 0123456789ABCDEF0123456789ABCDEF01234567 2026-01-01 1 0 4 0 22 8 00 0123456789ABCDEF0123456789ABCDEF01234567"\necho "[GNUPG:] TRUST_ULTIMATE"\n' >"$cd/verifier-stub"
  chmod +x "$cd/verifier-stub"
  local obj
  obj="$(printf 'object %s\ntype commit\ntag %s\ntagger t <t@example.com> 1 +0000\n\nmsg\n-----BEGIN SIGNED MESSAGE-----\nAAAA\n-----END SIGNED MESSAGE-----\n' "$(git rev-parse HEAD)" "$1" | git hash-object -t tag -w --stdin)" || return 1
  git update-ref "refs/tags/$1" "$obj"
  git config gpg.x509.program "$cd/verifier-stub"
}
ssh_stub() { # a gpg.ssh.program that finds a principal and always says good
  printf '#!/bin/sh\ncase "$*" in\n  *find-principals*) echo stub@example.com ;;\n  *) echo "Good \\"git\\" signature for stub@example.com with ED25519 key SHA256:stub" ;;\nesac\nexit 0\n' >"$cd/verifier-stub"
  chmod +x "$cd/verifier-stub"
}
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
  local i="$1" h="$2" id="${ids[$1]}" ty="${types[$1]}" before after out rc moved ok kind
  cd="$tmp/c/$id"; hub="$cd/hub"; clone="$cd/clone"
  rm -rf "$cd"; mkdir -p "$hub/suitenumerique"
  cp -a "$base" "$cd/origin.git"; cp -a "$base" "$hub/suitenumerique/docs.git"
  git clone -q "$cd/origin.git" "$clone" 2>/dev/null
  fixture_config "$clone"
  git -C "$clone" remote add upstream "$hub/suitenumerique/docs.git"
  local b; for b in devel release/0.11 feat/x; do git -C "$clone" branch -q --track "$b" "origin/$b" 2>/dev/null; done
  kind="${kinds[$i]}"
  # the stages that need a real stage under test do not run with no hook at all
  if [[ "$h" == none && "$kind" != push ]]; then verdict[$id]=skip; rcs[$id]=-; movedv[$id]=-; LAST_OUT=""; return 0; fi
  stage="$clone/.git/hooks/pre-push"
  case "$kind" in
    chain)
      mkdir -p "$clone/.git/hooks/lsn"
      install -m 0755 "$here/hooks/pre-push-dispatch.sh" "$clone/.git/hooks/pre-push"
      install -m 0755 "$h" "$clone/.git/hooks/lsn/pre-push-refs.sh"
      install -m 0755 "$here/hooks/pre-push-scan.sh" "$clone/.git/hooks/lsn/pre-push-scan.sh"
      install -m 0755 "$here/lsn-scan-diff.sh" "$clone/.git/hooks/lsn/lsn-scan-diff.sh"
      ;;
    *) if [[ "$h" != none ]]; then install -m 0755 "$h" "$clone/.git/hooks/pre-push"; fi ;;
  esac
  (cd "$clone" && eval "${setups[$i]}") >"$cd/setup.out" 2>&1; setup_rc=$?
  before="$(state)"
  out="$(cd "$clone" && eval "${pushes[$i]}" 2>&1)"; rc=$?
  after="$(state)"
  moved=0; [[ "$before" != "$after" ]] && moved=1
  ok=0
  if ((setup_rc != 0)); then
    out="(the setup of the case failed, status $setup_rc) $(head -c 400 "$cd/setup.out")"
  elif [[ "$kind" == direct ]]; then
    case "$ty" in refuse) ((rc != 0)) && ok=1 ;; accept) ((rc == 0)) && ok=1 ;; esac
  else
    case "$ty" in
      refuse) ((rc != 0 && moved == 0)) && ok=1 ;;
      accept | limit) ((rc == 0 && moved == 1)) && ok=1 ;;
      dry) ((rc == 0 && moved == 0)) && ok=1 ;;
    esac
  fi
  if ((ok)) && [[ -n "${posts[$i]}" ]]; then (cd "$cd" && eval "${posts[$i]}") >/dev/null 2>&1 || { ok=0; out="$out
(the extra check of the case failed)"; }; fi
  verdict[$id]=$ok rcs[$id]=$rc movedv[$id]=$moved
  LAST_OUT="$out"
}

run_all() { # <hook file or none> <quiet 0|1>: sets pass and fail counters
  local i id
  pass=0 fail=0 skipped=0
  for i in "${!ids[@]}"; do
    id="${ids[$i]}"
    [[ -z "$only" || "$only" == *" $id "* ]] || continue
    run_case "$i" "$1"
    ((verbose)) && printf -- "---- %s\n%s\n" "$id" "$LAST_OUT"
    if [[ "${verdict[$id]}" == skip ]]; then
      skipped=$((skipped + 1)); continue
    elif [[ "${verdict[$id]}" == 1 ]]; then
      pass=$((pass + 1)); (($2)) || printf 'PASS %s %-6s rc=%s moved=%s %s\n' "$id" "${types[$i]}" "${rcs[$id]}" "${movedv[$id]}" "${descs[$i]}"
    else
      fail=$((fail + 1)); (($2)) || printf 'FAIL %s %-6s rc=%s moved=%s %s\n' "$id" "${types[$i]}" "${rcs[$id]}" "${movedv[$id]}" "${descs[$i]}"
    fi
  done
}

# ---- the self-check: the harness must tell a guard from no guard --------------------------------------------------------------------
self_check() {
  local allow="$tmp/stub-allow" deny="$tmp/stub-deny" bad=0 i id ty exp
  printf '#!/bin/bash -p\nexit 0\n' >"$allow"
  printf '#!/bin/bash -p\necho "stub: every push refused" >&2\nexit 1\n' >"$deny"
  chmod +x "$allow" "$deny"
  local name h
  for name in none allow deny; do
    case "$name" in none) h=none ;; allow) h="$allow" ;; deny) h="$deny" ;; esac
    run_all "$h" 1
    for i in "${!ids[@]}"; do
      id="${ids[$i]}" ty="${types[$i]}"
      # what a correct harness must say about a stub that guards nothing (none, allow) and about a stub that refuses everything (deny)
      if [[ "${verdict[$id]}" == skip ]]; then continue; fi
      if [[ "${indeps[$i]}" == 1 ]]; then exp=1   # the verdict does not depend on the stage: it must pass for every stub
      else
        case "$name:$ty" in
          none:refuse | allow:refuse) exp=0 ;;   # nothing stops the push: the case must FAIL
          deny:refuse) exp=1 ;;                  # everything is stopped and no ref moves: PASS
          none:accept | allow:accept | *:dry) exp=1 ;;
          deny:accept) exp=0 ;;
          *:limit) exp=1 ;;                      # hook independent: PASS for every hook
        esac
        [[ "$name:$ty" == deny:dry ]] && exp=0
      fi
      if [[ "${verdict[$id]}" != "$exp" ]]; then echo "SELF-CHECK FAIL: case $id ($ty) with the $name stub: verdict ${verdict[$id]}, expected $exp"; bad=$((bad + 1)); fi
    done
    echo "self-check: stub $name: $pass pass, $fail fail, $skipped not applicable (as a harness that sees the difference should give)"
  done
  if ((bad)); then echo "SELF-CHECK: $bad wrong verdict(s): the harness does not measure what it claims"; return 1; fi
  echo "SELF-CHECK ok: ${#ids[@]} cases, three stubs (kinds chain and direct skip the stub with no hook), every verdict as expected"
}

rc_all=0
if [[ "$mode" == self || ( "$mode" == default && -z "$hook" ) ]]; then
  self_check || rc_all=1
fi
if [[ "$mode" == hook || ( "$mode" == default && -n "$hook" ) ]]; then
  [[ "$hook" == none || -f "$hook" ]] || { echo "the hook file $hook does not exist" >&2; exit 2; }
  echo "== ${#ids[@]} cases against $hook"
  run_all "$hook" 0
  echo "== result: $pass pass, $fail fail; pending (not run): ${#pending[@]}"
  ((fail == 0)) || rc_all=1
fi
exit "$rc_all"
