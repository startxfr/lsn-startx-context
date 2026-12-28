#!/bin/bash -p
# Pre-push guard for the protected refs of a workspace repository (ADR-0030). A stage of the pre-push chain, run before the address and key id
# scan (ADR-0018): installed as .git/hooks/lsn/pre-push-refs.sh by scripts/lsn-hooks.sh. It judges the REFS that the push updates, as git hands
# them over (the remote name and URL as $1 and $2, and on stdin one line per ref: <local ref> <local sha> <remote ref> <remote sha>), never the
# text of a command. One failed rule refuses the whole push: nothing moves.
#
#  1. The remote `upstream`, or a URL one of whose tokens is an upstream organisation (case-insensitive, https, ssh://, scp-like
#     git@host:org/repo, git://, with or without .git, percent-decoded once): refused for every ref. The URL is cut at every character that is
#     not a-z, 0-9, dot, dash or underscore; a URL with a backslash, a byte outside printable ASCII, or a % left after one decoding is refused.
#  2. A protected ref is refs/heads/release/*, main, master, devel, stable and every refs/tags/*. A feature branch is not touched by this stage.
#  3. A protected ref is updated only when LSN_PUSH_APPROVED lists the REMOTE ref (the destination, an exact string) with the exact local sha.
#     LSN_PUSH_APPROVED is "<ref>=<40 hex> <ref>=<40 hex> ..." on the command line of one push. Strict: every token must be
#     refs/(heads|tags)/<name>=<40 hex> separated by single spaces, two pairs for one ref are refused, and anything else refuses the whole push,
#     also a push with no protected ref. A pair for a ref that the push does not carry is ignored.
#  4. A deletion of a protected ref is refused always.
#  5. main, master, devel and release/* are fast-forward only, always, with or without the variable: the remote sha must be known locally and an
#     ancestor of the local sha.
#  6. A tag is created, never updated: a tag that the remote already has is refused. The local object must be an annotated tag object that
#     points straight to a commit, whose `tag <name>` header is the name of the ref, and whose signature is an SSH signature (every armour line
#     of the object is the SSH one: a PGP or X.509 tag is refused) that verifies against the allowed signers file of the git configuration
#     (gpg.format ssh, gpg.ssh.allowedSignersFile an absolute path, existing and not empty), with the verifier programs pinned. The sha of a tag
#     pair is that of the tag object.
#  7. Fail closed: an unparsable line, a missing tool, a failed check for any reason refuses the push. All of stdin is read before any decision,
#     and a failure of that read refuses the push (also when this stage runs alone, without the dispatcher).
#  8. The objects are judged as they are sent: replace refs and grafts are switched off (a graft file in the repository refuses the push), and
#     the -c / --config-env settings of the push (GIT_CONFIG_PARAMETERS, GIT_CONFIG_COUNT) are not read.
# The variable is not a secret: a session can set it. This stage catches a mistake and is not a boundary; the boundary is the server (ADR-0030).
# The messages name the ref and the rule, never the value of the variable. Never bypass it with --no-verify (rule R10).
# PATH: the shebang is /bin/bash -p and the signature check uses /usr/bin/ssh-keygen, stat and readlink by absolute path, but git, awk, cat and
# basename are found on the PATH of the caller: a caller that controls PATH controls those (a written limit, ADR-0030).
set -euo pipefail
unset BASH_ENV ENV                            # the stages that this one starts (git, hooks of git) never source them
# A closed standard input is refused before anything else: a command substitution would hand the closed descriptor 0 to its own pipe, and the
# read below would wait for itself for ever.
{ : 9<&0; } 2>/dev/null || { printf '\n[lsn] push refused: standard input is closed\n' >&2; exit 1; }
# A graft file named in the environment of the push is refused (the value /dev/null, which the scripts of the workspace set, is let through).
if [[ -n "${GIT_GRAFT_FILE:-}" && "${GIT_GRAFT_FILE:-}" != /dev/null ]]; then
  printf '\n[lsn] push refused: GIT_GRAFT_FILE is set: the history that git would send is not the one that the checks see\n' >&2; exit 1
fi
# The approval is copied out of the environment at once, so that no git or ssh-keygen that this stage runs ever sees it.
approved_raw="${LSN_PUSH_APPROVED:-}"
unset LSN_PUSH_APPROVED                      # no git or ssh-keygen that this stage runs sees the variable
# `bash -p` (the shebang) ignores BASH_ENV, SHELLOPTS and the functions of the environment. Of the configuration of the push, -c, --config-env,
# GIT_CONFIG, GIT_CONFIG_PARAMETERS and GIT_CONFIG_COUNT are not read (GIT_CONFIG makes `git config --get` read another file). GIT_CONFIG_GLOBAL,
# GIT_CONFIG_SYSTEM, HOME and XDG_CONFIG_HOME still choose the global and system files: a written limit (ADR-0030), not refused here. The
# commit-graph is not used (a forged one can say that any commit is an ancestor of another): the commands of this stage run with
# core.commitGraph=false. advice.graftFileDeprecated=false keeps git 2.47 from printing its hint about GIT_GRAFT_FILE=/dev/null on every command.
export LC_ALL=C GIT_NO_REPLACE_OBJECTS=1
unset GIT_CONFIG GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT GIT_GRAFT_FILE
export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=core.commitGraph GIT_CONFIG_VALUE_0=false GIT_CONFIG_KEY_1=advice.graftFileDeprecated GIT_CONFIG_VALUE_1=false

