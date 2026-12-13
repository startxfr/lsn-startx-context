#!/usr/bin/env bash
# Refuse a change that adds a public IPv4 address or an AWS access key id. A guardrail of lsn-push.sh, usable by hand.
#
# Usage: lsn-scan-diff.sh [--staged [-- <path>...] | --range <git log revision arguments> | --stdin]      (default: --staged)
#   --staged   the added lines of `git diff --cached` of the current repository (only <path>... when given)
#   --range    the added lines of EVERY commit selected by the arguments that follow (`git log -p`: `a..b`, or `HEAD --not --remotes`
#              for what no remote has), not of their net diff: an address added by a commit and removed by the next is in the
#              history that a push publishes. A single revision scans its whole history. The commit messages, and the messages of
#              the annotated tags that point into the range, are read too.
#   --stdin    a unified diff on standard input
#   --text-stdin <label>   a message on standard input (an annotated tag, for instance), read as text and named by its label
# Exit: 0 nothing found, 1 something found, 2 the scan could not run (fail closed: a push must not go on).
# The output names `file:line` and the kind of finding, NEVER the value found. A path that itself holds an address is not printed:
# it is shown as `<path holds an address #hash>`.
#
# Only added lines are read (and the names of added, renamed and copied files). What is not a finding:
#   - addresses that are not public, by an explicit table of the special-use ranges (RFC 6890: 0/8, 10/8, 100.64/10, 127/8,
#     169.254/16, 172.16/12, 192.0.0/24, 192.0.2/24, 192.88.99/24, 192.168/16, 198.18/15, 198.51.100/24, 203.0.113/24, 224/4,
#     240/4) and by the netmask form (255.255.255.0, 128.0.0.0), whatever the Python version;
#   - version strings: a number after `v`, `ver`, `version` or `release` (with an optional `-` or `_`) or after a `.` (`v203.0.113.4`,
#     `release-203.0.113.4`; `host-203.0.113.4` is an address), a more
#     dotted number (`1.2.3.4.5`), a letter, `-letter` or `+build` after it (`1.2.3.4-rc1`), an image tag (`registry/name:1.2.3.4`);
#     the value of a key called version (`version = "A.B.C.D"` in a TOML lock file, `"version": "A.B.C.D"`, `version: A.B.C.D`);
#     an escape such as `\t203.0.113.4` in a JSON string is NOT a version: the address is read;
#   - masked placeholders: `x.x.x.x`, `203.0.113.x`, `198.51.100.xxx`, the key prefix followed by 16 X or by 16 `*`, the
#     AWS documentation example key id, a key id of one repeated character.
# Also read: the host-name form of an address (`ec2-a-b-c-d`, `ip-a-b-c-d`, dashes for dots), with the same rules.
# A line that carries `lsn-allow-ip: <reason>` (a reason of at least 3 characters) is skipped for ADDRESSES: the marker and its
# reason are in the diff, so the reviewer sees them; a bare marker does not skip. There is NO bypass for key ids.
# Binary files and files marked `-diff` are read like any other, and lines are split on \n only (a form feed or a \r is not a line
# break). A merge commit shows only what differs from ALL its parents (`git log --cc`: an evil merge, a conflict resolution); what
# a parent already had, such as upstream history, is not read. Leading zeros (`051.020.001.002`) are not read: a rare form, left out
# on purpose. The message of a commit that is not made yet is not read (no commit-msg hook).
set -uo pipefail

