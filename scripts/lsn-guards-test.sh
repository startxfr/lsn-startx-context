#!/usr/bin/env bash
# Tests of lsn-scan-diff.sh and of the scan inside lsn-push.sh, on throwaway repositories. Offline. Every address and key id is built at run time from parts and is fake, so this file holds
# none (and the scan of this very file stays clean). Usage: scripts/lsn-guards-test.sh
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/lsn-guards-test.XXXXXX")"
trap '[[ -n "${KEEP:-}" ]] || rm -rf "$tmp"' EXIT
fails=0 out="" rc=0

pass() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }
ip() { printf '%s.%s.%s.%s' "$@"; }          # ip 8 8 8 8
awskey() { printf '%s%s' "$1" "$2"; }        # awskey <4 letters> <16 characters>: a key id built at run time
want_rc() { [[ "$rc" == "$1" ]] && pass "exit $1: $2" || bad "$2 (exit $rc, want $1)"; }
has() { grep -qF -- "$1" <<<"$out" && pass "$2" || bad "$2 (no \"$1\")"; }
hasnt() { grep -qF -- "$1" <<<"$out" && bad "$2 (found \"$1\")" || pass "$2"; }

# --- the scanner on diffs ----------------------------------------------------------------------------
mkdiff() { # <file> <line>... : a one-hunk diff that adds the lines
  local f="$1"; shift
  printf 'diff --git a/%s b/%s\nnew file mode 100644\n--- /dev/null\n+++ b/%s\n@@ -0,0 +1,%d @@\n' "$f" "$f" "$f" "$#"
  printf '+%s\n' "$@"
}
scan() { out="$(mkdiff "$@" | "$here/lsn-scan-diff.sh" --stdin 2>&1)"; rc=$?; }
flagged() { # <label> <line>
  scan docs/x.md "$2"; want_rc 1 "$1 is refused"; has "docs/x.md:1:" "$1: file:line is named"
}
clean() { scan docs/x.md "$2"; want_rc 0 "$1 is accepted"; }

pub="$(ip 8 8 8 8)"
flagged "a public address" "server $pub here"
hasnt "$pub" "the value is not printed"
flagged "an address in a URL" "curl http://$(ip 93 184 216 34):8080/x"
flagged "an address with a prefix length" "route $(ip 51 159 0 0)/16"
flagged "an address before a host name" "host $(ip 51 159 3 4).nip.io"
flagged "an address after an equal sign" "ip=$(ip 9 9 9 9)"
flagged "an address in a range" "range $(ip 51 159 0 1)-$(ip 51 159 0 9)"
flagged "an AWS access key id" "key $(awskey AKIA ABCDEFGHIJKLMNOP)"
flagged "an AWS temporary key id" "key: $(awskey ASIA QRSTUVWXYZ234567)"
hasnt "ABCDEFGHIJKLMNOP" "the key id is not printed"
scan docs/y.md "first line" "second $pub"; want_rc 1 "a finding on the second line"; has "docs/y.md:2:" "the line number is right"
scan docs/y.md "++ not a header" "+++ nor this $pub"; want_rc 1 "a line that looks like a diff header is still read"
scan "dir with space/a.md" "x $pub"; want_rc 1 "a path with a space"; has "dir with space/a.md:1:" "the path is named in full"

for c in 10.1.2.3 172.16.0.9 172.31.255.254 192.168.1.20 127.0.0.1 169.254.169.254 192.0.2.5 198.51.100.7 203.0.113.9 100.64.1.1 0.0.0.0 255.255.255.0; do
  IFS=. read -r a b d e <<<"$c"; clean "non public address $c" "x $(ip "$a" "$b" "$d" "$e") y"
