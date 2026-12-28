#!/usr/bin/env bash
# Pre-flight before a push or a lab session: one OK / FAIL line per check, no secret printed. Read-only.
#
# Usage: lsn-preflight.sh [--repo <name>]... [--with-aws] [--with-quay] [--all] [--no-fetch] [-h]
#   --repo NAME   a repository of the workspace (repeatable; default: startx-context). For each:
#                   - the git signing key is present (and, for an ssh key, loaded in the agent)
#                   - `git push --dry-run origin devel` is accepted (nothing is sent), with how far devel is ahead or behind
#   (always)      - `oc whoami` on the SNO, with KUBECONFIG=~/.kube/lsnsno.kubeconfig only (never ~/.kube/config)
#   --with-aws    - `aws sts get-caller-identity`: OK or FAIL only (the account id is never printed)
#   --with-quay   - `podman login --get-login quay.io`: OK or FAIL only (the user name is never printed)
#   --all         both of the above
#   --no-fetch    do not fetch origin before the dry run
# The aws and quay parts are for the PERSON running the script: agents never call AWS, and a Claude Code session
# (CLAUDECODE set) gets SKIP for them even with the flags. No Vault check. Remote URLs are never printed.
# Exit: 0 when no check failed (SKIP is not a failure), 1 otherwise.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
set +e   # lib.sh sets -e; a failing check is reported, it does not stop the run

repos=(); aws=0; quay=0; fetch=1
while (($#)); do
  case "$1" in
    -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    --repo) shift; [[ -n "${1:-}" ]] || lsn_die "--repo needs a name"; repos+=("$(lsn_normalize_name "$1")") ;;
    --with-aws) aws=1 ;;
    --with-quay) quay=1 ;;
    --all) aws=1; quay=1 ;;
    --no-fetch) fetch=0 ;;
    *) lsn_die "unknown option: $1 (--help)" ;;
  esac
  shift
