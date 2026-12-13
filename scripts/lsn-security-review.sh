#!/usr/bin/env bash
# Run the repeatable checks of a security review (rule R11) on a range of commits, read-only.
#
# Usage: lsn-security-review.sh [options] <repo> [<range>]
#   <repo>              operator, socle, startx-context, or a fork name (as the other lsn-* scripts)
#   <range>             commits to review; default origin/devel..devel
#   --base <range>      the range reviewed before (for example before a rebase): every commit of <range> is
#                       matched to it by stable patch-id, and the ones that changed are listed as to read
#   --tests             go test ./... in a temporary worktree at the tip of <range> (Go repositories)
#   --mutations <file>  replay security mutations at the tip of <range> (implies a worktree); see below
#   --no-fetch          do not fetch origin first
#
# Checks, each reported ok, FAIL or JUDGE. Exit 0: all ok; 1: a FAIL; 3: no FAIL but values to judge; 2: usage.
#   1. signatures: every commit of the range is signed with a good signature (%G? = G);
#   2. secrets: gitleaks on the range with the configuration of lsn-startx-context (ADR-0018);
#   3. sensitive values in the added lines: AWS account ids, access key ids, ARNs, AWS resource ids, Route 53
#      zone ids, IPv4 addresses (public metadata constants and loopback excepted), and every fixed string of the
#      local, never committed, file ~/.config/lsn/review-patterns (one per line: real ids, IPs, infra ids);
#   4. --base: patch-id match against the earlier range;
#   5. --tests and --mutations: in a worktree under $TMPDIR, removed at the end.
# A mutation file is tab-separated: name, file, old text, new text, Go package. "\n" and "\t" in the texts are
# a newline and a tab. A mutation must make `go test <package>` fail (caught); a pass is SURVIVED (FAIL), a build
# failure or a text not found is INCONCLUSIVE (FAIL: rewrite the mutation).
# It never commits, pushes or changes the checkout of the repository. What it does not do: read the code. The
# review itself stays a person's (or a session's) work; this script only removes the mechanical part.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
lsn_require git

base="" tests=0 mutations="" fetch=1 pos=()
while (($#)); do
  case "$1" in
    --base) base="${2:?--base needs a range}"; shift ;;
    --tests) tests=1 ;;
    --mutations) mutations="${2:?--mutations needs a file}"; shift ;;
    --no-fetch) fetch=0 ;;
    -h|--help) sed -n '2,26p' "$0"; exit 0 ;;
    -*) lsn_die "unknown option $1" ;;
    *) pos+=("$1") ;;
  esac
  shift