done
clean "a version with a v" "version v$(ip 1 2 3 4)"
clean "a release word, with a dash or an underscore" "release-$(ip 1 2 3 4) and version_$(ip 1 2 3 4)"
flagged "an address after a dash or an underscore" "node-$pub or host_$pub"
# lock files and package names: what follows the number settles it, whatever the word before it
q="$(ip 8 8 4 4)"
clean "a package name with a fifth number" "pkg-$q.5"
clean "a package name with a pre-release" "pkg-$q-rc1 and pkg$q-py3"
flagged "a name glued to the number with a letter after it is an address (a host word could be there)" "pkg$(ip 8 8 4 4)rc1"
# a host word before the number is not overridden by what follows the number
flagged "db-ADDRESS-primary" "db-$q-primary"
flagged "ip_ADDRESS_old" "ip_${q}_old"
flagged "proxy-ADDRESS-old" "proxy-$q-old"
flagged "host-ADDRESS_x" "host-${q}_x"
flagged "node-ADDRESS+22" "node-$q+22"
clean "a five-part number after a host word" "dns-$q.5"
# the lock file forms: a URL that ends with an archive name, a wheel, and the key
lk="$(ip 1 1 1 2)"
clean "a sdist URL of a lock file" "sdist = { url = \"https://files.example.org/packages/c3/a4/ab12/click_plugins-$lk.tar.gz\", hash = \"sha256:00\", size = 8 }"
clean "a wheel URL of a lock file" "    { url = \"https://files.example.org/packages/3d/9a/cd34/click_plugins-$lk-py2.py3-none-any.whl\", hash = \"sha256:00\", size = 8 },"
# an archive name settles a version only when the number is the version part of a FILE NAME; a URL whose HOST is an address is read
flagged "an address as the host of an archive URL" "http://$lk/x.tar.gz"
flagged "an address and a port before a wheel" "curl $lk:80/a.whl"
flagged "an address before a comma and a zip" "h=$lk,f.zip"
flagged "an address as a path part before an archive" "mirror/$lk.tar.gz"
flagged "an address host of a URL with a versioned archive" "https://$lk/pkg-1.0.tar.gz"
flagged "a name-address glue before a path" "mirror-$lk/x.tar.gz"
flagged "an address with a word that only starts like a wheel tag" "srv-$lk-pyramid"
clean "a pre-release word after the number" "name-$lk-rc1 and name-$lk-alpha2 and name-$lk-dev and name-$lk-cp311"
flagged "a word that only starts like a pre-release" "node-$lk-primary or node-$lk-preview"
clean "an upper-case VERSION word" "VERSION-$q and Version_$q"
clean "an sdist file name" "click_plugins-$(ip 1 1 1 2).tar.gz and name-$(ip 1 1 1 2).whl and x-$(ip 1 1 1 2).tgz"
clean "a wheel with a python tag" "name-$(ip 1 1 1 2)-py3-none-any.whl"
clean "a section number" "RFC 5321 §$(ip 4 5 3 1).6 and $(ip 4 5 3 1).6"
# the value of a version key is a version (a uv.lock is regenerated by uv: no marker can live in it)
v="$(ip 1 1 1 2)"
clean "a TOML version key (a uv.lock)" "version = \"$v\""
clean "a TOML version key without spaces" "version=\"$v\""
clean "a JSON version key" "\"version\": \"$v\","
clean "a YAML version key" "version: $v"
clean "a YAML version key with a single quote" "version: '$v'"
clean "a key in another case" "VERSION = \"$v\" and Version: $v"
clean "appVersion and app_version" "appVersion: \"$v\" and app_version = '$v'"
flagged "a server key" "server = \"$v\""
flagged "a JSON host key" "\"host\": \"$v\""
flagged "a key that only ends with versions" "versions = \"$v\""
flagged "a key that only starts with version" "version_host = \"$v\""
flagged "an address after the word version in prose" "the version of the node is $v today and the node is $v"
flagged "an address followed by a host name suffix" "host-$q.nip.io"
flagged "an address before a file name that is not an archive" "host-$q.txt and $q.json"
clean "a pre-release" "tag $(ip 1 2 3 4)-rc1 and $(ip 1 2 3 4)+build7"
clean "a pre-release without a dash" "tag $(ip 1 2 3 4)rc1 and $(ip 1 2 3 4)b2"
clean "a five-part version" "release $(ip 1 2 3 4).5 and 0.$(ip 1 2 3 4)"
clean "an image tag" "image: quay.io/startx_lsn/app:$(ip 1 2 3 4)"
clean "a suite release" "version 2027.1.0-alpha.12 at 2026-12-13T09:19:15Z"
clean "a digest" "sha256:3fb7e13e5d179a845c97d78204f3f1064d1907037f26a3ebf91710571151fd93"
clean "masked addresses" "x.x.x.x and 203.0.113.x and 198.51.100.xxx and <ip> and ***.***.***.***"
clean "a number past 255" "id $(ip 2027 1 0 5) and $(ip 256 1 1 1)"
clean "a masked key id" "$(awskey AKIA XXXXXXXXXXXXXXXX) and $(awskey AKIA '****************')"
clean "the AWS documentation example key id" "$(awskey AKIA IOSFODNN7EXAMPLE)"
clean "a key id of one repeated character" "$(awskey AKIA 0000000000000000)"
clean "an address with a marker and a reason" "dns $pub # lsn-allow-ip: Azure platform metadata"
flagged "an address with a bare marker" "dns $pub # lsn-allow-ip"
flagged "an address with a marker and no reason" "dns $pub # lsn-allow-ip:   "
flagged "an address with a marker and a one-letter reason" "dns $pub # lsn-allow-ip: x"
flagged "a key id with the gitleaks marker" "k $(awskey AKIA ABCDEFGHIJKLMNOP) # gitleaks:allow"
flagged "a key id with the address marker" "k $(awskey AKIA ABCDEFGHIJKLMNOP) # lsn-allow-ip: because"
flagged "an address in the host name form" "host ec2-$(ip 8 8 8 8 | tr . -).eu-north-1.compute.amazonaws.com"
flagged "an address in the ip- host name form" "node ip-$(ip 9 9 9 9 | tr . -)"
clean "a private address in the host name form" "node ip-$(ip 10 0 1 2 | tr . -) and ec2-$(ip 172 16 3 4 | tr . -)"
clean "a number past 255 in the host name form" "node ip-$(ip 300 1 1 1 | tr . -)"
clean "an address in a removed line" "ok"
# a removed line is not read: a diff that only deletes
out="$(printf 'diff --git a/x b/x\n--- a/x\n+++ b/x\n@@ -3 +2,0 @@\n-old %s\n' "$pub" | "$here/lsn-scan-diff.sh" --stdin 2>&1)"; rc=$?; want_rc 0 "a removed line with an address"
out="$(printf '' | "$here/lsn-scan-diff.sh" --stdin 2>&1)"; rc=$?; want_rc 0 "an empty diff"