# The upstream organisations: the same list as LSN_UPSTREAM_ORGS in scripts/lib.sh (scripts/lsn-upstream-orgs-test.sh checks that they agree).
upstream_orgs=(suitenumerique suiteterritoriale gristlabs numerique-gouv)

top="$(git rev-parse --show-toplevel 2>/dev/null || git rev-parse --absolute-git-dir 2>/dev/null || echo "?")"
name="$(basename "$top")"
refuse() { printf '\n[lsn] push refused in %s: %s\n' "$name" "$1" >&2; exit 1; }

remote_name="${1:-}"
remote_url="${2:-}"
# All of stdin first (D7). The sentinel keeps the trailing newlines out of the way; a push without any ref sends nothing. A failed read (no cat, a
# closed or unreadable stdin) refuses the push: the status is that of cat, and the sentinel must be there before it is stripped.
stdin_all="$(cat && printf x)" || refuse "standard input could not be read"
[[ "${stdin_all: -1}" == x ]] || refuse "standard input could not be read"
stdin_all="${stdin_all%x}"
# A graft file would change what the history looks like to the checks below.
graft_file="$(git rev-parse --path-format=absolute --git-path info/grafts 2>/dev/null)" || refuse "the git directory could not be read"
[[ ! -e "$graft_file" ]] || refuse "this repository has a graft file (info/grafts): the history that git would send is not the one that the checks see"
export GIT_GRAFT_FILE=/dev/null

zero="0000000000000000000000000000000000000000"
sha_re='^[0-9a-f]{40}$'

