#!/usr/bin/env bash
# Run the mechanical checks of a security review (rule R11) on a range of commits, read-only.
#
# Usage: lsn-security-review.sh [options] <repo> [<range>]
#   <repo>              operator, socle, startx-context, or a fork name (as the other lsn-* scripts)
#   <range>             A..B, both ends named; default origin/devel..devel
#   --base <range>      the range reviewed before (a rebase, a re-sign): commits are matched by verbatim patch-id,
#                       and the new, changed or gone ones are listed to read
#   --tests             go test of the packages of ./... at the tip, in a throwaway worktree, with a clean environment
#   --exclude <regex>   packages left out of --tests (default: the end-to-end suites, (^|/)e2e($|/), which need a cluster)
#   --mutations <file>  replay security mutations at the tip (format below)
#   --timeout <s>       timeout of each go test (default 900)
#   --show-values       print the sensitive values in full (default: type, 4 characters and length)
#   --no-fetch          do not fetch origin first
#
# Checks, each ok, FAIL or JUDGE. Exit 0: all ok; 1: a FAIL; 3: no FAIL but findings to judge; 2: usage error.
#   0. the repository itself: replacement refs, grafts, a shallow clone and local attributes ($GIT_DIR/info/attributes)
#      are refused, and every diff is read with --text --no-textconv --no-ext-diff and no replacement objects;
#   1. signatures: every commit shows a good signature (%G? = G);
#   2. gitleaks on the range, with the .gitleaks.toml of origin/main of lsn-startx-context, no .gitleaksignore,
#      and gitleaks:allow comments ignored; a change to those files or a new gitleaks:allow is a JUDGE;
#   3. every added line of every commit (not only the net diff): AWS account ids, access key ids, ARNs, resource
#      ids, Route 53 zone ids, IPv4 and IPv6 (public metadata, loopback and documentation ranges excepted), and the
#      fixed strings of ~/.config/lsn/review-patterns (mode 600, never committed; LSN_REVIEW_PATTERNS overrides).
#      Binary files and merge commits, which this cannot read, are a JUDGE;
#   4. --base: verbatim patch-id match;
#   5. --tests, --mutations: in a detached, locked worktree under $TMPDIR, with an empty HOME, a private TMPDIR and
#      only the PATH, the Go variables and KUBEBUILDER_ASSETS in the environment (no KUBECONFIG, no AWS_* variables).
#      This is NOT a sandbox: the reviewed code runs as you, with the network, and can still read your files by
#      absolute path (~/.kube, ~/.config/lsn/secrets through the user database). Run --tests only on code you are
#      about to accept anyway. Each package must first pass unmutated; a mutation is caught only when a named test
#      fails, with no build failure and no timeout.
# Mutation file: one line per mutation, 5 tab-separated fields: name, file (relative), old text, new text,
# package (one directory, ./path, no "..."). "\n", "\t" and "\\" in the texts are a newline, a tab and a backslash.
# The old text must be unique in the file.
# It never commits, pushes or changes the checkout. The reading of the code stays the reviewer's.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
lsn_require git
lsn_require python3

args=() repo=""
while (($#)); do
  case "$1" in
    -h|--help) sed -n '2,36p' "$0"; exit 0 ;;
    --base|--mutations|--timeout|--exclude) [[ $# -ge 2 ]] || { echo "usage: $1 needs a value" >&2; exit 2; }; args+=("$1" "$2"); shift ;;
    --tests|--no-fetch|--show-values) args+=("$1") ;;
    -*) echo "usage: unknown option $1" >&2; exit 2 ;;
    *) if [[ -z "$repo" ]]; then repo="$1"; else args+=("$1"); fi ;;
  esac
  shift
done
[[ -n "$repo" ]] || { sed -n '4,4p' "$0" >&2; exit 2; }
name="$(lsn_normalize_name "$repo")"
dir="$(lsn_fork_dir "$name")"
[[ -d "$dir/.git" || -f "$dir/.git" ]] || { echo "usage: $name is not cloned in $dir" >&2; exit 2; }
exec python3 -I -u "$(dirname "${BASH_SOURCE[0]}")/lsn-security-review.py" "$dir" "$name" "$LSN_WORKSPACE/lsn-startx-context" "${args[@]}"