mode=staged; range=(); paths=(); label=""
case "${1:-}" in
  -h|--help) sed -n '2,32p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  --stdin) mode=stdin ;;
  --text-stdin) mode=text; label="${2:-text}" ;;
  --range) mode=range; shift; range=("$@"); ((${#range[@]})) || { echo "lsn-scan-diff: --range needs a revision (a..b, or HEAD --not --remotes)" >&2; exit 2; } ;;
  --staged|"") mode=staged; shift || true; [[ "${1:-}" == -- ]] && { shift; paths=("$@"); } ;;
  *) echo "lsn-scan-diff: unknown option: $1" >&2; exit 2 ;;
esac
command -v python3 >/dev/null || { echo "lsn-scan-diff: python3 is needed" >&2; exit 2; }

case $mode in
  stdin)  diff_cmd=(cat) ;;
  text)   diff_cmd=(true) ;;
  range)  diff_cmd=(git log --root --format='commit %H' -p -U0 --no-color --no-ext-diff --no-textconv --text --cc "${range[@]}" --) ;;
  staged) diff_cmd=(git diff --cached -U0 --no-color --no-ext-diff --no-textconv --text --)
          ((${#paths[@]})) && diff_cmd+=("${paths[@]}") ;;
esac

tmp="$(mktemp -d)" || exit 2
trap 'rm -rf "$tmp"' EXIT
"${diff_cmd[@]}" >"$tmp/diff" 2>/dev/null || { echo "lsn-scan-diff: cannot read the diff (mode $mode)" >&2; exit 2; }
: >"$tmp/msgs"
if [[ $mode == text ]]; then
  # a message on stdin (for instance an annotated tag): read as text, line by line, under a label
  { printf '\001%s\n' "$label"; cat; } >"$tmp/msgs"
fi
if [[ $mode == range ]]; then
  # the messages: one record per commit (\001 label, then the text), then the annotated tags that point into the range
  git log --root --format='%x01commit %h%n%B' "${range[@]}" -- >"$tmp/msgs" 2>/dev/null || { echo "lsn-scan-diff: cannot read the messages" >&2; exit 2; }
  git rev-list --root "${range[@]}" -- >"$tmp/revs" 2>/dev/null || { echo "lsn-scan-diff: cannot list the commits" >&2; exit 2; }
  while read -r typ ref peeled; do
    [[ "$typ" == tag && -n "$peeled" ]] || continue
    grep -qx -- "$peeled" "$tmp/revs" || continue
    { printf '\001tag %s\n' "$ref"; git for-each-ref --format='%(contents)' "refs/tags/$ref"; } >>"$tmp/msgs" 2>/dev/null
  done < <(git for-each-ref --format='%(objecttype) %(refname:short) %(*objectname)' refs/tags 2>/dev/null)
fi

python3 -I - "$tmp/diff" "$tmp/msgs" <<'PY'
import hashlib, ipaddress, re, sys

IP = re.compile(r'(?<![0-9])(?:(?:25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])\.){3}(?:25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])(?![0-9])')
HOSTFORM = re.compile(r'(?<![\w])(?:ec2|ip)-(\d{1,3})-(\d{1,3})-(\d{1,3})-(\d{1,3})(?![\d])')
MARKER = re.compile(r'lsn-allow-ip:[ \t]*\S{3,}')
AWS = re.compile(r'(?<![A-Z0-9])(AKIA|ASIA)([A-Z0-9]{16})(?![A-Z0-9])')
IMAGE_BEFORE = re.compile(r'[\w.-]+/[\w./-]+:$')   # `registry/name:` right before the number: an image tag
VERSION_WORD = re.compile(r'(?:^|[^A-Za-z0-9])(?:v|ver|version|release)[-_]?$', re.I)

# The special-use ranges (RFC 6890), explicit: the answer must not change with the Python version.
SPECIAL = [ipaddress.ip_network(x) for x in (
    '0.0.0.0/8', '10.0.0.0/8', '100.64.0.0/10', '127.0.0.0/8', '169.254.0.0/16', '172.16.0.0/12', '192.0.0.0/24',
    '192.0.2.0/24', '192.88.99.0/24', '192.168.0.0/16', '198.18.0.0/15', '198.51.100.0/24', '203.0.113.0/24',
    '224.0.0.0/4', '240.0.0.0/4')]

def is_public(ip):
    n = int(ip)
    inv = ~n & 0xffffffff
    if inv & (inv + 1) == 0:                          # a netmask: 255.255.255.0, 128.0.0.0, 255.255.255.255
        return False
    return not any(ip in net for net in SPECIAL)

# the value of a key called version (any case, also appVersion or app_version): `version = "..."`, `"version": "..."`, `version: ...`.
# A lock file (uv.lock) is written by a tool: a marker cannot live in it, so this has to be settled by the scanner.
VERSION_KEY = re.compile(r'version["\']?[ \t]*[:=][ \t]*["\']?$', re.I)
# (ii) the number is the version part of a FILE NAME: glued to the name by - or _ before it, and followed, without a / : , = or @ between, by
# an archive suffix (a sdist or a wheel of a lock file: click_plugins-1.1.1.2.tar.gz, ...-1.1.1.2-py2.py3-none-any.whl). A URL whose HOST is an address
# (http://A.B.C.D/x.tar.gz, A.B.C.D:80/a.whl, A.B.C.D/x.tar.gz) is not a file name: the address is read.
ARCHIVE_FILE = re.compile(r'^[-.\w+]*\.(?:tar|tgz|whl|zip|egg|jar|deb|rpm|gz|bz2|xz)\b["\'`,;)\]}>]*(?:\s|$)', re.I)
# (iii) a pre-release or wheel word right after the number: 1.2.3.4-rc1, -alpha, -beta, -pre, -dev, -post, -py3, -cp311
PRERELEASE_AFTER = re.compile(r'^-(?:(?:rc|alpha|beta|pre|dev|post)\d*|(?:py|cp)\d+)\b', re.I)

def is_version(line, m):
    """The match sits in a version string rather than being an address.
    The order matters: a host word before the number (db-, ip_, node-, proxy-) must not be overridden by what follows the number."""
    s, e = m.span()
    before = line[s - 1] if s else ''
    after = line[e] if e < len(line) else ''
    nxt = line[e + 1] if e + 1 < len(line) else ''
    # (i) a more dotted number: 1.2.3.4.5, a section number 4.5.3.1.6
    if after == '.' and nxt.isdigit():
        return True
    # (ii) the version part of an archive file name: click_plugins-1.1.1.2.tar.gz", name-1.1.1.2-py2.py3-none-any.whl",
    if before in ('-', '_') and ARCHIVE_FILE.match(line[e:]):
        return True
    # (iii) a pre-release or wheel word after the number: -rc1, -py3
    if PRERELEASE_AFTER.match(line[e:]):
        return True
    # (iv) the value of a key called version
    if VERSION_KEY.search(line[:s]):
        return True                                   # version = "1.1.1.2" (TOML, a uv.lock), "version": "1.1.1.2" (JSON), version: 1.1.1.2 (YAML)
    # (v) what comes before the number
    if before == '.':
        return True                                   # 0.1.2.3.4
    if before.isalpha() and s > 1 and line[s - 2] == '\\':
        return False                                  # "\\t203.0.113.4": an escape in a JSON string, not a version
    if before and (before.isalpha() or before in '-_'):
        if VERSION_WORD.search(line[:s]):
            return True                               # v1.2.3.4, Version1.2.3.4, VERSION-1.2.3.4, release-1.2.3.4
        return False                                  # host-203.0.113.4, db-A.B.C.D-primary, ip_A.B.C.D_old: an address, whatever follows
    if before == ':' and IMAGE_BEFORE.search(line[:s]):
        return True                                   # registry/name:1.2.3.4
    # (vi) only when no word comes before the number: the remaining after-rules
    if after and after in '_+':
        return True                                   # 1.2.3.4+build
    if after == '-' and nxt.isalpha():
        return True                                   # 1.2.3.4-rc1
    if after.isalpha():
        return True                                   # 1.2.3.4rc1
    return False

def placeholder_key(body):
    return 'EXAMPLE' in body or len(set(body)) == 1 or set(body) <= set('X*')

found = []
f = None; n = 0; old_left = new_left = 0; comb = 0
seen_paths = {}
HUNK = re.compile(r'^@@ -\d+(?:,(\d+))? \+(\d+)(?:,(\d+))? @@')
COMB = re.compile(r'^(@{3,}) (?:-\d+(?:,\d+)? )+\+(\d+)(?:,\d+)? @{3,}')   # a merge commit: `--cc`, one column per parent

def text_has_address(text):
    if MARKER.search(text):
        return False
    for m in HOSTFORM.finditer(text):
        try:
            if is_public(ipaddress.IPv4Address('.'.join(m.groups()))):
                return True
        except ValueError:
            continue
    for m in IP.finditer(text):
        if is_version(text, m):
            continue
        try:
            if is_public(ipaddress.IPv4Address(m.group(0))):
                return True
        except ValueError:
            continue
    return False

def shown(path):
    """The name to print: never a path that holds an address (it would print the address)."""
    if path not in seen_paths:
        seen_paths[path] = text_has_address(path)
    if seen_paths[path]:
        return '<path holds an address #%s>' % hashlib.sha1(path.encode('utf-8', 'replace')).hexdigest()[:8]
    return path

def note_path(path):
    """A file name is added text too: a path can hold an address."""
    if path and path != '/dev/null':
        if shown(path) != path:
            found.append((shown(path), 0, 'public IPv4 address in the name of the file'))

def scan_text(f, n, text, is_label=False):
    """Added text at f:n -> findings. is_label: f is already a label (a commit or a tag message), not a path."""
    label = f if is_label else shown(f)
    if not MARKER.search(text):
        for m in HOSTFORM.finditer(text):
            try:
                ip = ipaddress.IPv4Address('.'.join(m.groups()))
            except ValueError:
                continue
            if is_public(ip):
                found.append((label, n, 'public IPv4 address (host name form)'))
                break
        for m in IP.finditer(text):
            if is_version(text, m):
                continue
            try:
                ip = ipaddress.IPv4Address(m.group(0))
            except ValueError:
                continue
            if is_public(ip):
                found.append((label, n, 'public IPv4 address'))
                break
    for m in AWS.finditer(text):                   # no bypass marker for a key id
        if not placeholder_key(m.group(2)):
            found.append((label, n, 'AWS access key id'))
            break

try:
    with open(sys.argv[1], 'rb') as fh:
        raw = fh.read()
    with open(sys.argv[2], 'rb') as fh:
        msgs = fh.read()
except OSError:
    sys.exit(2)

# the commit messages and annotated tag messages: records that start with \001<label>
label = None; mn = 0
for line in msgs.decode('utf-8', 'replace').split('\n'):
    if line.startswith('\001'):
        label = line[1:]; mn = 0
        continue
    if label is not None:
        mn += 1
        scan_text('%s (message)' % label, mn, line, True)

# split on \n ONLY: str.splitlines() also breaks on \r, \f, \v, \x1c-\x1e, \x85 and U+2028, and the hunk counts would drift
for line in raw.decode('utf-8', 'replace').split('\n'):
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
    m = re.match(r'^diff --git a/.+ b/(.+)$', line) or re.match(r'^diff --(?:cc|combined) (.+)$', line)
    if m:
        note_path(m.group(1))                         # a new EMPTY file has no +++ line: its name is only here
        continue
    if line.startswith('+++ '):
        f = line[4:].split('\t')[0]
        f = f[2:] if f.startswith('b/') else f
        if f == '/dev/null': f = None
        else: note_path(f)
        continue
    if line.startswith(('rename to ', 'copy to ')):
        note_path(line.split(' to ', 1)[1])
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
    seen = set()
    for f, n, why in found:
        if (f, n, why) in seen: continue
        seen.add((f, n, why))
        print('%s:%d: %s' % (f, n, why))
    print('lsn-scan-diff: %d finding(s); the values are not shown. Remove or mask them (x.x.x.x, 203.0.113.x); a justified address takes `lsn-allow-ip: <reason>` on its line, reviewed by lsn-main.' % len(seen), file=sys.stderr)
    sys.exit(1)
PY
rc=$?
case $rc in 0|1) exit "$rc" ;; *) echo "lsn-scan-diff: the scan itself failed (exit $rc)" >&2; exit 2 ;; esac