# fail closed: a scan that cannot run is not a clean scan
out="$(cd "$tmp" && "$here/lsn-scan-diff.sh" --staged 2>&1)"; rc=$?; want_rc 2 "outside a repository the scan fails closed"
out="$("$here/lsn-scan-diff.sh" --bogus 2>&1)"; rc=$?; want_rc 2 "an unknown option"
out="$(cd "$tmp" && "$here/lsn-scan-diff.sh" --range nothing..here 2>&1)"; rc=$?; want_rc 2 "a range that does not exist"

# --- the scan of a range reads every commit, and binary files -----------------------------------------
r="$tmp/hist"; git init -q -b devel "$r"; rg() { git -C "$r" "$@"; }
rg config user.email t@example.com; rg config user.name t; rg config commit.gpgsign false
echo base >"$r/a.md"; rg add -A; rg commit -q -m base; base="$(rg rev-parse HEAD)"
printf 'host %s\n' "$pub" >"$r/b.md"; rg add -A; rg commit -q -m "add"
rm "$r/b.md"; rg add -A; rg commit -q -m "remove"
out="$(cd "$r" && "$here/lsn-scan-diff.sh" --range "$base..HEAD" 2>&1)"; rc=$?
want_rc 1 "an address added by one commit and removed by the next is found"; has "b.md:1:" "the commit that added it is named by file:line"
out="$(cd "$r" && "$here/lsn-scan-diff.sh" --range "$base" 2>&1)"; rc=$?; want_rc 0 "a revision with nothing to find (history from the root, base only)"
out="$(cd "$r" && "$here/lsn-scan-diff.sh" --range HEAD 2>&1)"; rc=$?; want_rc 1 "a single revision scans its whole history"
out="$(cd "$r" && git diff --quiet "$base" HEAD && "$here/lsn-scan-diff.sh" --range "$base..HEAD" 2>&1)"; rc=$?; want_rc 1 "the net diff is empty, the history is not"
rg checkout -q -b side "$base"; printf 'host %s\n' "$(ip 9 9 9 9)" >"$r/c.md"; rg add -A; rg commit -q -m side
rg checkout -q devel; rg merge -q --no-ff side -m "merge side"; rg reset -q --hard HEAD
out="$(cd "$r" && "$here/lsn-scan-diff.sh" --range "$base..HEAD" 2>&1)"; rc=$?; want_rc 1 "a leak brought in by a merge is found"; has "c.md:1:" "the merged file is named"
# an "evil merge": the leak is in the merge commit itself, in neither parent
rg checkout -q -b side2 "$base"; echo other >"$r/d.md"; rg add -A; rg commit -q -m side2
rg checkout -q devel; rg merge -q --no-ff --no-commit side2 >/dev/null 2>&1; printf 'host %s\n' "$(ip 9 9 9 9)" >"$r/evil.md"; rg add -A; rg commit -q -m "merge side2 (evil)"
mid="$(rg rev-parse HEAD~1)"
out="$(cd "$r" && "$here/lsn-scan-diff.sh" --range "$mid..HEAD" 2>&1)"; rc=$?; want_rc 1 "a leak that only the merge commit holds is found"; has "evil.md:1:" "the file of the merge commit is named"
# a symlink turned into a regular file (a type change, not an added file), in a commit and staged
r3="$tmp/typ"; git init -q -b devel "$r3"; r3g() { git -C "$r3" "$@"; }
r3g config user.email t@example.com; r3g config user.name t; r3g config commit.gpgsign false
ln -s elsewhere "$r3/link"; r3g add -A; r3g commit -q -m "a symlink"; tbase="$(r3g rev-parse HEAD)"
rm "$r3/link"; printf 'host %s\n' "$pub" >"$r3/link"; r3g add -A
out="$(cd "$r3" && "$here/lsn-scan-diff.sh" --staged 2>&1)"; rc=$?; want_rc 1 "a staged symlink turned into a file is read"; has "link:1:" "the staged type change is named"
r3g commit -q -m "now a file"
out="$(cd "$r3" && "$here/lsn-scan-diff.sh" --range "$tbase..HEAD" 2>&1)"; rc=$?; want_rc 1 "a symlink turned into a file, in a commit, is read"; has "link:1:" "the type change in a commit is named"
# a file marked -diff, and a binary file, in COMMITS (the range path)
rg checkout -q -b bin "$base"; printf '* -diff\n' >"$r/.gitattributes"; printf 'x\0y\nhost %s\n\0' "$(ip 9 9 9 9)" >"$r/blob.bin"; rg add -A; rg commit -q -m bin
out="$(cd "$r" && "$here/lsn-scan-diff.sh" --range "$base..bin" 2>&1)"; rc=$?; want_rc 1 "a binary file marked -diff, in a commit, is read"; has "blob.bin:" "the binary file of the commit is named"
rg checkout -q devel
# a file marked -diff, and a real binary file
r2="$tmp/bin"; git init -q -b devel "$r2"
printf '* -diff\n' >"$r2/.gitattributes"; printf 'host %s\n' "$pub" >"$r2/n.md"; git -C "$r2" add -A
out="$(cd "$r2" && "$here/lsn-scan-diff.sh" --staged 2>&1)"; rc=$?; want_rc 1 "a file marked -diff is read"; has "n.md:1:" "the file marked -diff is named"
git -C "$r2" reset -q; rm "$r2/.gitattributes" "$r2/n.md"
printf 'x\0y\nhost %s\n\0\0' "$pub" >"$r2/blob.dat"; git -C "$r2" add -A
out="$(cd "$r2" && "$here/lsn-scan-diff.sh" --staged 2>&1)"; rc=$?; want_rc 1 "a binary file with an address is read"; has "blob.dat:" "the binary file is named"

