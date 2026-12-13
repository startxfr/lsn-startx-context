#!/usr/bin/env bash
# Refuse a change that adds a public IPv4 address or an AWS access key id. A guardrail of lsn-push.sh, usable by hand.
#
# Usage: lsn-scan-diff.sh [--staged [-- <path>...] | --range <git log revision arguments> | --stdin]      (default: --staged)
#   --staged   the added lines of `git diff --cached` of the current repository (only <path>... when given)
#   --range    the added lines of EVERY commit selected by the arguments that follow (`git log -p`: `a..b`, or `HEAD --not --remotes`
#              for what no remote has), not of their net diff: an address added by a commit and removed by the next is in the
#              history that a push publishes. A single revision scans its whole history.
#   --stdin    a unified diff on standard input
# Exit: 0 nothing found, 1 something found, 2 the scan could not run (fail closed: a push must not go on).
# The output names `file:line` and the kind of finding, NEVER the value found.
#
# Only added lines are read. What is not a finding:
#   - addresses that are not public: private (10/8, 172.16/12, 192.168/16), loopback (127/8), link-local (169.254/16),
#     documentation (192.0.2/24, 198.51.100/24, 203.0.113/24), shared (100.64/10), 0.0.0.0, masks and reserved ranges;
#   - version strings: a number glued to a letter, `-` or `_` before it (`v203.0.113.4`, `chart-203.0.113.4`), a more
#     dotted number (`1.2.3.4.5`), a `-letter` or `+build` after it (`1.2.3.4-rc1`), an image tag (`registry/name:1.2.3.4`);
#   - masked placeholders: `x.x.x.x`, `203.0.113.x`, `198.51.100.xxx`, the key prefix followed by 16 X or by 16 `*`, the
#     AWS documentation example key id, a key id of one repeated character.
# Also read: the host-name form of an address (`ec2-a-b-c-d`, `ip-a-b-c-d`, dashes for dots), with the same rules.
# A line that carries `lsn-allow-ip: <reason>` (a reason of at least 3 characters) is skipped for ADDRESSES: the marker and its
# reason are in the diff, so the reviewer sees them; a bare marker does not skip. There is NO bypass for key ids.
# Binary files and files marked `-diff` are read like any other. A merge commit shows only what differs from ALL its parents
# (`git log --cc`: an evil merge, a conflict resolution); what a parent already had, such as upstream history, is not read. Leading zeros
# (`051.020.001.002`) are not read: a rare form, left out on purpose.
set -uo pipefail

