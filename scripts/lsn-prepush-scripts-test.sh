#!/usr/bin/env bash
# Integration tests of ADR-0030 (D6): with the hooks installed by lsn-hooks.sh (the dispatcher, the guard of the protected refs, the address scan),
# each script of the workspace that pushes a protected ref still works, sets LSN_PUSH_APPROVED to exactly the pairs it pushes, on that one git
# command and never exported; and `lsn-push.sh --tag` makes and pushes a signed release tag. Throwaway workspace and bare "GitHub" repositories
# under one temporary directory (default under ~/.cache); github.com is mapped to local folders by url.<x>.insteadOf in a private git
# configuration; the global git configuration and the user's key are never used. A `git` wrapper on PATH logs, for each push, the value of
# LSN_PUSH_APPROVED, and flags any other git command that sees the variable (a leak). Offline, light. Usage: scripts/lsn-prepush-scripts-test.sh
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp_root="${LSN_TEST_TMPDIR:-${TMPDIR:-/tmp}/lsn-prepush-test}"
mkdir -p "$tmp_root" || { echo "cannot create $tmp_root" >&2; exit 2; }
tmp="$(mktemp -d "$tmp_root/scripts.XXXXXX")" || exit 2
cleanup() {
  if [[ -n "${GNUPGHOME:-}" && -d "$GNUPGHOME" ]]; then   # the agent of the throwaway key, by its home, and its socket folder under /run/user/<uid>/gnupg
    gpgconf --homedir "$GNUPGHOME" --kill all >/dev/null 2>&1 || true; gpgconf --homedir "$GNUPGHOME" --remove-socketdir >/dev/null 2>&1 || true
  fi
  if [[ -n "${KEEP:-}" ]]; then echo "kept: $tmp"; else rm -rf "$tmp"; fi
}
trap cleanup EXIT
fails=0 out="" rc=0

pass() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }
want_rc() { [[ "$rc" == "$1" ]] && pass "exit $1: $2" || { bad "$2 (exit $rc, want $1)"; printf "%s\n" "$out" | head -6 | sed "s/^/     | /"; }; }
has() { grep -qF -- "$1" <<<"$out" && pass "$2" || bad "$2 (no \"$1\")"; }
hasnt() { grep -qF -- "$1" <<<"$out" && bad "$2 (found \"$1\")" || pass "$2"; }
eq() { [[ "$1" == "$2" ]] && pass "$3" || bad "$3 (got '$1', want '$2')"; }

real_git="$(command -v git)"
export HOME="$tmp/home"; mkdir -p "$HOME"
gh="$tmp/github.com"                    # the local stand-in for github.com (the path keeps "github.com/<owner>/<repo>" so that origin looks right)
cat >"$tmp/gitconfig" <<EOF
[user]
	name = test
	email = test@example.com
[commit]
	gpgsign = false
[init]
	defaultBranch = main
[url "$gh/"]
	insteadOf = https://github.com/
EOF
export GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_SYSTEM=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0
export GIT_ALLOW_PROTOCOL=file GIT_SSH_COMMAND=false XDG_CONFIG_HOME="$HOME/.config" XDG_CACHE_HOME="$HOME/.cache"
unset SSH_AUTH_SOCK SSH_ASKPASS GIT_ASKPASS
# the rewrite of github.com must resolve to the local stand-in before anything is cloned or pushed (else a failed setup could reach GitHub)
[[ "$("$real_git" ls-remote --get-url https://github.com/startxfr/lsn-docs.git)" == "$gh/"* ]] || { echo "the insteadOf rewrite of github.com does not resolve locally" >&2; exit 2; }
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE LSN_PUSH_APPROVED

# the private context: a copy of the scripts, with a registry of one fork and one STARTX repository
ctx="$tmp/ctx"; mkdir -p "$ctx/scripts"
cp -r "$here"/. "$ctx/scripts/"
cp "$here/../.gitleaks.toml" "$ctx/"
printf '# name\tupstream\tfork\tbranch\nlsn-docs\tsuitenumerique/docs\tstartxfr/lsn-docs\tmain\n' >"$ctx/forks.tsv"
printf '# name\trepo\tmain\tdirect\nlsn-startx-context\tstartxfr/lsn-startx-context\tmain\tyes\n' >"$ctx/repos.tsv"
ws="$tmp/ws"; mkdir -p "$ws"