# --- what is a line, what is a path, what is a message ---------------------------------------------------
r4="$tmp/odd"; git init -q -b devel "$r4"; r4g() { git -C "$r4" "$@"; }
r4g config user.email t@example.com; r4g config user.name t; r4g config commit.gpgsign false
staged_scan() { out="$(cd "$r4" && "$here/lsn-scan-diff.sh" --staged 2>&1)"; rc=$?; r4g reset -q; find "$r4" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +; }
printf 'title\fpage\nline\nserver %s\n' "$pub" >"$r4/ff.txt"; r4g add -A; staged_scan
want_rc 1 "a form feed is not a line break"; has "ff.txt:3:" "the address after a form feed is on line 3"
printf 'a\rb\rhost %s\r' "$pub" >"$r4/mac.txt"; r4g add -A; staged_scan
want_rc 1 "an old-Mac file (\\r only) is read"; has "mac.txt:1:" "the old-Mac line is named"
printf 'a\xe2\x80\xa8b\n\x1cc\xc2\x85d\nhost %s\n' "$pub" >"$r4/sep.txt"; r4g add -A; staged_scan
want_rc 1 "U+2028, U+0085 and \\x1c are not line breaks"; has "sep.txt:3:" "the address after them is on line 3"
{ head -c 204800 /dev/urandom; printf '\nhost %s\n' "$pub"; } >"$r4/rnd.bin"; r4g add -A; staged_scan
want_rc 1 "200 KB of random binary with an address at the end is read"; has "rnd.bin:" "the random binary file is named"
printf '{"a":"x\\t%s","b":"y\\n%s"}\n' "$pub" "$(ip 9 9 9 9)" >"$r4/j.json"; r4g add -A; staged_scan
want_rc 1 "an address after a JSON escape is read"; has "j.json:1:" "the JSON line is named"
flagged "an address after a backslash-v escape" "s=\"x\\v$pub\""
clean "a version word and a digit" "app version$(ip 1 2 3 4) and Version$(ip 1 2 3 4)"
flagged "an address glued to a word" "host$pub here"
for c in 224.0.0.1 239.255.255.250 128.0.0.0 255.255.254.0 255.255.255.255 248.0.0.0; do
  IFS=. read -r a b d e <<<"$c"; clean "multicast or netmask $c" "x $(ip "$a" "$b" "$d" "$e") y"