# ---- 1. the remote ------------------------------------------------------------------------------------------------------------------
printable_re='^[ -~]*$'
url_names_upstream_org() { # <url>: 0 = refuse (names an upstream organisation, or cannot be read with certainty), 1 = no upstream organisation
  local u="$1" dec="" rest ch tok o
  local -a toks
  ((${#u} <= 2048)) || return 0                                          # a URL of more than 2048 bytes: not read, refused
  [[ "$u" =~ $printable_re && "$u" != *\\* ]] || return 0              # a backslash or a byte outside printable ASCII: not read, refused
  rest="$u"
  while [[ "$rest" == *%* ]]; do                                        # %XX decoded once, without printf %b (it reads \c and \x in the URL)
    dec+="${rest%%\%*}"; rest="${rest#*%}"
    [[ "$rest" =~ ^([0-9A-Fa-f]{2})(.*)$ ]] || return 0
    printf -v ch "\\x${BASH_REMATCH[1]}"; dec+="$ch"; rest="${BASH_REMATCH[2]}"
  done
  dec+="$rest"
  [[ "$dec" =~ $printable_re && "$dec" != *\\* && "$dec" != *%* ]] || return 0   # a % left (double encoding), or a decoded control or non-ASCII byte
  dec="${dec,,}"
  read -r -a toks <<<"${dec//[^a-z0-9._-]/ }" || true                   # every character outside [a-z0-9._-] cuts a token (/ : @ quotes, ext::)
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
  refuse "the URL of the remote names an upstream organisation, or holds a character that this guard does not read: a push to it is forbidden"
fi

# ---- the approvals (D1) ------------------------------------------------------------------------------------------------------------
declare -A approved=()
if [[ -n "$approved_raw" ]]; then
  tok_re='refs/(heads|tags)/[^[:space:]=]+=[0-9a-f]{40}'
  all_re="^${tok_re}( ${tok_re})*\$"
  [[ "$approved_raw" =~ $all_re ]] || refuse "LSN_PUSH_APPROVED is not a list of <full ref>=<40 hex> pairs separated by single spaces"
  IFS=' ' read -r -a pairs <<<"$approved_raw"
  for p in "${pairs[@]}"; do
    pref="${p%%=*}"; psha="${p#*=}"
    [[ "$psha" =~ $sha_re ]] || refuse "LSN_PUSH_APPROVED holds a sha that is not 40 hex digits"
    [[ -z "${approved[$pref]+x}" ]] || refuse "LSN_PUSH_APPROVED holds two pairs for one ref"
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
    refs/heads/release/* | refs/heads/main | refs/heads/master | refs/heads/devel | refs/heads/stable | refs/tags/*) return 0 ;;
  esac
  return 1
}

# The ssh-keygen that verifies the signature: resolved once to an absolute path, and refused when absent. The checks below use /usr/bin/stat and
# /usr/bin/readlink by absolute path (GNU: a host whose tools are not GNU, or is not merged-usr, refuses every tag), never the ones of the PATH.
ssh_keygen=""
stat_bin=/usr/bin/stat; readlink_bin=/usr/bin/readlink
# Only a root-owned ssh-keygen in a root-owned folder that nobody else can write is used: a planted one first on an otherwise genuine PATH is
# not used. A caller that controls the whole PATH controls git too (a written limit).
not_group_or_world_writable() { # <path>
  local m
  m="$("$stat_bin" -c %a -- "$1" 2>/dev/null)" || return 1
  (((8#$m & 8#022) == 0))
}
for cand in /usr/bin/ssh-keygen /bin/ssh-keygen /usr/local/bin/ssh-keygen "$(command -v ssh-keygen 2>/dev/null || true)"; do
  [[ "$cand" == /* && -x "$cand" && -x "$stat_bin" && -x "$readlink_bin" ]] || continue
  real="$("$readlink_bin" -f -- "$cand" 2>/dev/null)" || continue
  dir="${real%/*}"
  [[ "$("$stat_bin" -c %u -- "$real" 2>/dev/null)" == 0 && "$("$stat_bin" -c %u -- "$dir" 2>/dev/null)" == 0 ]] || continue
  not_group_or_world_writable "$real" && not_group_or_world_writable "$dir" || continue
  ssh_keygen="$real"; break
done

verify_tag() { # <tag object sha> <tag name> (rule 6)
  local obj="$1" want="$2" fmt signers kind peeled direct hdr tagname line armour=0
  [[ -n "$ssh_keygen" ]] || return 1
  kind="$(git cat-file -t "$obj" 2>/dev/null)" || return 1
  [[ "$kind" == tag ]] || return 1
  peeled="$(git cat-file -t "$obj^{}" 2>/dev/null)" || return 1
  [[ "$peeled" == commit ]] || return 1
  hdr="$(git cat-file tag "$obj" 2>/dev/null)" || return 1
  direct="$(awk '/^type /{print $2; exit} /^$/{exit}' <<<"$hdr")"
  [[ "$direct" == commit ]] || return 1
  # the name inside the object is the name of the ref: an old signed object cannot be replayed under a new name
  tagname="$(awk '/^tag /{print substr($0, 5); exit} /^$/{exit}' <<<"$hdr")"
  [[ -n "$tagname" && "$tagname" == "$want" ]] || return 1
  # git verify-tag takes the verifier from the armour of the object, not from gpg.format: every armour line must be the SSH one
  while IFS= read -r line; do
    if [[ "$line" == "-----BEGIN "* ]]; then
      [[ "$line" == "-----BEGIN SSH SIGNATURE-----" ]] || return 1
      armour=1
    fi
  done <<<"$hdr"
  ((armour)) || return 1
  fmt="$(git config --get gpg.format 2>/dev/null || true)"
  [[ "$fmt" == ssh ]] || return 1
  signers="$(git config --type=path --get gpg.ssh.allowedSignersFile 2>/dev/null || true)"
  [[ "$signers" == /* && -f "$signers" && -s "$signers" ]] || return 1       # absolute: a relative path would resolve to committed content
  git -c gpg.format=ssh -c gpg.ssh.allowedSignersFile="$signers" -c gpg.ssh.program="$ssh_keygen" \
    -c gpg.program=false -c gpg.openpgp.program=false -c gpg.x509.program=false verify-tag "$obj" >/dev/null 2>&1
}

i=0
while ((i < ${#r_ref[@]})); do
  lref="${l_ref[$i]}" lsha="${l_sha[$i]}" rref="${r_ref[$i]}" rsha="${r_sha[$i]}"
  i=$((i + 1))
  protected "$rref" || continue
  # 4. deletion
  [[ "$lsha" != "$zero" ]] || refuse "$rref is protected: a deletion of it is always refused"
  # 3. approval: the remote ref, exact, and the exact local sha
  [[ "${approved[$rref]:-}" == "$lsha" ]] || refuse "$rref is protected and this push has no approval for it with this commit: use scripts/lsn-push.sh, lsn-sync.sh or lsn-promote.sh, and never set the approval by hand"
  case "${rref,,}" in
    refs/tags/*)
      # 6. a tag is created, never updated; an annotated, signed object that points to a commit
      [[ "$rsha" == "$zero" ]] || refuse "$rref already exists on the remote: a published tag is never updated"
      verify_tag "$lsha" "${rref#refs/tags/}" || refuse "$rref is not an annotated tag of that name, SSH-signed, that points to a commit, with a signature that verifies against the allowed signers"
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