# the git wrapper
bin="$tmp/bin"; mkdir -p "$bin"; log="$tmp/wrap.log"; : >"$log"
cat >"$bin/git" <<EOF
#!/usr/bin/env bash
if [[ -z "\${LSN_WRAP_DEPTH:-}" ]]; then
  export LSN_WRAP_DEPTH=1
  is_push=0; for a in "\$@"; do [[ "\$a" == push ]] && is_push=1; done
  if ((is_push)); then printf 'PUSH\t%s\t%s\n' "\${LSN_PUSH_APPROVED-<unset>}" "\$*" >>"$log"
  elif [[ -n "\${LSN_PUSH_APPROVED+x}" ]]; then printf 'LEAK\t%s\n' "\$*" >>"$log"; fi
fi
exec "$real_git" "\$@"
EOF
chmod +x "$bin/git"
run() { # <script> <args>...
  : >"$log"
  out="$(PATH="$bin:$PATH" LSN_WORKSPACE="$ws" "$ctx/scripts/$1" "${@:2}" 2>&1)"; rc=$?
}
push_lines() { grep -c '^PUSH' "$log" || true; }
push_var() { sed -n 's/^PUSH\t\([^\t]*\)\t.*/\1/p' "$log"; }   # the value of the variable for each push, one per line

setup_die() { echo "setup failed: $*" >&2; exit 2; }
mkbare() { "$real_git" init -q --bare -b main "$gh/$1.git" || setup_die "mkbare $1"; }
seed() { # <bare repo name> <work dir> <file prefix>: two commits on main
  "$real_git" init -q -b main "$2" || setup_die "seed init"
  echo "$3-0" >"$2/$3-0.md" && "$real_git" -C "$2" add -A && "$real_git" -C "$2" commit -q -m "chore: $3-0" || setup_die "seed commit 0"
  echo "$3-1" >"$2/$3-1.md" && "$real_git" -C "$2" add -A && "$real_git" -C "$2" commit -q -m "chore: $3-1" || setup_die "seed commit 1"
  "$real_git" -C "$2" push -q "$gh/$1.git" main || setup_die "seed push"
}
mkbare startxfr/lsn-startx-context; seed startxfr/lsn-startx-context "$tmp/seed-own" own
mkbare suitenumerique/docs; seed suitenumerique/docs "$tmp/seed-up" up
mkbare startxfr/lsn-docs; "$real_git" -C "$tmp/seed-up" push -q "$gh/startxfr/lsn-docs.git" main || setup_die "push lsn-docs"
"$real_git" clone -q https://github.com/startxfr/lsn-startx-context.git "$ws/lsn-startx-context" || setup_die "clone own"
"$real_git" clone -q https://github.com/startxfr/lsn-docs.git "$ws/lsn-docs" || setup_die "clone fork"
own="$ws/lsn-startx-context"; fork="$ws/lsn-docs"
og() { "$real_git" -C "$own" "$@"; }
fg() { "$real_git" -C "$fork" "$@"; }
obare="$gh/startxfr/lsn-startx-context.git"; fbare="$gh/startxfr/lsn-docs.git"
commit() { # <repo> <name>
  echo "$2 $RANDOM" >"$1/$2.md"; "$real_git" -C "$1" add -A; "$real_git" -C "$1" commit -q -m "chore: $2"
}

# ---- the install -------------------------------------------------------------------------------------------------------------------
run lsn-hooks.sh startx-context lsn-docs; want_rc 0 "lsn-hooks.sh installs the chain in both clones"
for r in "$own" "$fork"; do
  [[ -x "$r/.git/hooks/pre-push" && -x "$r/.git/hooks/lsn/pre-push-refs.sh" && -x "$r/.git/hooks/lsn/pre-push-scan.sh" ]] && pass "the dispatcher and both stages are installed in $(basename "$r")" || bad "the chain is not installed in $(basename "$r")"
  cmp -s "$ctx/scripts/hooks/pre-push-dispatch.sh" "$r/.git/hooks/pre-push" && pass "the pre-push hook of $(basename "$r") is the dispatcher file" || bad "the pre-push hook of $(basename "$r") is not the dispatcher file"