done
# a path that holds an address is not printed
mkdir -p "$r4/dir"; printf 'x\n' >"$r4/dir/host-$pub.txt"; r4g add -A; staged_scan
want_rc 1 "a file name that holds an address is a finding"; has "path holds an address" "the path is replaced by a hash"; hasnt "$pub" "the path is not printed"
printf 'x\n' >"$r4/old.txt"; r4g add -A; r4g commit -q -m "old"; r4base="$(r4g rev-parse HEAD)"
r4g mv old.txt "ren-$pub.txt"; r4g commit -q -m "rename only"
out="$(cd "$r4" && "$here/lsn-scan-diff.sh" --range "$r4base..HEAD" 2>&1)"; rc=$?
want_rc 1 "a rename to a name that holds an address is a finding"; has "path holds an address" "the renamed path is replaced by a hash"; hasnt "$pub" "the renamed path is not printed"
# messages: a commit and an annotated tag
printf 'y\n' >"$r4/y.txt"; r4g add -A; r4g commit -q -m "lab note" -m "the node is at $pub today"
out="$(cd "$r4" && "$here/lsn-scan-diff.sh" --range "$r4base..HEAD" 2>&1)"; rc=$?
want_rc 1 "an address in a commit message is a finding"; has "(message):" "the message is named"; hasnt "$pub" "the message value is not printed"
r4g reset -q --hard HEAD~1; r4g commit -q --amend -m "clean message" 2>/dev/null; r4g reset -q --hard "$r4base"
printf 'z\n' >"$r4/z.txt"; r4g add -A; r4g commit -q -m "clean tagged"; r4g tag -a v9 -m "release at $pub"
out="$(cd "$r4" && "$here/lsn-scan-diff.sh" --range "$r4base..HEAD" 2>&1)"; rc=$?
want_rc 1 "an address in an annotated tag message is a finding"; has "tag v9 (message):" "the tag is named"
r4g tag -d v9 >/dev/null; out="$(cd "$r4" && "$here/lsn-scan-diff.sh" --range "$r4base..HEAD" 2>&1)"; rc=$?; want_rc 0 "without the tag the range is clean"
# a new EMPTY file has no +++ line: its name is read from the diff header, and never printed
: >"$r4/empty-host-$pub.txt"; r4g add -A; staged_scan
want_rc 1 "a new empty file with an address in its name is a finding"; has "path holds an address" "the empty file name is replaced by a hash"; hasnt "$pub" "the empty file name is not printed"
# a name that LOOKS like a label is still a path: never printed in clear
: >"$r4/tag $pub.txt"; r4g add -A; staged_scan
want_rc 1 "a file named like a tag label with an address is a finding"; hasnt "$pub" "that name is not printed either"
: >"$r4/commit $pub"; r4g add -A; staged_scan
hasnt "$pub" "a name that starts with commit is not printed"
printf 'x\n' >"$r4/<$pub>.txt"; r4g add -A; staged_scan
hasnt "$pub" "a name that starts with a bracket is not printed"
# the CONTENT of a file whose name holds an address: the finding names the file by a hash, also when the name looks like a label
pub2="$(ip 9 9 9 9)"
printf 'host %s\n' "$pub2" >"$r4/host-$pub.txt"; r4g add -A; staged_scan
want_rc 1 "an address in a file whose name holds another address is a finding"; has ":1: public IPv4 address" "the content finding is reported"; hasnt "$pub" "the name of that file is not printed"
printf 'host %s\n' "$pub2" >"$r4/tag $pub.txt"; r4g add -A; staged_scan
hasnt "$pub" "the name of a file that starts with tag is not printed"; has "path holds an address" "it is shown as a hash"
printf 'host %s\n' "$pub2" >"$r4/commit $pub.txt"; r4g add -A; staged_scan
hasnt "$pub" "the name of a file that starts with commit is not printed"
# the root commit is read even when log.showRoot is false
r5="$tmp/root"; git init -q -b devel "$r5"; git -C "$r5" config user.email t@example.com; git -C "$r5" config user.name t; git -C "$r5" config commit.gpgsign false
printf 'host %s\n' "$pub" >"$r5/root.md"; git -C "$r5" add -A; git -C "$r5" commit -q -m "root"; git -C "$r5" config log.showRoot false
printf 'more\n' >"$r5/more.md"; git -C "$r5" add -A; git -C "$r5" commit -q -m "second"
out="$(cd "$r5" && "$here/lsn-scan-diff.sh" --range HEAD 2>&1)"; rc=$?; want_rc 1 "the root commit is read when log.showRoot is false"; has "root.md:1:" "the root file is named"