mode=staged; range=(); paths=()
case "${1:-}" in
  -h|--help) sed -n '2,25p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  --stdin) mode=stdin ;;
  --range) mode=range; shift; range=("$@"); ((${#range[@]})) || { echo "lsn-scan-diff: --range needs a revision (a..b, or HEAD --not --remotes)" >&2; exit 2; } ;;
  --staged|"") mode=staged; shift || true; [[ "${1:-}" == -- ]] && { shift; paths=("$@"); } ;;
  *) echo "lsn-scan-diff: unknown option: $1" >&2; exit 2 ;;
esac
command -v python3 >/dev/null || { echo "lsn-scan-diff: python3 is needed" >&2; exit 2; }

case $mode in
  stdin)  diff_cmd=(cat) ;;
  range)  diff_cmd=(git log --format='commit %H' -p -U0 --no-color --no-ext-diff --no-textconv --text --cc "${range[@]}" --) ;;
  staged) diff_cmd=(git diff --cached -U0 --no-color --no-ext-diff --no-textconv --text --)
          ((${#paths[@]})) && diff_cmd+=("${paths[@]}") ;;
esac

tmp="$(mktemp)" || exit 2
trap 'rm -f "$tmp"' EXIT
"${diff_cmd[@]}" >"$tmp" 2>/dev/null || { echo "lsn-scan-diff: cannot read the diff (mode $mode)" >&2; exit 2; }

python3 -I - "$tmp" <<'PY'
import ipaddress, re, sys

IP = re.compile(r'(?<![0-9])(?:(?:25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])\.){3}(?:25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])(?![0-9])')
HOSTFORM = re.compile(r'(?<![\w])(?:ec2|ip)-(\d{1,3})-(\d{1,3})-(\d{1,3})-(\d{1,3})(?![\d])')
MARKER = re.compile(r'lsn-allow-ip:[ \t]*\S{3,}')
AWS = re.compile(r'(?<![A-Z0-9])(AKIA|ASIA)([A-Z0-9]{16})(?![A-Z0-9])')
IMAGE_BEFORE = re.compile(r'[\w.-]+/[\w./-]+:$')   # `registry/name:` right before the number: an image tag

def is_version(line, m):
    """The match sits in a version string rather than being an address."""
    s, e = m.span()
    before = line[s - 1] if s else ''
    after = line[e] if e < len(line) else ''
    nxt = line[e + 1] if e + 1 < len(line) else ''
    if before and (before.isalnum() or before in '_.'):
        return True                                   # v1.2.3.4, 0.1.2.3.4
    if before == '-' and s > 1 and line[s - 2].isalpha():
        return True                                   # chart-203.0.113.4
    if before == ':' and IMAGE_BEFORE.search(line[:s]):
        return True                                   # registry/name:1.2.3.4
    if after == '.' and nxt.isdigit():
        return True                                   # 1.2.3.4.5
    if after in '_+' and after:
        return True                                   # 1.2.3.4+build
    if after == '-' and nxt.isalpha():
        return True                                   # 1.2.3.4-rc1
    if after.isalpha():
        return True
    return False

def placeholder_key(body):
    return 'EXAMPLE' in body or len(set(body)) == 1 or set(body) <= set('X*')

found = []
f = None; n = 0; old_left = new_left = 0; comb = 0
HUNK = re.compile(r'^@@ -\d+(?:,(\d+))? \+(\d+)(?:,(\d+))? @@')
COMB = re.compile(r'^(@{3,}) (?:-\d+(?:,\d+)? )+\+(\d+)(?:,\d+)? @{3,}')   # a merge commit: `--cc`, one column per parent

def scan_text(f, n, text):
    """Added text at f:n -> findings."""
    if not MARKER.search(text):
        for m in HOSTFORM.finditer(text):
            try:
                ip = ipaddress.IPv4Address('.'.join(m.groups()))
            except ValueError:
                continue
            if ip.is_global:
                found.append((f, n, 'public IPv4 address (host name form)'))
                break
        for m in IP.finditer(text):
            if is_version(text, m):
                continue
            try:
                ip = ipaddress.IPv4Address(m.group(0))
            except ValueError:
                continue
            if ip.is_global:
                found.append((f, n, 'public IPv4 address'))
                break
    for m in AWS.finditer(text):                   # no bypass marker for a key id
        if not placeholder_key(m.group(2)):
            found.append((f, n, 'AWS access key id'))
            break

try:
    with open(sys.argv[1], 'rb') as fh:
        raw = fh.read()
except OSError:
    sys.exit(2)
for line in raw.decode('utf-8', 'replace').splitlines():
    if comb:
        # a merge commit shows only what differs from ALL its parents (an evil merge, a conflict resolution): one column per
        # parent, `+` in every column = a line that no parent had. What a parent already had (for instance the history of
        # the upstream remote, brought in by a merge) is not shown, so it is not read.
        pre = line[:comb]
        if len(line) >= comb and set(pre) <= set(' +-'):
            if '-' not in pre:
                if pre == '+' * comb and f is not None:
                    scan_text(f, n, line[comb:])
                n += 1
            continue
        comb = 0
    if old_left > 0 or new_left > 0:
        # inside a hunk: the counts of the hunk header say what a line is, whatever it starts with
        if line.startswith('+'):
            new_left -= 1
            if f is not None:
                scan_text(f, n, line[1:])
            n += 1
        elif line.startswith('-'):
            old_left -= 1
        elif line.startswith('\\'):
            pass                                      # "\ No newline at end of file"
        else:
            old_left -= 1; new_left -= 1; n += 1
        continue
    if line.startswith('+++ '):
        f = line[4:].split('\t')[0]
        f = f[2:] if f.startswith('b/') else f
        if f == '/dev/null': f = None
        continue
    m = COMB.match(line)
    if m:
        comb = len(m.group(1)) - 1
        n = int(m.group(2))
        continue
    m = HUNK.match(line)
    if m:
        old_left = int(m.group(1)) if m.group(1) is not None else 1
        n = int(m.group(2))
        new_left = int(m.group(3)) if m.group(3) is not None else 1
if found:
    for f, n, why in found:
        print('%s:%d: %s' % (f, n, why))
    print('lsn-scan-diff: %d finding(s); the values are not shown. Remove or mask them (x.x.x.x, 203.0.113.x); a justified address takes `lsn-allow-ip: <reason>` on its line, reviewed by lsn-main.' % len(found), file=sys.stderr)
    sys.exit(1)
PY
rc=$?
case $rc in 0|1) exit "$rc" ;; *) echo "lsn-scan-diff: the scan itself failed (exit $rc)" >&2; exit 2 ;; esac