done
run lsn-hooks.sh --check startx-context lsn-docs; want_rc 0 "--check is happy on a fresh install"

# ---- a push by hand is refused, the scripts are the way ------------------------------------------------------------------------------
og checkout -q -b devel; commit "$own" d1
before="$("$real_git" -C "$obare" rev-parse --verify -q refs/heads/devel || echo none)"
out="$(og push origin devel 2>&1)"; rc=$?
[[ $rc -ne 0 ]] && pass "a push of devel by hand is refused by the guard" || bad "a push of devel by hand went through"
[[ "$out" == *"protected"* ]] && pass "the refusal says that the ref is protected" || bad "the refusal does not say why"
eq "$("$real_git" -C "$obare" rev-parse --verify -q refs/heads/devel || echo none)" "$before" "origin has no devel after the refused push"

# ---- lsn-push.sh: devel of a STARTX repository --------------------------------------------------------------------------------------
run lsn-push.sh startx-context; want_rc 0 "lsn-push.sh pushes devel through the guard"
hasnt "graft" "B6 of round 3: the run prints no hint about the graft file (git 2.47 prints one for GIT_GRAFT_FILE=/dev/null)"
sha="$(og rev-parse devel)"
eq "$("$real_git" -C "$obare" rev-parse devel)" "$sha" "origin devel is the local devel"
eq "$(push_var)" "refs/heads/devel=$sha" "the variable holds exactly the pair of devel and its commit"
eq "$(grep -c '^LEAK' "$log")" "0" "no other git command saw the variable"

# ---- lsn-sync.sh: another clone moved main, devel takes it and is pushed -----------------------------------------------------------
"$real_git" clone -q https://github.com/startxfr/lsn-startx-context.git "$tmp/other"
commit "$tmp/other" m2; "$real_git" -C "$tmp/other" push -q --no-verify origin main 2>/dev/null
run lsn-sync.sh startx-context; want_rc 0 "lsn-sync.sh brings main into devel and pushes devel"
sha="$(og rev-parse devel)"
eq "$("$real_git" -C "$obare" rev-parse devel)" "$sha" "origin devel is the merged devel"
eq "$(push_var)" "refs/heads/devel=$sha" "sync: the variable is the pair of devel only (main is never pushed in a STARTX repository)"
eq "$(grep -c '^LEAK' "$log")" "0" "sync: no other git command saw the variable"

# ---- lsn-merge.sh: a feature branch into devel --------------------------------------------------------------------------------------
og branch -q feat/x devel; og checkout -q feat/x; commit "$own" f1; og checkout -q devel
run lsn-merge.sh startx-context feat/x; want_rc 0 "lsn-merge.sh merges and pushes devel"
sha="$(og rev-parse devel)"
eq "$("$real_git" -C "$obare" rev-parse devel)" "$sha" "origin devel has the merge"
eq "$(push_var)" "refs/heads/devel=$sha" "merge: the variable is the pair of devel"
eq "$(grep -c '^LEAK' "$log")" "0" "merge: no other git command saw the variable"

# ---- lsn-promote.sh: main takes devel ----------------------------------------------------------------------------------------------
run lsn-promote.sh startx-context; want_rc 0 "lsn-promote.sh fast-forwards main and pushes it"
sha="$(og rev-parse main)"
eq "$("$real_git" -C "$obare" rev-parse main)" "$sha" "origin main is the promoted main"
eq "$(push_var)" "refs/heads/main=$sha" "promote: the variable is the pair of main"
eq "$(grep -c '^LEAK' "$log")" "0" "promote: no other git command saw the variable"

# ---- the fork: lsn-devel.sh, lsn-sync.sh, lsn-merge.sh, lsn-promote.sh -----------------------------------------------------------------
run lsn-devel.sh --push lsn-docs; want_rc 0 "lsn-devel.sh --push creates and pushes devel of a fork"
sha="$(fg rev-parse devel)"
eq "$("$real_git" -C "$fbare" rev-parse devel)" "$sha" "the fork has devel"
eq "$(push_var)" "refs/heads/devel=$sha" "devel script: the variable is the pair of devel"
eq "$(grep -c '^LEAK' "$log")" "0" "devel script: no other git command saw the variable"