# --- lsn-push.sh: the scan at commit time and at push time ------------------------------------------
ws="$tmp/ws" repo="$tmp/ws/lsn-startx-context" origin="$tmp/github.com/startxfr/lsn-startx-context.git"
mkdir -p "$ws" "$origin"
git init -q --bare -b devel "$origin"
git init -q -b devel "$repo"
g() { git -C "$repo" "$@"; }
g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
g remote add origin "$origin"
echo base >"$repo/base.md"; g add -A; g commit -q -m "chore: base"; g push -q origin devel
push() { out="$(LSN_WORKSPACE="$ws" "$here/lsn-push.sh" startx-context "$@" 2>&1)"; rc=$?; }
origin_head() { git -C "$origin" rev-parse devel; }

printf 'dns %s\n' "$pub" >"$repo/leak.md"
head0="$(g rev-parse HEAD)"
push --local -m "docs(x): add a note" -- leak.md
want_rc 1 "a commit with a public address is refused"; has "leak.md:1:" "the commit refusal names file:line"; hasnt "$pub" "the commit refusal does not print the value"
[[ "$(g rev-parse HEAD)" == "$head0" ]] && pass "nothing was committed" || bad "a commit was made"
g reset -q; rm -f "$repo/leak.md"

# the same without paths: -a stages everything
printf 'dns %s\n' "$pub" >"$repo/leak2.md"; head0="$(g rev-parse HEAD)"
push --local -a -m "docs(x): add a note with -a"
want_rc 1 "a commit with -a and a public address is refused"; has "leak2.md:1:" "the -a refusal names file:line"
[[ "$(g rev-parse HEAD)" == "$head0" ]] && pass "nothing was committed with -a" || bad "a commit was made with -a"
g reset -q; rm -f "$repo/leak2.md"