done
((${#pos[@]} >= 1 && ${#pos[@]} <= 2)) || { sed -n '4,4p' "$0" >&2; exit 2; }
[[ -z "$mutations" || -f "$mutations" ]] || lsn_die "mutation file not found: $mutations"

name="$(lsn_normalize_name "${pos[0]}")"
dir="$(lsn_fork_dir "$name")"
[[ -d "$dir/.git" ]] || lsn_die "$name is not cloned in $dir"
range="${pos[1]:-origin/devel..devel}"
config="$LSN_WORKSPACE/lsn-startx-context/.gitleaks.toml"
patterns="${LSN_REVIEW_PATTERNS:-$HOME/.config/lsn/review-patterns}"
fails=0 judge=0
fail() { lsn_warn "FAIL $*"; fails=$((fails + 1)); }

((fetch)) && { git -C "$dir" fetch --quiet origin || lsn_warn "fetch origin failed: the remote refs may be old"; }
git -C "$dir" rev-list "$range" >/dev/null 2>&1 || lsn_die "not a range of $name: $range"
mapfile -t commits < <(git -C "$dir" rev-list --reverse "$range")
tip="$(git -C "$dir" rev-parse "${range##*..}")"
echo "== $name  $range  (${#commits[@]} commits, tip ${tip:0:7})"
((${#commits[@]})) || { lsn_ok "nothing to review"; exit 0; }

# 1. signatures
bad="$(git -C "$dir" log --format='%h %G? %s' "$range" | awk '$2 != "G"')"
if [[ -z "$bad" ]]; then lsn_ok "signatures: ${#commits[@]}/${#commits[@]} G"
else fail "signatures: not G:"; sed 's/^/      /' <<<"$bad" >&2; fi

# 2. secrets
if command -v gitleaks >/dev/null; then
  if out="$(gitleaks git --log-opts="$range" -c "$config" --no-banner --redact "$dir" 2>&1)"; then lsn_ok "gitleaks: no leaks"
  else fail "gitleaks:"; sed 's/^/      /' <<<"$out" | tail -20 >&2; fi
else fail "gitleaks is not installed"; fi

# 3. sensitive values in the added lines (file:line of the tip)
added="$(git -C "$dir" diff --unified=0 "${commits[0]}~1" "$tip" 2>/dev/null || git -C "$dir" diff --unified=0 "$(git -C "$dir" hash-object -t tree /dev/null)" "$tip")"
hits="$(printf '%s\n' "$added" | python3 -I -c '
import re, sys, os
pat = {
  "AWS account id": r"(?<![0-9])[0-9]{12}(?![0-9])",
  "AWS access key id": r"\b(AKIA|ASIA)[0-9A-Z]{16}\b",
  "ARN": r"\barn:aws[a-z-]*:[a-z0-9-]+:",
  "AWS resource id": r"\b(i|vol|vpc|subnet|sg|eni|ami|igw|nat|rtb|eipalloc|snap|lt|tgw|vpce)-[0-9a-f]{8}([0-9a-f]{9})?\b",
  "Route 53 zone id": r"\bZ[0-9A-Z]{12,21}\b",
  "IPv4": r"(?<![0-9.])(?:[0-9]{1,3}\.){3}[0-9]{1,3}(?![0-9.])",
}
ok_ip = re.compile(r"^(127\.0\.0\.1|0\.0\.0\.0|169\.254\.[0-9.]+|168\.63\.129\.16|100\.100\.100\.200|255\.255\.255\.[0-9]+)$")
fixed = []
p = sys.argv[1]
if os.path.isfile(p):
    fixed = [l.strip() for l in open(p) if l.strip() and not l.startswith("#")]
f, n = "?", 0
for line in sys.stdin:
    line = line.rstrip("\n")
    if line.startswith("+++ "):
        f = line[6:] if line.startswith("+++ b/") else line[4:]; continue
    m = re.match(r"@@ -\S+ \+(\d+)", line)
    if m:
        n = int(m.group(1)); continue
    if not line.startswith("+"):
        continue
    text = line[1:]
    if re.search(r"sha256:|@sha256|[0-9a-f]{40}", text):
        scan = re.sub(r"sha256:[0-9a-f]{64}|[0-9a-f]{40,}", "", text)
    else:
        scan = text
    for what, rx in pat.items():
        for mm in re.finditer(rx, scan):
            v = mm.group(0)
            if what == "IPv4" and (ok_ip.match(v) or any(int(o) > 255 for o in v.split("."))):
                continue
            print(f"{f}:{n}: {what}: {v}")
    for s in fixed:
        if s in text:
            print(f"{f}:{n}: local pattern: {s[:4]}…")
    n += 1
' "$patterns")"
if [[ -z "$hits" ]]; then lsn_ok "sensitive values: none in the added lines$([[ -f "$patterns" ]] && echo " (with $(grep -cv '^#' "$patterns") local patterns)")"
else lsn_warn "JUDGE sensitive values (a public repository gets none, even partial; a CI run id is fine):"; judge=1
  sed 's/^/      /' <<<"$hits" | head -40 >&2; fi

# 4. patch-id match with the earlier range
if [[ -n "$base" ]]; then
  git -C "$dir" rev-list "$base" >/dev/null 2>&1 || lsn_die "not a range of $name: $base"
  pid() { git -C "$dir" show "$1" | git patch-id --stable | cut -d' ' -f1; }
  declare -A old=()
  for c in $(git -C "$dir" rev-list --reverse "$base"); do old[$(pid "$c")]="${c:0:7}"; done
  changed=0
  for c in "${commits[@]}"; do
    p="$(pid "$c")"
    if [[ -n "${old[$p]:-}" ]]; then printf '      %s = %s  %s\n' "${old[$p]}" "${c:0:7}" "$(git -C "$dir" log -1 --format=%s "$c")"; unset "old[$p]"
    else printf '      NEW    %s  %s\n' "${c:0:7}" "$(git -C "$dir" log -1 --format=%s "$c")"; changed=$((changed + 1)); fi
  done
  for p in "${!old[@]}"; do printf '      GONE   %s  %s\n' "${old[$p]}" "$(git -C "$dir" log -1 --format=%s "${old[$p]}")"; done
  lsn_ok "patch-ids against $base: $changed new or changed commit(s) to read, ${#old[@]} gone"
fi

# 5. tests and mutations, in a throwaway worktree
if ((tests)) || [[ -n "$mutations" ]]; then
  [[ -f "$dir/go.mod" ]] || lsn_die "--tests and --mutations run go test: $name has no go.mod"
  lsn_require go
  wt="$(mktemp -d "${TMPDIR:-/tmp}/lsn-review.XXXXXX")"
  trap 'git -C "$dir" worktree remove --force "$wt" >/dev/null 2>&1; git -C "$dir" worktree prune; rm -rf "$wt"' EXIT
  git -C "$dir" worktree add --force --detach "$wt" "$tip" >/dev/null 2>&1 || lsn_die "cannot add a worktree at $tip"
  assets="$(compgen -G "$dir/bin/k8s/*-linux-amd64" | sort -V | tail -1 || true)"
  [[ -n "$assets" ]] && export KUBEBUILDER_ASSETS="$assets"
  if ((tests)); then
    if out="$(cd "$wt" && go test ./... 2>&1)"; then lsn_ok "go test ./...: ok"
    else fail "go test ./...:"; printf '%s\n' "$out" | grep -E '^(FAIL|---|panic)' | head -20 >&2; fi
  fi
  if [[ -n "$mutations" ]]; then
    caught=0 total=0
    while IFS=$'\t' read -r mname mfile mold mnew mpkg; do
      [[ -z "$mname" || "$mname" == \#* ]] && continue
      total=$((total + 1))
      verdict="$(cd "$wt" && python3 -I - "$mfile" "$mold" "$mnew" <<'PY'
import sys
path, old, new = sys.argv[1:4]
unesc = lambda s: s.replace("\\n", "\n").replace("\\t", "\t")
old, new = unesc(old), unesc(new)
try:
    text = open(path).read()
except OSError:
    print("NOFILE"); sys.exit()
if text.count(old) != 1:
    print("NOTFOUND" if old not in text else "AMBIGUOUS"); sys.exit()
open(path, "w").write(text.replace(old, new, 1)); print("APPLIED")
PY
)"
      if [[ "$verdict" != APPLIED ]]; then
        fail "mutation $mname: INCONCLUSIVE ($verdict in $mfile)"; continue
      fi
      rc=0; out="$(cd "$wt" && go test "$mpkg" 2>&1)" || rc=$?
      git -C "$wt" checkout --quiet -- "$mfile"
      if ((rc == 0)); then fail "mutation $mname: SURVIVED (no test of $mpkg fails)"
      elif grep -qE '\[build failed\]|^# ' <<<"$out"; then fail "mutation $mname: INCONCLUSIVE (build failed; keep the code compiling)"
      else caught=$((caught + 1)); echo "      caught: $mname"; fi
    done < "$mutations"
    ((caught == total)) && lsn_ok "mutations: $caught/$total caught"
  fi
fi

echo
if ((fails)); then lsn_warn "$fails check(s) failed: not OK as is"; exit 1; fi
if ((judge)); then lsn_warn "no check failed, but the values above are to judge before an OK"; exit 3; fi
lsn_ok "every mechanical check passed: the reading of the code is still to do"