commit "$tmp/seed-up" u2; "$real_git" -C "$tmp/seed-up" push -q "$gh/suitenumerique/docs.git" main
run lsn-sync.sh lsn-docs; want_rc 0 "lsn-sync.sh takes upstream into main and devel of a fork and pushes both"
msha="$(fg rev-parse main)"; dsha="$(fg rev-parse devel)"
eq "$("$real_git" -C "$fbare" rev-parse main)" "$msha" "the fork has the new main"
eq "$("$real_git" -C "$fbare" rev-parse devel)" "$dsha" "the fork has the new devel"
eq "$(push_var | sort | tr '\n' ' ')" "$(printf 'refs/heads/devel=%s\nrefs/heads/main=%s\n' "$dsha" "$msha" | sort | tr '\n' ' ')" "sync of a fork: one push per branch, each with its own pair"
eq "$(grep -c '^LEAK' "$log")" "0" "sync of a fork: no other git command saw the variable"

fg checkout -q -b feat/y devel; commit "$fork" y1; fg checkout -q devel
run lsn-merge.sh lsn-docs feat/y; want_rc 0 "lsn-merge.sh merges a feature into devel of a fork and pushes main and devel"
msha="$(fg rev-parse main)"; dsha="$(fg rev-parse devel)"
eq "$("$real_git" -C "$fbare" rev-parse devel)" "$dsha" "the fork has the merge"
eq "$(push_var)" "refs/heads/main=$msha refs/heads/devel=$dsha" "merge of a fork: the two pairs, main then devel, on the one push"
eq "$(grep -c '^LEAK' "$log")" "0" "merge of a fork: no other git command saw the variable"