printf 'fine\n' >"$repo/note.md"
push --local -m "docs(x): add a clean note" -- note.md; want_rc 0 "a clean commit goes through"

# a commit made around lsn-push (plain git) is still caught before the push
printf 'dns %s\n' "$pub" >"$repo/late.md"; g add late.md; g commit -q -m "docs(x): late"
before="$(origin_head)"
push; want_rc 1 "a push of a commit with a public address is refused"; has "late.md:1:" "the push refusal names file:line"; hasnt "$pub" "the push refusal does not print the value"
[[ "$(origin_head)" == "$before" ]] && pass "origin did not move" || bad "origin moved"
g reset -q --hard HEAD~1

# an address added by one commit and removed by the next: the net diff is clean, the history that a push publishes is not
printf 'dns %s\n' "$pub" >"$repo/twice.md"; g add twice.md; g commit -q -m "docs(x): twice"
g rm -q -f twice.md; g commit -q -m "docs(x): twice, removed"
before="$(origin_head)"
push; want_rc 1 "a push of an address added then removed is refused"; has "twice.md:1:" "the history refusal names file:line"
[[ "$(origin_head)" == "$before" ]] && pass "origin did not move (history)" || bad "origin moved (history)"
g reset -q --hard HEAD~2

# the fetch: origin moved elsewhere, the push sees it (the tracking ref is updated) and refuses
other="$tmp/other"; git clone -q "$origin" "$other"; git -C "$other" config user.email t@example.com; git -C "$other" config user.name t
git -C "$other" config commit.gpgsign false; echo more >"$other/more.md"; git -C "$other" add -A; git -C "$other" commit -q -m "chore: elsewhere"; git -C "$other" push -q origin devel
push; want_rc 1 "a push behind origin is refused"; has "has commits not in local" "the refusal says origin moved"
[[ "$(g rev-parse origin/devel)" == "$(origin_head)" ]] && pass "origin was fetched before the push" || bad "origin was not fetched"
g merge -q --ff-only origin/devel 2>/dev/null || g reset -q --hard origin/devel
printf 'fine again\n' >"$repo/ok.md"; push --local -m "docs(x): add another clean note" -- ok.md; want_rc 0 "a clean commit on the new devel"
rm -f "$tmp/trace"; GIT_TRACE="$tmp/trace" push; want_rc 0 "a clean push goes through"; [[ "$(origin_head)" == "$(g rev-parse HEAD)" ]] && pass "origin has the commit" || bad "origin lacks the commit"
# what is scanned is what is pushed: the push names the commit that was resolved once (a sha), not the branch name
grep -E 'built-in: git push .* [0-9a-f]{40}:refs/heads/devel' "$tmp/trace" >/dev/null && pass "the push names the scanned commit by its sha" || bad "the push does not name a sha"
grep -E 'built-in: git push .* devel:devel' "$tmp/trace" >/dev/null && bad "the push names the branch, not the scanned commit" || pass "the push does not name the branch"
# only origin and upstream exempt a commit: what a THIRD remote holds is still read
oth="$tmp/other.git"; git init -q --bare -b main "$oth"; seed2="$tmp/seed2"; git clone -q "$oth" "$seed2" 2>/dev/null
git -C "$seed2" config user.email u@example.com; git -C "$seed2" config user.name u; git -C "$seed2" config commit.gpgsign false
printf 'note %s\n' "$pub" >"$seed2/o.md"; git -C "$seed2" add -A; git -C "$seed2" commit -q -m "other"; git -C "$seed2" push -q origin HEAD:main
g remote add other "$oth"; g fetch -q other; g merge -q --no-edit -X ours other/main --allow-unrelated-histories >/dev/null 2>&1
before="$(origin_head)"; push; want_rc 1 "a commit that only a third remote holds is still read"; has "o.md:1:" "the file of the third remote is named"
[[ "$(origin_head)" == "$before" ]] && pass "origin did not move (third remote)" || bad "origin moved (third remote)"
g reset -q --hard HEAD~1; g remote remove other