done
((${#repos[@]})) || repos=(lsn-startx-context)

fails=0
ok()   { printf 'OK    %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; fails=$((fails + 1)); }
skip() { printf 'SKIP  %s\n' "$*"; }

# --- the signing key of a repository --------------------------------------------------------------
check_signing() {
  local dir="$1" key fmt pub agent
  key="$(git -C "$dir" config --get user.signingkey || true)"
  fmt="$(git -C "$dir" config --get gpg.format || echo openpgp)"
  [[ -n "$key" ]] || { fail "$2: git signing key: user.signingkey is not set"; return; }
  if [[ "$fmt" == ssh ]]; then
    if [[ "$key" == key::* ]]; then pub="${key#key::}"
    elif [[ "$key" == ssh-* ]]; then pub="$key"
    else
      key="${key/#\~/$HOME}"
      [[ -f "$key" ]] || { fail "$2: git signing key: the key file is missing"; return; }
      if [[ "$key" == *.pub ]] || [[ "$(head -c 4 "$key")" == ssh-* ]]; then pub="$(cat "$key")"
      else ok "$2: git signing key (ssh private key file present)"; return; fi
    fi
    # a public key: the private half must be loaded in the ssh agent, or `git commit -S` fails at the last step
    pub="$(awk '{print $1 " " $2}' <<<"$pub")"
    agent="$(ssh-add -L 2>/dev/null || true)"   # not a pipe into grep -q: a closed pipe would fail it under pipefail
    if grep -qF -- "$pub" <<<"$agent"; then ok "$2: git signing key (ssh, loaded in the agent)"
    else fail "$2: git signing key: the ssh key is not loaded in the agent (ssh-add)"; fi
  else
    if gpg --batch --list-secret-keys "$key" >/dev/null 2>&1; then ok "$2: git signing key (gpg)"
    else fail "$2: git signing key: the gpg secret key is not available"; fi
  fi
}

# --- the dry-run push of devel ---------------------------------------------------------------------
check_push() {
  local dir="$1" n="$2" cnt ahead=0 behind=0
  if ((fetch)); then
    GIT_TERMINAL_PROMPT=0 timeout 60 git -C "$dir" fetch --quiet origin >/dev/null 2>&1 || { fail "$n: git fetch origin"; return; }
  fi
  cnt="$(git -C "$dir" rev-list --left-right --count "origin/$LSN_DEVEL_BRANCH...$LSN_DEVEL_BRANCH" 2>/dev/null || true)"
  [[ -n "$cnt" ]] && read -r behind ahead <<<"$cnt"
  # --dry-run: nothing is sent. The output (it holds the remote URL) is kept in a variable, never printed.
  # git runs the pre-push hook for a dry run too: the pair of that one ref and commit is given to this one command (ADR-0030).
  local pout pair
  pair="$(lsn_pair "$dir" "refs/heads/$LSN_DEVEL_BRANCH" "$LSN_DEVEL_BRANCH" 2>/dev/null || true)"
  if pout="$(GIT_TERMINAL_PROMPT=0 LSN_PUSH_APPROVED="$pair" timeout 60 git -C "$dir" push --dry-run --no-follow-tags origin "$LSN_DEVEL_BRANCH:$LSN_DEVEL_BRANCH" 2>&1)"; then
    ok "$n: git push --dry-run $LSN_DEVEL_BRANCH accepted (to push: $ahead, to fetch: $behind)"
  elif grep -qF "[lsn] push refused" <<<"$pout"; then
    # the pre-push hook ran: the guard of the protected refs (devel not a fast-forward of origin) or the address and key id scan, not the credentials
    fail "$n: git push --dry-run $LSN_DEVEL_BRANCH refused by the pre-push hook (a guard of the protected refs, or the address and key id scan: run scripts/lsn-scan-diff.sh --range $LSN_DEVEL_BRANCH --not --remotes=origin --remotes=upstream, and read the lines above)"
  else
    fail "$n: git push --dry-run $LSN_DEVEL_BRANCH refused (credentials, branch rights, or devel behind origin)"
  fi
}

for r in "${repos[@]}"; do
  dir="$(lsn_fork_dir "$r")"
  [[ -d "$dir/.git" ]] || { fail "$r: not cloned in $LSN_WORKSPACE"; continue; }
  check_signing "$dir" "$r"
  if git -C "$dir" rev-parse --verify --quiet "refs/heads/$LSN_DEVEL_BRANCH" >/dev/null; then check_push "$dir" "$r"
  else fail "$r: no local $LSN_DEVEL_BRANCH branch"; fi
done

# --- the SNO: only its own kubeconfig --------------------------------------------------------------
kc="${LSN_PREFLIGHT_KUBECONFIG:-$HOME/.kube/lsnsno.kubeconfig}"
# compare real paths: a symlink, a `..` or a double slash must not get past the refusal
real_kc="$(realpath -m -- "$kc" 2>/dev/null || printf '%s' "$kc")"
real_default="$(realpath -m -- "$HOME/.kube/config" 2>/dev/null || printf '%s' "$HOME/.kube/config")"
if [[ "$real_kc" == "$real_default" ]]; then
  fail "oc whoami: refused, ~/.kube/config is never used (only ~/.kube/lsnsno.kubeconfig)"
elif ! command -v oc >/dev/null; then fail "oc whoami: oc is not installed"
elif [[ ! -s "$kc" ]]; then fail "oc whoami: kubeconfig of the SNO is missing"
elif who="$(KUBECONFIG="$kc" timeout 30 oc --request-timeout=20s whoami 2>/dev/null)" && [[ -n "$who" ]]; then
  ok "oc whoami on the SNO ($who)"
else fail "oc whoami on the SNO (API unreachable, login expired, or a certificate rotation: try again in a minute)"; fi

# --- AWS and Quay: for the person, never for an agent ----------------------------------------------
person_only() { # <flag> <label> <command...>
  local flag="$1" label="$2"; shift 2
  if ((!flag)); then skip "$label (not requested; you run it: --with-aws / --with-quay / --all)"; return; fi
  if [[ -n "${CLAUDECODE:-}" ]]; then skip "$label (a Claude Code session never calls it: run lsn-preflight.sh yourself)"; return; fi
  if timeout 45 "$@" >/dev/null 2>&1; then ok "$label"; else fail "$label"; fi
}
person_only "$aws" "aws sts get-caller-identity" aws sts get-caller-identity
person_only "$quay" "podman login --get-login quay.io" podman login --get-login quay.io

((fails == 0)) && { echo "preflight: all checks passed"; exit 0; }
echo "preflight: $fails check(s) failed"; exit 1
