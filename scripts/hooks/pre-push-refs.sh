#!/usr/bin/env bash
# Pre-push guard for the protected refs of a workspace repository (ADR-0030). A stage of the pre-push chain, run before the address and key id
# scan (ADR-0018): installed as .git/hooks/lsn/pre-push-refs.sh by scripts/lsn-hooks.sh. It judges the REFS that the push updates, as git hands
# them over (the remote name and URL as $1 and $2, and on stdin one line per ref: <local ref> <local sha> <remote ref> <remote sha>), never the
# text of a command. One failed rule refuses the whole push: nothing moves.
#
#  1. The remote `upstream`, or a URL one of whose path or host tokens is an upstream organisation (case-insensitive, https, ssh://,
#     scp-like git@host:org/repo, git://, with or without .git, percent-decoded): refused for every ref.
#  2. A protected ref is refs/heads/release/*, main, master, devel and every refs/tags/*. A feature branch is not touched by this stage.
#  3. A protected ref is updated only when LSN_PUSH_APPROVED lists the REMOTE ref (the destination, an exact string) with the exact local sha.
#     LSN_PUSH_APPROVED is "<ref>=<40 hex> <ref>=<40 hex> ..." on the command line of one push. Strict: every token must be
#     refs/(heads|tags)/<name>=<40 hex> separated by single spaces, two pairs for one ref are refused, and anything else refuses the whole push,
#     also a push with no protected ref. A pair for a ref that the push does not carry is ignored.
#  4. A deletion of a protected ref is refused always.
#  5. main, master, devel and release/* are fast-forward only, always, with or without the variable: the remote sha must be known locally and an
#     ancestor of the local sha.
#  6. A tag is created, never updated: a tag that the remote already has is refused. The local object must be an annotated tag object that
#     points straight to a commit and whose SSH signature verifies against the allowed signers file of the git configuration (gpg.format ssh,
#     gpg.ssh.allowedSignersFile set, existing and not empty). The sha of a tag pair is that of the tag object.
#  7. Fail closed: an unparsable line, a missing tool, a failed check for any reason refuses the push. All of stdin is read before any decision.
# The variable is not a secret: a session can set it. This stage catches a mistake and is not a boundary; the boundary is the server (ADR-0030).
# The messages name the ref and the rule, never the value of the variable. Never bypass it with --no-verify (rule R10).
set -euo pipefail

# The upstream organisations: the same list as LSN_UPSTREAM_ORGS in scripts/lib.sh (scripts/lsn-upstream-orgs-test.sh checks that they agree).
upstream_orgs=(suitenumerique suiteterritoriale gristlabs)

top="$(git rev-parse --show-toplevel 2>/dev/null || git rev-parse --absolute-git-dir 2>/dev/null || echo "?")"
name="$(basename "$top")"
refuse() { printf '\n[lsn] push refused in %s: %s\n' "$name" "$1" >&2; exit 1; }

remote_name="${1:-}"
remote_url="${2:-}"
# All of stdin first (D7). The sentinel keeps the trailing newlines out of the way; a push without any ref sends nothing.
stdin_all="$(cat; printf x)"
stdin_all="${stdin_all%x}"

zero="0000000000000000000000000000000000000000"
sha_re='^[0-9a-f]{40}$'

# ---- 1. the remote ------------------------------------------------------------------------------------------------------------------
url_names_upstream_org() { # <url>: any token of the decoded URL is an upstream organisation
  local u="$1" dec tok o
  local -a toks
  dec="$(printf '%s' "$u" | sed 's/%\([0-9A-Fa-f][0-9A-Fa-f]\)/\\x\1/g')" || return 0     # cannot decode: take it as upstream
  dec="$(printf '%b' "$dec")" || return 0
  dec="${dec,,}"
  IFS=$'/:@ \t\n' read -r -d '' -a toks <<<"$dec" || true
  for tok in "${toks[@]}"; do
    tok="${tok%.git}"
    [[ -n "$tok" ]] || continue
    for o in "${upstream_orgs[@]}"; do
      [[ "$tok" == "$o" ]] && return 0
    done
  done
  return 1
}
[[ "${remote_name,,}" != "upstream" ]] || refuse "the remote is 'upstream': a push to the upstream repository is forbidden"
if url_names_upstream_org "$remote_url"; then
  refuse "the URL of the remote names an upstream organisation: a push to it is forbidden"
fi

