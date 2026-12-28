#!/usr/bin/env bash
# Claude Code PreToolUse hook (matcher: Bash). Blocks commands that would break
# the STARTX contribution rules (docs/rules.md). Exit code 2 = command refused,
# the message on stderr is shown to Claude.
#
# This is a safety net, not a sandbox: the authoritative protection is the
# disabled push URL of every `upstream` remote (scripts/lib.sh).
set -uo pipefail

input="$(cat)"
cmd="$(printf '%s' "$input" | jq -r '.tool_input.command // empty' 2>/dev/null)"
cwd="$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)"
[[ -n "$cmd" ]] || exit 0

UPSTREAM_ORGS_RE='(suitenumerique|suiteterritoriale|gristlabs|numerique-gouv)'

deny() {
  printf 'Blocked by lsn-startx-context guard (docs/rules.md): %s\n' "$1" >&2
  exit 2
}

# A GitHub owner is case-insensitive (GristLabs/grist-core is gristlabs/grist-core), and so is an HTTP method: match without case.
ci_match() { shopt -s nocasematch; [[ "$1" =~ $2 ]]; local rc=$?; shopt -u nocasematch; return $rc; }

# A fork's main and devel (ADR-0008) are only pushed by these scripts.
allow_main_push=0
[[ "$cmd" =~ lsn-(sync|merge|promote|devel)\.sh ]] && allow_main_push=1