run lsn-promote.sh lsn-docs; want_rc 0 "lsn-promote.sh fast-forwards main of a fork and pushes it"
msha="$(fg rev-parse main)"
eq "$("$real_git" -C "$fbare" rev-parse main)" "$msha" "the fork has the promoted main"
eq "$(push_var)" "refs/heads/main=$msha" "promote of a fork: the pair of main"
eq "$(grep -c '^LEAK' "$log")" "0" "promote of a fork: no other git command saw the variable"
grep -rnE '(export|declare +-[a-zA-Z]*x|typeset +-[a-zA-Z]*x|readonly) +[^;&|]*LSN_PUSH_APPROVED|set +-a|set +-o +allexport' "$here"/*.sh "$here"/hooks/*.sh | grep -v 'lsn-prepush-scripts-test.sh' >/dev/null && bad "a script exports LSN_PUSH_APPROVED (export, declare -x or set -a)" || pass "no script exports LSN_PUSH_APPROVED (export, declare -x, set -a)"

# ---- lsn-push.sh --tag ---------------------------------------------------------------------------------------------------------------
ssh-keygen -q -t ed25519 -N '' -C test -f "$tmp/key" >/dev/null
ssh-keygen -q -t ed25519 -N '' -C other -f "$tmp/other-key" >/dev/null
printf 'test@example.com %s\n' "$(cut -d' ' -f1,2 "$tmp/key.pub")" >"$tmp/allowed-signers"
og config gpg.format ssh; og config user.signingkey "$tmp/key"; og config gpg.ssh.allowedSignersFile "$tmp/allowed-signers"
fg config gpg.format ssh; fg config user.signingkey "$tmp/key"; fg config gpg.ssh.allowedSignersFile "$tmp/allowed-signers"
og checkout -q main; msha="$(og rev-parse main)"
tags_before="$("$real_git" -C "$obare" tag | wc -l)"
run lsn-push.sh startx-context --tag v0.12.0 --approved "$msha"; want_rc 0 "--tag makes, verifies and pushes a signed tag at a commit of origin/main"
tobj="$(og rev-parse refs/tags/v0.12.0)"
eq "$("$real_git" -C "$obare" rev-parse refs/tags/v0.12.0)" "$tobj" "origin has the tag object"
eq "$(og cat-file -t refs/tags/v0.12.0)" "tag" "the tag is an annotated object"
eq "$(push_var)" "refs/tags/v0.12.0=$tobj" "tag: the variable is the pair of the TAG OBJECT"
eq "$(grep -c '^LEAK' "$log")" "0" "tag: no other git command saw the variable"
og verify-tag v0.12.0 >/dev/null 2>&1 && pass "the pushed tag verifies" || bad "the pushed tag does not verify"
run lsn-push.sh startx-context --tag v0.12.0 --approved "$msha"; want_rc 1 "a tag that origin already has is refused"; has "already has the tag" "the refusal says why"
eq "$(push_lines)" "0" "nothing was pushed for the tag that exists"
og checkout -q -b feat/lonely; commit "$own" lonely; lsha="$(og rev-parse HEAD)"; og checkout -q main
run lsn-push.sh startx-context --tag v0.12.1 --approved "$lsha"; want_rc 1 "a commit that is not on origin/main or a release branch is refused"; has "not on origin/main" "the refusal says why"
eq "$(push_lines)" "0" "nothing was pushed for a commit that origin does not have"
for bad_tag in v01.2.3 1.2.3 v1.2 v1.2.3.4 "v1.2.3;x" v1.2.3-x v1.2.3-rc.01 v1.2.3-RC.1 v1.2.3-rc.1-final v1.2.3-rc; do
  run lsn-push.sh startx-context --tag "$bad_tag" --approved "$msha"; want_rc 1 "the tag name '$bad_tag' is refused"
done
run lsn-push.sh startx-context --tag v0.12.2 --approved "${msha:0:7}"; want_rc 1 "an abbreviated hash is refused"; has "40 hex digits" "the refusal asks for the full hash"
run lsn-push.sh startx-context --tag v0.12.2 --approved "$msha" -m "x"; want_rc 1 "--tag with -m is refused"
run lsn-push.sh startx-context --tag v0.12.2 --approved "$msha" --local; want_rc 1 "--tag with --local is refused"
run lsn-push.sh lsn-docs --tag v1.0.0 --approved "$(fg rev-parse main)"; want_rc 1 "a tag in a fork (upstream) is refused"; has "without upstream" "the refusal says why"
og config --unset user.signingkey
run lsn-push.sh startx-context --tag v0.12.3 --approved "$msha"; want_rc 1 "no signing key: refused"; has "no usable signing key" "the refusal says why"
og config user.signingkey "$tmp/other-key"
run lsn-push.sh startx-context --tag v0.12.4 --approved "$msha"; want_rc 1 "a signer that the allowed signers file does not list: refused"
has "pre-push guard" "the refusal says that the tag does not pass the rules of the guard"
eq "$(og tag -l v0.12.4 | wc -l)" "0" "the tag made by that run is removed again"
eq "$(push_lines)" "0" "nothing was pushed with an unlisted signer"
eq "$("$real_git" -C "$obare" tag | wc -l)" "$((tags_before + 1))" "origin holds only the one tag that was pushed"
og config user.signingkey "$tmp/key"
run lsn-push.sh startx-context --tag v0.12.5-rc.1 --approved "$msha"; want_rc 0 "a release candidate name (vX.Y.Z-rc.N) is accepted"
og tag -d v0.12.5-rc.1 >/dev/null; "$real_git" -C "$obare" tag -d v0.12.5-rc.1 >/dev/null

# M3: a local tag that is the object of ANOTHER name (git tag v0.12.6 v0.12.0) is not published under the new name
og tag v0.12.6 v0.12.0
run lsn-push.sh startx-context --tag v0.12.6 --approved "$msha"; want_rc 1 "a local tag that is the object of another tag is refused (the name in the object is not v0.12.6)"; has "another name" "the refusal says why"
eq "$(push_lines)" "0" "nothing was pushed for the alias"
eq "$("$real_git" -C "$obare" tag -l v0.12.6 | wc -l)" "0" "origin has no v0.12.6"
og tag -d v0.12.6 >/dev/null

# M1 of round 2: GIT_CONFIG makes `git config --get` read another file (a tag of an unlisted signer must not land)
ssh-keygen -q -t ed25519 -N '' -C unlisted -f "$tmp/unlisted-key" >/dev/null
printf 'unlisted@example.com %s\n' "$(cut -d' ' -f1,2 "$tmp/unlisted-key.pub")" >"$tmp/signers-unlisted"
printf '[gpg]\n\tformat = ssh\n[user]\n\tsigningkey = %s\n[gpg "ssh"]\n\tallowedSignersFile = %s\n' "$tmp/unlisted-key" "$tmp/signers-unlisted" >"$tmp/gc-file"
og config user.signingkey "$tmp/unlisted-key"
GIT_CONFIG="$tmp/gc-file" run lsn-push.sh startx-context --tag v0.12.10 --approved "$msha"; want_rc 1 "GIT_CONFIG naming another signers file does not make an unlisted signer pass"
eq "$(push_lines)" "0" "nothing was pushed for the unlisted signer"
eq "$("$real_git" -C "$obare" tag -l v0.12.10 | wc -l)" "0" "origin has no v0.12.10"
og tag -d v0.12.10 >/dev/null 2>&1 || true
og config user.signingkey "$tmp/key"

# M3 of round 2: a replace graft that makes the lonely commit an ancestor of origin/main must not let it be tagged
if og replace --graft "$(og rev-parse origin/main)" "$lsha" 2>/dev/null; then pass "the replace graft is in place (setup)"; else bad "the replace graft could not be made (setup)"; fi
run lsn-push.sh startx-context --tag v0.12.11 --approved "$lsha"; want_rc 1 "a replace graft cannot put a commit on origin/main"; has "not on origin/main" "the refusal says why"
eq "$(push_lines)" "0" "nothing was pushed for the grafted commit"
og replace -d "$(og rev-parse origin/main)" >/dev/null 2>&1 || true

# S1 of round 3: a FORGED commit-graph that says a commit off main is an ancestor of origin/main must not let it be tagged (lsn_is_ancestor runs with core.commitGraph=false)
root="$(og rev-list --max-parents=0 main | head -1)"; og checkout -q -b feat/off "$root"; echo off >"$own/off.md"; og add -A
GIT_COMMITTER_DATE="1000000000 +0000" og commit -q -m "chore: off main"; offsha="$(og rev-parse HEAD)"; og checkout -q main; mainsha="$(og rev-parse origin/main)"
og commit-graph write --reachable --no-changed-paths && chmod u+w "$own/.git/objects/info/commit-graph" \
  && python3 -I "$here/lsn-prepush-forge-graph.py" "$own/.git/objects/info/commit-graph" "$(og rev-parse "$mainsha~1")" "$offsha" \
  && og merge-base --is-ancestor "$offsha" "$mainsha" && ! og -c core.commitGraph=false merge-base --is-ancestor "$offsha" "$mainsha" \
  && pass "the forged commit-graph makes a commit off main look like an ancestor of origin/main (setup)" || bad "the forged commit-graph does not work (setup)"
run lsn-push.sh startx-context --tag v0.12.13 --approved "$offsha"; want_rc 1 "a forged commit-graph cannot put a commit on origin/main"; has "not on origin/main" "the refusal says why"
eq "$(push_lines)" "0" "nothing was pushed for the commit that only a forged graph shows on main"
eq "$("$real_git" -C "$obare" tag -l v0.12.13 | wc -l)" "0" "origin has no v0.12.13"
og tag -d v0.12.13 >/dev/null 2>&1 || true
rm -f "$own/.git/objects/info/commit-graph"; og branch -q -D feat/off

# M2 of round 2: a registry that cannot be read is an error, never an empty list of repositories
mv "$ctx/forks.tsv" "$ctx/forks.tsv.bak"
run lsn-hooks.sh --check; want_rc 1 "--check with no forks.tsv fails (it used to say 0 and list nothing)"
run lsn-hooks.sh; want_rc 1 "the installation with no forks.tsv fails"
run lsn-sync.sh --no-push; want_rc 1 "B7 of round 3: lsn-sync.sh with no forks.tsv fails (it used to do nothing and say 0)"
run lsn-devel.sh; want_rc 1 "B7: lsn-devel.sh with no forks.tsv fails"
run lsn-status.sh --no-fetch; want_rc 1 "B7: lsn-status.sh with no forks.tsv fails"
mv "$ctx/forks.tsv.bak" "$ctx/forks.tsv"

# B5 of round 3: a missing or empty repos.tsv drops the STARTX repositories without a word: it is an error; an unreadable forks.tsv too
mv "$ctx/repos.tsv" "$ctx/repos.tsv.bak"
run lsn-hooks.sh --check; want_rc 1 "--check with no repos.tsv fails (it used to say 0 and drop the STARTX repositories)"
run lsn-hooks.sh; want_rc 1 "the installation with no repos.tsv fails"
printf '# name\trepo\tmain\tdirect\n' >"$ctx/repos.tsv"
run lsn-hooks.sh --check; want_rc 1 "--check with a repos.tsv that has no row fails"
mv "$ctx/repos.tsv.bak" "$ctx/repos.tsv"
chmod 000 "$ctx/forks.tsv"
if [[ -r "$ctx/forks.tsv" ]]; then pass "(running as a user that reads mode 000: the unreadable forks.tsv case is skipped)"; else
  run lsn-hooks.sh --check; want_rc 1 "--check with an unreadable forks.tsv fails"
fi
chmod 644 "$ctx/forks.tsv"

# M1: gpg.format is not ssh: no tag is made, and a reused OpenPGP tag is refused (throwaway GnuPG key in a private home)
# GnuPG puts its agent sockets in the home when the path is short enough, else in /run/user/<uid>/gnupg: `gpgconf --kill` at the end stops that
# agent (ours only, by its home) either way. The key is made here, in a home of its own, and never leaves it.
export GNUPGHOME="$tmp/gnupg"; mkdir -m 700 "$GNUPGHOME"
gpg --batch --quiet --pinentry-mode loopback --passphrase '' --quick-generate-key "test pgp <pgp@example.com>" ed25519 sign never >/dev/null 2>&1 || { echo "gpg could not make a throwaway key" >&2; exit 2; }
og config gpg.format openpgp
run lsn-push.sh startx-context --tag v0.12.7 --approved "$msha"; want_rc 1 "gpg.format that is not ssh: no tag is made"; has "gpg.format is not ssh" "the refusal says why"
eq "$(og tag -l v0.12.7 | wc -l)" "0" "no local tag was made"
og config gpg.format ssh
og -c gpg.format=openpgp -c user.signingkey=pgp@example.com tag -s -m x v0.12.7 "$msha"
run lsn-push.sh startx-context --tag v0.12.7 --approved "$msha"; want_rc 1 "a reused OpenPGP-signed local tag is refused"
eq "$(push_lines)" "0" "nothing was pushed for the OpenPGP tag"
eq "$(og tag -l v0.12.7 | wc -l)" "1" "the tag of an earlier run is not removed by this run (not made here)"
og tag -d v0.12.7 >/dev/null
gpgconf --homedir "$GNUPGHOME" --kill all >/dev/null 2>&1 || true

# M4: an unsigned local tag replaced by a signed one of the same name (git replace) is judged as it is sent: refused
og tag -s -m x v0.12.8-tmp "$msha"; sobj="$(og rev-parse v0.12.8-tmp)"; og tag -d v0.12.8-tmp >/dev/null
printf 'object %s\ntype commit\ntag v0.12.8\ntagger t <t@example.com> 1 +0000\n\nunsigned\n' "$msha" >"$tmp/unsigned-tag"
uobj="$("$real_git" -C "$own" hash-object -t tag -w "$tmp/unsigned-tag")"; og update-ref refs/tags/v0.12.8 "$uobj"
og replace "$uobj" "$sobj" 2>/dev/null || true
run lsn-push.sh startx-context --tag v0.12.8 --approved "$msha"; want_rc 1 "an unsigned tag that a replace ref shows as signed is refused"
eq "$(push_lines)" "0" "nothing was pushed for the replaced tag"
og replace -d "$uobj" >/dev/null 2>&1 || true; og tag -d v0.12.8 >/dev/null

# push.followTags=true must not make a script's push fail or carry an unapproved tag
og config push.followTags true
og checkout -q devel; commit "$own" ft1
og tag -a -m ft ft-tag devel
run lsn-push.sh startx-context; want_rc 0 "push.followTags=true and an annotated local tag on the pushed commit: lsn-push.sh pushes devel and no tag"
eq "$("$real_git" -C "$obare" tag -l ft-tag | wc -l)" "0" "the tag of the pushed commit did not go with it"
og tag -d ft-tag >/dev/null
og checkout -q -b feat/ft2 devel; commit "$own" ft2; og tag -a -m ft ft-tag2 HEAD
run lsn-push.sh startx-context; want_rc 0 "push.followTags=true and an annotated local tag on a feature branch: lsn-push.sh pushes the branch and no tag"
eq "$("$real_git" -C "$obare" tag -l ft-tag2 | wc -l)" "0" "the tag of the pushed feature branch did not go with it"
og tag -d ft-tag2 >/dev/null; og checkout -q devel; og branch -q -D feat/ft2
og config --unset push.followTags; og checkout -q main
# every push of a script that sets the variable, or forces a branch, carries --no-follow-tags
push_files=(); for f in "$here"/lsn-*.sh; do [[ "$f" == *-test.sh ]] || push_files+=("$f"); done
n_push="$(grep -hE "push .*(LSN_PUSH_APPROVED=|force-with-lease)|(LSN_PUSH_APPROVED=|force-with-lease).* push " "${push_files[@]}" | grep -v -E "^[[:space:]]*#" | grep -c "git " || true)"
n_nft="$(grep -hE "push .*(LSN_PUSH_APPROVED=|force-with-lease)|(LSN_PUSH_APPROVED=|force-with-lease).* push " "${push_files[@]}" | grep -v -E "^[[:space:]]*#" | grep "git " | grep -c -e "--no-follow-tags" || true)"
[[ "$n_push" -gt 0 && "$n_push" == "$n_nft" ]] && pass "every push with a pair or a force carries --no-follow-tags ($n_nft of $n_push)" || bad "a push with a pair or a force has no --no-follow-tags ($n_nft of $n_push)"

# S7: the origin URL in a refusal never shows its userinfo
fg remote set-url origin 'https://someone:notasecret@github.com/other/repo.git'
run lsn-push.sh lsn-docs --local; want_rc 1 "an origin that is not the fork is refused"
hasnt "notasecret" "the refusal does not print the userinfo of the URL"; has "***@" "the userinfo is masked"
fg remote set-url origin https://github.com/startxfr/lsn-docs.git

# ---- the install check sees what moves the hooks away ----------------------------------------------------------------------------------
run lsn-hooks.sh --check startx-context; want_rc 0 "--check is still happy"
og config extensions.worktreeConfig true; og worktree add -q "$tmp/wt" main 2>/dev/null || og worktree add -q "$tmp/wt" -b wt-branch
"$real_git" -C "$tmp/wt" config --worktree core.hooksPath /dev/null
run lsn-hooks.sh --check startx-context; want_rc 1 "--check fails when a worktree sets its own hooks path"; has "worktree" "it names the worktree"
"$real_git" -C "$tmp/wt" config --worktree --unset core.hooksPath
run lsn-hooks.sh --check startx-context; want_rc 0 "--check is happy again once the worktree setting is gone"
chmod a-x "$own/.git/hooks/lsn/pre-push-refs.sh"
run lsn-hooks.sh --check startx-context; want_rc 1 "--check fails when a stage is not executable"
chmod a+x "$own/.git/hooks/lsn/pre-push-refs.sh"
printf '# changed\n' >>"$own/.git/hooks/pre-push"
run lsn-hooks.sh --check startx-context; want_rc 1 "--check fails when the dispatcher differs from the file of the context"
run lsn-hooks.sh startx-context; want_rc 0 "lsn-hooks.sh installs again"
run lsn-hooks.sh --check startx-context; want_rc 0 "--check is happy after the new install"
og worktree remove --force "$tmp/wt" 2>/dev/null

echo
if ((fails)); then echo "$fails check(s) failed"; exit 1; fi
echo "all checks passed"