# ---- the approvals (D1) ------------------------------------------------------------------------------------------------------------
declare -A approved=()
if [[ -n "${LSN_PUSH_APPROVED:-}" ]]; then
  tok_re='refs/(heads|tags)/[^[:space:]=]+=[0-9a-f]{40}'
  all_re="^${tok_re}( ${tok_re})*\$"
  [[ "$LSN_PUSH_APPROVED" =~ $all_re ]] || refuse "LSN_PUSH_APPROVED is not a list of <full ref>=<40 hex> pairs separated by single spaces"
  IFS=' ' read -r -a pairs <<<"$LSN_PUSH_APPROVED"
  for p in "${pairs[@]}"; do
    pref="${p%%=*}"; psha="${p#*=}"
    [[ "$psha" =~ $sha_re ]] || refuse "LSN_PUSH_APPROVED holds a sha that is not 40 hex digits"
    [[ -z "${approved[$pref]+x}" ]] || refuse "LSN_PUSH_APPROVED holds two pairs for $pref"
    approved[$pref]="$psha"
  done
fi

# ---- parse every line of the push, then decide --------------------------------------------------------------------------------------
declare -a l_ref=() l_sha=() r_ref=() r_sha=()
while IFS= read -r line; do
  [[ -n "$line" ]] || continue
  read -r a b c d extra <<<"$line"
  [[ -n "${d:-}" && -z "${extra:-}" ]] || refuse "git handed over a line that cannot be read"
  [[ "$b" =~ $sha_re && "$d" =~ $sha_re ]] || refuse "git handed over a sha that is not 40 hex digits"
  [[ "$c" == refs/* ]] || refuse "git handed over a destination that is not a full ref"
  l_ref+=("$a"); l_sha+=("$b"); r_ref+=("$c"); r_sha+=("$d")
done <<<"$stdin_all"

protected() { # <remote ref>
  local r="${1,,}"
  case "$r" in
    refs/heads/release/* | refs/heads/main | refs/heads/master | refs/heads/devel | refs/tags/*) return 0 ;;
  esac
  return 1
}

verify_tag() { # <tag object sha> (rule 6)
  local obj="$1" fmt signers kind peeled direct hdr
  kind="$(git cat-file -t "$obj" 2>/dev/null)" || return 1
  [[ "$kind" == tag ]] || return 1
  peeled="$(git cat-file -t "$obj^{}" 2>/dev/null)" || return 1
  [[ "$peeled" == commit ]] || return 1
  hdr="$(git cat-file tag "$obj" 2>/dev/null)" || return 1
  direct="$(awk '/^type /{print $2; exit} /^$/{exit}' <<<"$hdr")"
  [[ "$direct" == commit ]] || return 1
  fmt="$(git config --get gpg.format 2>/dev/null || true)"
  [[ "$fmt" == ssh ]] || return 1
  signers="$(git config --type=path --get gpg.ssh.allowedSignersFile 2>/dev/null || true)"
  [[ -n "$signers" && -f "$signers" && -s "$signers" ]] || return 1
  git verify-tag "$obj" >/dev/null 2>&1
}

i=0
while ((i < ${#r_ref[@]})); do
  lref="${l_ref[$i]}" lsha="${l_sha[$i]}" rref="${r_ref[$i]}" rsha="${r_sha[$i]}"
  i=$((i + 1))
  protected "$rref" || continue
  # 4. deletion
  [[ "$lsha" != "$zero" ]] || refuse "$rref is protected: a deletion of it is always refused"
  # 3. approval: the remote ref, exact, and the exact local sha
  [[ "${approved[$rref]:-}" == "$lsha" ]] || refuse "$rref is protected and this push has no approval for it with this commit (LSN_PUSH_APPROVED, set by the lsn-* scripts)"
  case "$rref" in
    refs/tags/*)
      # 6. a tag is created, never updated; an annotated, signed object that points to a commit
      [[ "$rsha" == "$zero" ]] || refuse "$rref already exists on the remote: a published tag is never updated"
      verify_tag "$lsha" || refuse "$rref is not a signed annotated tag that points to a commit, or its signature does not verify against the allowed signers"
      ;;
    *)
      # 5. fast-forward only
      [[ "$(git cat-file -t "$lsha" 2>/dev/null || true)" == commit ]] || refuse "$rref is a branch: the pushed object is not a commit"
      if [[ "$rsha" != "$zero" ]]; then
        [[ "$(git cat-file -t "$rsha" 2>/dev/null || true)" == commit ]] || refuse "$rref is at a commit that this clone does not have: fetch first"
        git merge-base --is-ancestor "$rsha" "$lsha" 2>/dev/null || refuse "$rref would not be a fast-forward: main, devel and release branches are never rewritten"
      fi
      ;;
  esac
done
exit 0