# target_repo SUBCOMMAND: top level of the repository a `git [-C dir] SUBCOMMAND`
# acts on, taking a leading `cd dir &&` into account. Empty if unknown.
target_repo() {
  local sub="$1" dir="$cwd" d
  if [[ "$cmd" =~ ^[[:space:]]*cd[[:space:]]+([^[:space:]\;\&\|]+) ]]; then
    d="${BASH_REMATCH[1]}"; d="${d/#\~/$HOME}"
    [[ "$d" = /* ]] && dir="$d" || dir="$dir/$d"
  fi
  if [[ "$cmd" =~ git[[:space:]]+-C[[:space:]]+([^[:space:]]+)[[:space:]]+$sub ]]; then
    d="${BASH_REMATCH[1]}"; d="${d/#\~/$HOME}"
    [[ "$d" = /* ]] && dir="$d" || dir="$dir/$d"
  fi
  [[ -n "$dir" ]] && git -C "$dir" rev-parse --show-toplevel 2>/dev/null || true
}

# is_fork TOP: the repository has an `upstream` remote, so it is a fork whose
# main and devel are managed by the lsn-* scripts.
is_fork() { git -C "$1" remote get-url upstream >/dev/null 2>&1; }

# own_direct_devel TOP: for a STARTX repository listed in repos.tsv (ADR-0016),
# print its 4th column (now "yes" for all, ADR-0019); nothing for other repositories.
LSN_CTX_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
own_direct_devel() {
  [[ -f "$LSN_CTX_DIR/repos.tsv" ]] || return 0
  awk -F'\t' -v n="$(basename "$1")" '!/^[[:space:]]*#/ && $1 == n { print $4 }' "$LSN_CTX_DIR/repos.tsv"
}
# is_managed TOP: a fork, or a STARTX repository whose main and devel are only
# moved by the lsn-* scripts.
is_managed() { is_fork "$1" || [[ -n "$(own_direct_devel "$1")" ]] || origin_is_startx "$1"; }
# origin_is_startx TOP: the origin of the clone is a STARTX repository (startxfr/lsn-*), whatever the folder is called
origin_is_startx() {
  local u; u="$(git -C "$1" remote get-url origin 2>/dev/null || true)"
  shopt -s nocasematch; [[ "$u" =~ github\.com[:/]startxfr/lsn- ]]; local rc=$?; shopt -u nocasematch; return $rc
}

# --- git push --------------------------------------------------------------
if [[ "$cmd" =~ git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+push ]]; then
  if [[ "$cmd" =~ push[^\;\&\|]*[[:space:]]upstream([[:space:]]|$) ]]; then
    deny "pushing to the 'upstream' remote is forbidden. Push to the startxfr fork (origin) instead."
  fi
  if ci_match "$cmd" "github\\.com[:/]$UPSTREAM_ORGS_RE/"; then
    deny "pushing to an upstream organisation repository is forbidden."
  fi
  # Forks and the STARTX repositories of repos.tsv (ADR-0008, ADR-0016): their
  # main and devel are only pushed by the lsn-* scripts.
  # If the target repository cannot be determined, refuse to be safe.
  if ((allow_main_push == 0)) && [[ "$cmd" =~ push[^\;\&\|]*([[:space:]]|:)(main|master|devel)([[:space:]]|$) ]]; then
    top="$(target_repo push)"
    if [[ -z "$top" ]] || is_managed "$top" || ci_match "$cmd" 'github\.com[:/]startxfr/lsn-'; then
      deny "pushing main or devel of $(basename "${top:-this repository}") by hand is forbidden. Push devel with scripts/lsn-push.sh (ADR-0019); main moves with scripts/lsn-sync.sh and lsn-promote.sh."
    fi
  fi
fi

# --- pull requests stay manual ---------------------------------------------
if [[ "$cmd" =~ gh[[:space:]]+pr[[:space:]]+(create|merge|review|comment|edit|close|reopen|ready) ]]; then
  deny "pull requests are opened and managed by hand for now. Give the user the compare URL printed by scripts/lsn-promote.sh (to upstream) or scripts/lsn-push.sh (inside the fork)."
fi

# --- any GitHub write on upstream organisations ----------------------------
if [[ "$cmd" =~ gh[[:space:]] ]] && ci_match "$cmd" "$UPSTREAM_ORGS_RE/"; then
  if [[ "$cmd" =~ gh[[:space:]]+(issue|release|repo|label|workflow|run|secret|variable|gist)[[:space:]]+(create|edit|delete|close|reopen|comment|transfer|rename|archive|unarchive|sync|run|set|enable|disable|cancel|rerun|lock|pin) ]]; then
    deny "write actions on upstream repositories are forbidden."
  fi
  if [[ "$cmd" =~ gh[[:space:]]+api ]]; then
    if ci_match "$cmd" "(-X|--method)[[:space:]=]*(POST|PUT|PATCH|DELETE)"; then
      deny "write API calls on upstream repositories are forbidden."
    fi
    # gh api sends a POST as soon as it has fields or a body, with no -X at all, unless the method is GET on purpose.
    if ! ci_match "$cmd" "(-X|--method)[[:space:]=]*GET" && [[ "$cmd" =~ (^|[[:space:]])(-[A-Za-z]*[fF][^[:space:]]*|--field|--raw-field|--input)([[:space:]=]|$) ]]; then
      deny "a gh api call with fields or --input is a POST (a write) on an upstream repository: forbidden. Add -X GET for a read with parameters."
    fi
  fi
fi
# A GraphQL mutation is a write whatever the target (the target is a node id, not a name that we can match).
# `graphql` is a token of the call, wherever the options put it (gh api --method POST graphql, gh api -H x:y graphql); `query=@file` hides the query.
if [[ "$cmd" =~ gh[[:space:]]+api[[:space:]]+([^\;\&\|]*[[:space:]])?graphql([[:space:]]|$) ]] && { ci_match "$cmd" "mutation" || [[ "$cmd" =~ query=@ || "$cmd" =~ (^|[[:space:]])--input([[:space:]=]|$) ]]; }; then
  deny "a GraphQL mutation (or a GraphQL call with --input) can write to an upstream repository: forbidden. Ask the user."
fi

# --- no commit on main of a fork or STARTX repository ---------------------
# devel is the single working branch (ADR-0019): direct commits on it are allowed.
if [[ "$cmd" =~ git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+commit ]] && [[ -n "$cwd" ]]; then
  top="$(target_repo commit)"
  if [[ -n "$top" && "$(basename "$top")" == lsn-* ]] && is_managed "$top"; then
    br="$(git -C "$top" symbolic-ref --quiet --short HEAD 2>/dev/null || true)"
    if [[ "$br" == "main" || "$br" == "master" ]]; then
      deny "committing on $br of $(basename "$top") is forbidden: work on devel (ADR-0019); main only receives devel (scripts/lsn-promote.sh) and upstream (scripts/lsn-sync.sh)."
    fi
  fi
fi

# --- no bypass of the git hooks (R10, ADR-0018) -----------------------------
# The pre-commit hook scans for secrets: do not skip, redirect or delete it.
if [[ "$cmd" =~ git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+commit ]] &&
   [[ "$cmd" =~ commit[^\;\&\|]*[[:space:]](--no-verify|-[A-Za-z]*n[A-Za-z]*)([[:space:]]|$) ]]; then
  deny "git commit --no-verify (-n) skips the secret-scanning pre-commit hook. Fix the finding instead; for a false positive use gitleaks:allow or .gitleaksignore (ADR-0018)."
fi
# git options before the sub-command (`-C dir`, `-c x=y`, `--no-pager`); the option itself, abbreviated (`--no-veri`, `--no-verif`; git refuses
# `--no-v` as ambiguous, and `--no-verbose` is another option), possibly quoted
push_re='git([[:space:]]+-[^[:space:]]+([[:space:]]+[^-[:space:]][^[:space:]]*)?)*[[:space:]]+push[^;&|]*[[:space:]]['"'"'"]?--no-veri[[:alnum:]-]*([[:space:];&|)"'"'"']|$)'
if [[ "$cmd" =~ $push_re ]]; then
  deny "a push with --no-verify skips the pre-push address and key id scan. Fix the finding instead (ADR-0018)."
fi
# an alias that hides the option (git -c alias.x='push --no-verify' x): refused when the same command holds all three
if [[ "$cmd" =~ alias\. && "$cmd" =~ push && "$cmd" =~ --no-veri ]]; then
  deny "an alias that runs a push with --no-verify skips the pre-push address and key id scan (ADR-0018)."
fi
shopt -s nocasematch                                # core.hooksPath is not case sensitive in git
if [[ "$cmd" =~ -c[[:space:]]*[\'\"]?core\.hooksPath ]] ||
   [[ "$cmd" =~ config[^\;\&\|]*core\.hooksPath[[:space:]]+[^[:space:]-] ]]; then
  deny "changing core.hooksPath disables the secret-scanning pre-commit hook (ADR-0018)."
fi
shopt -u nocasematch
# the hooks and their copies are managed by scripts/lsn-hooks.sh: no rm, mv, cp, chmod, tee, sed -i, redirection... on them
# (rm of pre-push.local is refused too, on purpose: edit your own hook through scripts/lsn-hooks.sh and its .local convention)
hooks_target='\.git/hooks/(pre-(commit|push)|lsn/)'
if [[ "$cmd" =~ (rm|mv|cp|chmod|truncate|ln|tee|install|dd|sed[[:space:]]+-[^[:space:]]*i|perl[[:space:]]+-[^[:space:]]*i)[[:space:]][^\;\&\|]*$hooks_target ]] ||
   [[ "$cmd" =~ \>\>?[[:space:]]*[^[:space:]]*$hooks_target ]]; then
  deny "the pre-commit and pre-push hooks, and their copies in .git/hooks/lsn/, are managed by scripts/lsn-hooks.sh (ADR-0018); do not edit or remove them by hand."
fi
# Known limits: a `-X GET` anywhere in a compound command (a write, then a read with -X GET, on one line) exempts the fields of the
# whole line (the check reads the line, not each command); aliases, GIT_CONFIG_* variables and a script that does the same are not seen. This guard is a safety net against
# mistakes, not a boundary against a hostile agent (the pre-push hook and the review of lsn-security are the other layers).

# --- ADR-0030 D5, version 5: rules that a hook of the PreToolUse kind can add, and cannot prove -----------------------------------------------
# NO REGRESSION BY CONSTRUCTION. Every check above this line is the live hook (plus a few extra refusals of the same kind), and it ran FIRST, on
# the raw text, unchanged. Nothing below can skip it: a shortcut here (the readers-only line, the cd prefix, the heredoc and message strips, the
# removal of quotes) only decides whether the NEW rules below look at a line. This block only adds refusals. The false positives of the live hook
# stay (a command that spells a refused text is refused even in a grep or a message: write it with the Write tool, or split it).
# These rules read views of the command. A text guard stays a text guard: see the limits at the end of this file.
nl=$'\n'
cj="${cmd//\\$'\n'/}"                                                           # a backslash-newline pair is a line continuation: the shell joins the words
sep_re='[^;&|]*'                                                                 # one simple command (it may span words, not a separator)
val_re='[[:space:]]+[^[:space:];&|<>-]'                                          # a value follows (not a redirection, a separator or an option)
eow='([[:space:]]|$)'                                                            # the end of a word
git_opts_re='([[:space:]]+-[^[:space:]]+([[:space:]]+[^-[:space:]][^[:space:]]*)?)*'   # git -C dir -c k=v --no-pager ... before the sub-command
git_ro_opts_re='([[:space:]]+(-C[[:space:]]+[^[:space:]]+|--no-pager|--paginate|-P|-p))*'   # the options of a reader: never -c or --config-env
qc="'\""                                                                         # the quote characters
prot_push_re="push[^;&|]*[[:space:]:+][${qc}]*(refs/heads/)?(main|master|devel|stable|release/[^[:space:];&|${qc}]+)[${qc}]*([[:space:];&|)]|\$)"   # a protected branch (ADR-0008, ADR-0030) by its short or full name, after a plus or a quote

# 1. A line of readers only (grep, git grep, git log, cat, echo...): the words in it are text, never a setting or a command, so the new rules skip it.
#    Fail closed: no shortcut when the raw text holds $( or a backtick (a substitution runs inside double quotes), $' or $" (ANSI-C and translated
#    strings: their quoting is not the one that is removed here), a program option; the quoted strings are removed left to right and, if ANY quote,
#    backslash, separator, redirection or parenthesis is left, the line is not a reader line. A leading `cd dir &&` has a target with no quote,
#    no blank and no metacharacter. A redirection of a digit descriptor (2>&1) or to /dev/null is not one.
reader_only=0
rd="$cj"
cd_re="^[[:space:]]*cd[[:blank:]]+[^;&|<>\$\`()'\"\\\\${nl}[:blank:]]+[[:blank:]]*(&&|;)[[:space:]]*"
while [[ "$rd" =~ $cd_re ]]; do rd="${rd:${#BASH_REMATCH[0]}}"; done
rd="$(printf '%s' "$rd" | sed -E 's/[0-9]*>&[0-9-]+//g; s#[0-9]*>>?[[:space:]]*/dev/null##g')"
# a redirection to a plain file name (letters, digits, dot, dash, underscore, slash; nothing that spells git, config, hooks, pre- or lsn, no glob) is not one
red_re="(^|[^0-9<>&|])([0-9]*>>?)[[:blank:]]*([A-Za-z0-9_./-]+)"
while [[ "$rd" =~ $red_re ]]; do
  r0="${BASH_REMATCH[0]}" r1="${BASH_REMATCH[1]}" r3="${BASH_REMATCH[3]}"
  [[ "$r3" =~ (git|config|hooks|pre-|lsn) ]] && break
  rd="${rd/"$r0"/$r1}"
done
ansi1="\$'"; ansi2='$"'
prog_opt_re='(^|[[:space:]])(-[A-Za-z]*O|--(open-files-in-pager|pre|pre-glob|output)([[:space:]=]|$))'   # runs a program or writes a file
if [[ "$rd" != *'$('* && "$rd" != *'`'* && "$rd" != *"$ansi1"* && "$rd" != *"$ansi2"* && ! "$rd" =~ $prog_opt_re ]]; then
  rdq="$(printf '%s' "$rd" | sed -E "s/\"([^\"\\\\]|\\\\.)*\"|'[^']*'//g" | tr -s '[:blank:]' ' ')" || rdq=""     # a failed sed or tr leaves no reader line; blanks squeezed to one space: a second blank must not satisfy a form; remote and branch forms are anchored at the END
  reader_re="^[[:space:]]*(grep|egrep|fgrep|rg|ag|cat|head|tail|ls|wc|cut|tr|diff|nl|file|stat|echo|printf|true|test|git${git_ro_opts_re}[[:space:]]+(grep|log|show|diff|status|rev-parse|ls-files|blame|shortlog|describe|cat-file|remote([[:space:]]+(-v|--verbose))?[[:space:]]*\$|remote[[:space:]]+(get-url|show)([[:space:]]+-[^[:space:]]+)*[[:space:]]+[^[:space:]-][^[:space:]]*[[:space:]]*\$|branch([[:space:]]+(--list|-a|-r|-v|-vv|--all|--show-current|[^[:space:]-][^[:space:]]*))*[[:space:]]*\$|config[[:space:]]+(--get|--list|-l)[^;&|]*))${eow}"
  if [[ -n "${rdq//[[:space:]]/}" && "$rdq" != *[\;\&\`\<\>\'\"\\\(\)]* && "$rdq" != *"$nl"* ]]; then       # a line with no word at all is no reader line
    reader_only=1
    IFS='|' read -r -a segs <<<"$rdq"
    for seg in "${segs[@]}"; do
      [[ "$seg" =~ $reader_re ]] || { reader_only=0; break; }
    done
  fi
fi
if ((reader_only)); then exit 0; fi

# 2. The text that is data (for the new rules only): the body of a heredoc that goes to cat, tee or a commit or tag (a quoted delimiter, or a body with
#    no substitution; the body ends at the FIRST line that is the delimiter, as in the shell, with the leading tabs removed for <<-; what follows is
#    read), and the message (-m, --message, -b) of a commit, a tag or lsn-push.sh when the WHOLE line is that one simple command.
nq="$cj"
hd_open_re="^(([[:space:]]*(cat|tee|git[^;&|<>\`\$\"']*[[:space:]](commit|tag)))[^;&|<\`\$\"']*)<<(-?)[[:space:]]*([\"']?)([A-Za-z_][A-Za-z_0-9]*)\\6([^${nl}]*)\$"
hd_rest_re="^[[:blank:]]*([0-9]*>>?[[:blank:]]*[^[:space:];&|<>\`\$\"']+)?[[:blank:]]*\$"
if [[ "$nq" == *"$nl"* ]]; then
  mapfile -t hl <<<"$nq"
  if [[ "${hl[0]}" =~ $hd_open_re ]]; then
    h_pre="${BASH_REMATCH[1]}" h_cmd="${BASH_REMATCH[3]}" h_dash="${BASH_REMATCH[5]}" h_q="${BASH_REMATCH[6]}" h_delim="${BASH_REMATCH[7]}" h_rest="${BASH_REMATCH[8]}"
    h_ok=1
    [[ "$h_rest" =~ $hd_rest_re ]] || h_ok=0
    if [[ "$h_cmd" == git* ]]; then [[ "$h_pre" =~ (-F|--file)[[:space:]=]+-([[:space:]]|$) ]] || h_ok=0; fi
    h_end=-1 h_body=""
    for ((hi = 1; hi < ${#hl[@]}; hi++)); do
      hline="${hl[$hi]}"
      if [[ "$h_dash" == "-" ]]; then hline="${hline#"${hline%%[!$'\t']*}"}"; fi
      if [[ "$hline" == "$h_delim" ]]; then h_end=$hi; break; fi
      h_body+="${hl[$hi]}$nl"
    done
    if ((h_ok && h_end > 0)) && [[ -n "$h_q" || ( "$h_body" != *'$('* && "$h_body" != *'`'* ) ]]; then
      nq="${hl[0]}"
      for ((hi = h_end + 1; hi < ${#hl[@]}; hi++)); do nq+="$nl${hl[$hi]}"; done
    fi
  fi
fi
msg_dq='"[^"`$]*"'                                                               # a plain message: no substitution can run in it
msg_sq="'[^']*'"
msg_hd="\"\\\$\\(cat[[:space:]]+<<-?'[A-Za-z_]+'${nl}.*${nl}[A-Za-z_]+${nl}?\\)\""      # "$(cat <<'EOF' ... EOF)": a quoted heredoc is text
msg_opt='(-m|--message|-b)(=|[[:space:]]+)?'
sc_head="^[[:space:]]*(git${git_opts_re}[[:space:]]+(commit|tag)|[^[:space:];&|\`\$\"'<>]*lsn-push\\.sh)"
word_re="[^[:space:];&|<>\`\$\"']+"
one_cmd_re="${sc_head}(([[:space:]]+${word_re})|([[:space:]]+${msg_opt}(${msg_dq}|${msg_sq}|${msg_hd})))*[[:space:]]*\$"
if [[ "$nq" =~ $one_cmd_re ]]; then
  msg_re="^(.*)${msg_opt}(${msg_dq}|${msg_sq}|${msg_hd})(.*)\$"
  while [[ "$nq" =~ $msg_re ]]; do nq="${BASH_REMATCH[1]}${BASH_REMATCH[5]}"; done
fi
# $IFS and ${IFS} are a space; $'...' and $"..." are a quoted string; every quote and backslash goes (core."hooksPath" and core.hooks''Path read as
# core.hooksPath); then // and /./ in the paths
nq="${nq//\$\{IFS\}/ }"; nq="${nq//\$IFS/ }"; nq="${nq//\$\'/\'}"; nq="${nq//\$\"/\"}"
nq="${nq//[\'\"\\]/}"
while [[ "$nq" == *//* ]]; do nq="${nq//\/\//\/}"; done
while [[ "$nq" == */./* ]]; do nq="${nq//\/.\//\/}"; done
# `nr`: the same without redirections, to tell a setting (`git config core.hooksPath x`) from a read (`git config --get core.hooksPath 2>/dev/null`)
nr="$(printf '%s' "$nq" | sed -E 's/[0-9]*[<>]+&?[[:space:]]*[^[:space:];&|]*//g')"
git_push_re="git${sep_re}[[:space:]]push${eow}"
redir_re='(&>|>[|&]?>?)'                                                         # > >> >| >& >>& &>
shopt -s nocasematch                                # git keys and options are not case sensitive
# 3. core.hooksPath, set (in the repository, a worktree, `-c`, `--config-env`, the environment), also through include.path and includeIf.*.path
if [[ "$nq" =~ (^|[[:space:]])(-c|--config-env)[[:space:]=]*core\.hooksPath ]] ||
   [[ "$nr" =~ config${sep_re}core\.hooksPath${val_re} ]] ||
   [[ "$cj" =~ config${sep_re}core\.hooksPath[[:space:]]+(\'\'|\"\") ]] ||
   [[ "$nq" =~ GIT_CONFIG_(KEY_[0-9]+|PARAMETERS)=${sep_re}core\.hooksPath ]] ||
   [[ "$nq" =~ (^|[[:space:]])(-c|--config-env)[[:space:]=]*include(if\.[^[:space:]=]+)?\.path ]] ||
   [[ "$nr" =~ config${sep_re}[[:space:]]include(if\.[^[:space:]]+)?\.path${val_re} ]]; then
  deny "changing core.hooksPath, or an include that can set it (in the repository, in a worktree, with -c, --config-env or the environment), disables the secret-scanning pre-commit hook and the pre-push guard (ADR-0018, ADR-0030)."
fi
# an editor that edits the configuration for the user: GIT_EDITOR="sed -i ..." git config -e
if [[ "$nq" =~ (GIT_EDITOR|GIT_SEQUENCE_EDITOR|VISUAL|EDITOR)=${sep_re}git${sep_re}config${sep_re}[[:space:]](-e|--edit)${eow} ]]; then
  deny "git config --edit with an editor set on the same line can rewrite the configuration (core.hooksPath) (ADR-0030)."
fi
# the push URL that scripts/lib.sh disables for the upstream remote (rule 1): set again by `git remote set-url --push` or remote.<n>.pushurl
disabled='DISABLED-no-push-to-upstream'
if { [[ "$nq" =~ remote${sep_re}[[:space:]]set-url${sep_re}--push ]] && ! [[ "$nq" =~ --push[[:space:]]+[^[:space:]]+[[:space:]]+${disabled}${eow} ]]; } ||
   { [[ "$nr" =~ config${sep_re}remote\.[^[:space:]]+\.pushurl${val_re} ]] && ! [[ "$nr" =~ pushurl[[:space:]]+${disabled}${eow} ]]; } ||
   [[ "$nq" =~ (^|[[:space:]])(-c|--config-env)[[:space:]=]*remote\.[^[:space:]=]+\.pushurl ]]; then
  deny "git remote set-url --push and remote.<name>.pushurl change the push URL that scripts/lib.sh disables for upstream (rule 1, ADR-0030)."
fi
# 4. the configuration, the environment and the transport of a push: the pre-push hook trusts them (ADR-0030, limits)
if [[ "$nq" =~ $git_push_re ]]; then
  if [[ "$nq" =~ (^|[[:space:];\&\|\(])(export[[:space:]]+|env[[:space:]]+)?(GIT_CONFIG(_(GLOBAL|SYSTEM|NOSYSTEM|COUNT|PARAMETERS))?|GIT_SSH_COMMAND|GIT_SSH|GIT_EXEC_PATH|HOME|XDG_CONFIG_HOME)= ]] ||
     [[ "$nq" =~ (^|[[:space:]])(-c|--config-env)[[:space:]=]*core\.sshCommand ]] ||
     [[ "$nr" =~ config${sep_re}core\.sshCommand${val_re} ]]; then
    deny "a push with GIT_CONFIG, GIT_CONFIG_GLOBAL, GIT_CONFIG_SYSTEM, GIT_EXEC_PATH, HOME, XDG_CONFIG_HOME, GIT_SSH_COMMAND or core.sshCommand set moves the configuration or the transport that the pre-push guard trusts (ADR-0030)."
  fi
  if [[ "$nq" =~ push${sep_re}--(receive-pack|exec)([[:space:]=]|$) ]]; then
    deny "git push --receive-pack and --exec change the program on the other side of the push (ADR-0030)."
  fi
  # a push to an upstream organisation or to a STARTX repository BY URL, read on the text without its quotes (also ssh.github.com and a port)
  if [[ "$nq" =~ (ssh\.)?github\.com(:[0-9]+)?[:/]${UPSTREAM_ORGS_RE}/ ]]; then
    deny "pushing to an upstream organisation repository is forbidden (the URL is read without its quotes, ssh.github.com and a port included)."
  fi
  if [[ "$nq" =~ (ssh\.)?github\.com(:[0-9]+)?[:/]startxfr/lsn- ]] &&
     { [[ "$nq" =~ $prot_push_re ]] || [[ "$nq" =~ push${sep_re}--(mirror|all|tags|follow-tags)${eow} ]] || [[ "$nq" =~ refs/tags/ ]]; }; then
    deny "pushing a protected branch, a tag, --all, --tags or --mirror to a STARTX repository by its URL is forbidden: use scripts/lsn-push.sh, lsn-sync.sh or lsn-promote.sh (ADR-0019, ADR-0030)."
  fi
fi
if ((allow_main_push == 0)) && [[ "$nq" =~ $git_push_re ]] && [[ "$nq" =~ $prot_push_re ]]; then
  top="$(target_repo push)"
  if [[ -z "$top" ]] || is_managed "$top"; then
    deny "pushing main, master, devel, stable or a release branch of $(basename "${top:-this repository}") by hand is forbidden, however the name is written. Push devel with scripts/lsn-push.sh (ADR-0019); main moves with scripts/lsn-sync.sh and lsn-promote.sh."
  fi
fi
if [[ "$nq" =~ (^|[[:space:];\&\|\(])git(-|${git_opts_re}[[:space:]]+)(send-pack|receive-pack)${eow} ]]; then
  deny "git send-pack and git receive-pack skip the pre-push hook (ADR-0030)."
fi
if [[ "$nq" =~ git ]] && [[ "$nq" =~ (^|[[:space:]=])ext:: ]]; then
  deny "an ext:: address runs a command instead of a transport and is not read by the pre-push guard (ADR-0030)."
fi
# 5. the approval of a protected ref is set only by the lsn-* scripts, on their own push (ADR-0030): never by hand
if [[ "$nq" =~ LSN_PUSH_APPROVED[[:space:]]*\+?= ]] || [[ "$nq" =~ (export|declare|typeset|readonly)[[:space:]]${sep_re}LSN_PUSH_APPROVED ]]; then
  deny "LSN_PUSH_APPROVED is set by scripts/lsn-push.sh, lsn-sync.sh and lsn-promote.sh for their own push: never set the approval by hand (ADR-0030)."
fi
shopt -u nocasematch
# a reader that runs a program (git grep -O, rg --pre), and git config fed by xargs (the value comes from the pipe)
if [[ "$nq" =~ (^|[[:space:];\&\|\(])git${sep_re}[[:space:]]grep${sep_re}[[:space:]](-[A-Za-z]*O|--open-files-in-pager) ]] ||
   [[ "$nq" =~ (^|[[:space:];\&\|\(])(rg|ag)[[:space:]]${sep_re}--pre(-glob)?([[:space:]=]|$) ]]; then
  deny "git grep -O (--open-files-in-pager) and rg --pre (--pre-glob) run a program given on the command line (ADR-0030)."
fi
if [[ "$nq" =~ xargs${sep_re}config${sep_re}core\.hooksPath ]] && ! [[ "$nq" =~ config[[:space:]]${sep_re}--(get|list)|config[[:space:]]+-l${eow} ]]; then
  deny "git config core.hooksPath fed by xargs sets the value from the pipe (ADR-0018, ADR-0030)."
fi
# 6. the hooks and their copies, the configuration files that can move them, and the user's git configuration are managed by scripts/lsn-hooks.sh
# and by git itself: no rm, mv, chmod, truncate, tee, sed -i, redirection... on them. A copy FROM them (cp .git/config backup), a read (ls, cat, grep,
# tee out < .git/config) are not refused here. The target ends at a space or at one of ; | & ( ) < > `
hooks_target='(\.git/(hooks/(pre-(commit|push)[^[:space:];\&|()<>`]*|lsn/[^[:space:];\&|()<>`]*)|config(\.worktree)?|worktrees/[^[:space:]/]+/config\.worktree)|(~|\$HOME|\$\{HOME\}|/home/[^/[:space:]]+)/\.(gitconfig[^[:space:]/;&|()<>]*|config/git/config))'
rel_target='(config(\.worktree)?|hooks/(pre-(commit|push)[^[:space:];\&|()<>`]*|lsn/[^[:space:];\&|()<>`]*)|pre-(commit|push)[^[:space:];\&|()<>`]*|lsn/[^[:space:];\&|()<>`]*|worktrees/[^[:space:]/]+/config\.worktree)'
tgt_end='([[:space:];&|()<>`]|$)'
path_re='[^[:space:];&|<>]*'                                                      # a path word (the part before the target)
dst_end='[[:space:]]*($|[;&|)])'                                                  # a destination is the last word of the command
glob_re='[*?[]'                                                                   # a glob character
sedi_re="sed[[:space:]]+(${sep_re}[[:space:]])?(-[A-Za-z]*i[^[:space:]]*|--in-place[^[:space:]]*)${eow}"
writes_to() { # <target regex> <regex of the path in front of it>: a verb that writes, moves, removes or redirects to a path that ends in the target
  local t="$1" pre="$2"
  [[ "$nq" =~ (rm|mv|chmod|truncate|dd|perl[[:space:]]+-[^[:space:]]*i)[[:space:]](${sep_re}[[:space:]])?${pre}${t}${tgt_end} ]] ||
    [[ "$nq" =~ ${sedi_re}(${sep_re}[[:space:]])?${pre}${t}${tgt_end} ]] ||
    [[ "$nq" =~ (cp|install|ln|rsync|uniq)[[:space:]](${sep_re}[[:space:]])?${pre}${t}${dst_end} ]] ||
    [[ "$nq" =~ (--output=?|[[:space:]]-o)[[:space:]]*${pre}${t}${tgt_end} ]] ||
    [[ "$nq" =~ tee[^\;\&\|\<]*[[:space:]]${pre}${t}${tgt_end} ]] ||
    [[ "$nq" =~ ${redir_re}[[:space:]]*${pre}${t}${tgt_end} ]]
}
# the same verbs on a path under .git/ with a glob character in it (rm .git/hooks/pre-p*): the glob may name a hook or a configuration file
writes_glob() {
  local t="${path_re}\\.git/${path_re}${glob_re}"
  [[ "$nq" =~ (rm|mv|chmod|truncate|dd|cp|install|ln|rsync|uniq|tee)[[:space:]](${sep_re}[[:space:]])?${t} ]] ||
    [[ "$nq" =~ ${sedi_re}(${sep_re}[[:space:]])?${t} ]] ||
    [[ "$nq" =~ ${redir_re}[[:space:]]*${t} ]]
}
into_git_dir_re='(cp|mv|install|ln|rsync)[[:space:]]'"${sep_re}"'(-t|--target-directory)[[:space:]=]+'"${path_re}"'\.git(/hooks(/lsn)?)?/?'"${tgt_end}"
in_git_dir_re='(^|[;&|[:space:]])cd[[:space:]]+[^;&|]*\.git(/hooks(/lsn)?)?/?[[:space:]]*(&&|;)'
if writes_to "$hooks_target" "$path_re" || writes_glob ||
   [[ "$nq" =~ $into_git_dir_re ]] ||
   { [[ "$nq" =~ $in_git_dir_re ]] && writes_to "$rel_target" ""; }; then
  deny "the pre-commit and pre-push hooks, their copies in .git/hooks/lsn/, the files .git/config and config.worktree (which can set core.hooksPath) and the user's git configuration are managed by scripts/lsn-hooks.sh and by git itself (ADR-0018, ADR-0030); do not edit or remove them by hand."
fi
# Known limits: a script, a variable that holds the words, another interpreter (perl, python, awk, ed, vi), a verb that is not listed (git log --output)
# and $(git rev-parse --git-dir)/config are not seen; the Write and Edit tools are not examined at all (the matcher is Bash). This guard is a safety
# net against mistakes, not a boundary against a hostile agent (the pre-push hook and the review of lsn-security are the other layers).

exit 0