# what is scanned is what is pushed: a commit that ANOTHER session makes between the scan and the push is not pushed.
# A copy of the scripts, whose scanner (after it has done its work) commits a leak on the branch, once, as another session would.
copy="$tmp/pushcopy"; mkdir -p "$copy/scripts"
cp "$here/lsn-push.sh" "$here/lib.sh" "$copy/scripts/"; cp "$here/../repos.tsv" "$here/../forks.tsv" "$copy/" 2>/dev/null
cp "$here/lsn-scan-diff.sh" "$copy/scripts/lsn-scan-real.sh"
cat >"$copy/scripts/lsn-scan-diff.sh" <<'EOS'
#!/usr/bin/env bash
"$(dirname "$0")/lsn-scan-real.sh" "$@"; rc=$?
if [[ ! -e "$LSN_TEST_FLAG" ]]; then
  : >"$LSN_TEST_FLAG"
  printf 'host %s\n' "$LSN_TEST_IP" >"$LSN_TEST_REPO/race.md"
  git -C "$LSN_TEST_REPO" add race.md
  git -C "$LSN_TEST_REPO" -c commit.gpgsign=false -c user.email=o@example.com -c user.name=o commit -q -n -m "race: a leak made by another session"
fi
exit $rc
EOS
chmod +x "$copy/scripts/"*.sh
printf 'racing\n' >"$repo/racing.md"; g add racing.md; g commit -q -m "docs(x): before the race"
scanned="$(g rev-parse HEAD)"; before="$(origin_head)"
out="$(LSN_WORKSPACE="$ws" LSN_TEST_REPO="$repo" LSN_TEST_IP="$pub" LSN_TEST_FLAG="$tmp/race.flag" "$copy/scripts/lsn-push.sh" startx-context 2>&1)"; rc=$?
want_rc 0 "the push of the scanned commit goes through"
[[ "$(origin_head)" == "$scanned" ]] && pass "origin holds the scanned commit, not the one that came after" || bad "origin holds $(origin_head | cut -c1-7), the scanned one was $(cut -c1-7 <<<"$scanned")"
[[ "$(g rev-parse HEAD)" != "$scanned" ]] && pass "the other session's commit is on the branch, unpushed" || bad "the race did not happen (the test proves nothing)"
git -C "$origin" cat-file -e "$(g rev-parse HEAD)" 2>/dev/null && bad "the leak made after the scan reached origin" || pass "the leak made after the scan did not reach origin"
g reset -q --hard "$scanned"

# a feature branch is scanned too (the force-with-lease path)
g checkout -q -b feat/leak; printf 'dns %s\n' "$pub" >"$repo/feat.md"; g add feat.md; g commit -q -m "docs(x): feature leak"
push; want_rc 1 "a feature branch with a public address is refused"; has "feat.md:1:" "the feature branch refusal names file:line"
git -C "$origin" rev-parse --verify -q refs/heads/feat/leak >/dev/null && bad "the feature branch reached origin" || pass "the feature branch did not reach origin"
g reset -q --hard HEAD~1; printf 'fine\n' >"$repo/feat.md"; g add feat.md; g commit -q -m "docs(x): feature clean"
push; want_rc 0 "a clean feature branch goes through"; git -C "$origin" rev-parse --verify -q refs/heads/feat/leak >/dev/null && pass "the feature branch reached origin" || bad "the feature branch did not reach origin"
g checkout -q devel

echo
if ((fails)); then echo "$fails check(s) FAILED"; exit 1; fi
echo "all checks passed"
