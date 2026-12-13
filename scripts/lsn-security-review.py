"""Mechanical checks of a security review (rule R11), read-only. Run through lsn-security-review.sh.

Exit codes: 0 every check ok; 1 a check failed; 2 usage error; 3 no failure but findings to judge.
See lsn-security-review.sh --help for what each check does.
"""

import argparse
import ipaddress
import json
import os
import re
import shutil
import signal
import stat
import subprocess
import sys
import tempfile

EXIT_OK, EXIT_FAIL, EXIT_USAGE, EXIT_JUDGE = 0, 1, 2, 3
WT_PREFIX, HOME_PREFIX = "lsn-review.", "lsn-review-home."

# Values that are public or documentation-only and never reported.
ALLOWED_IPV4 = re.compile(
    r"^(127\.0\.0\.1|0\.0\.0\.0|255\.255\.255\.\d+|169\.254\.\d+\.\d+|168\.63\.129\.16|100\.100\.100\.200"
    r"|192\.0\.2\.\d+|198\.51\.100\.\d+|203\.0\.113\.\d+)$")
ALLOWED_IPV6 = {ipaddress.IPv6Address(a) for a in ("fd00:ec2::254", "fd00:ec2::23", "fe80::a9fe:a9fe", "fd20:ce::254")}
PATTERNS = {
    "AWS account id": re.compile(r"(?<![0-9])(?:[0-9]{12}|[0-9]{4}-[0-9]{4}-[0-9]{4})(?![0-9])"),
    "AWS access key id": re.compile(r"\b(?:AKIA|ASIA)[0-9A-Z]{16}\b"),
    "ARN": re.compile(r"\barn:aws[a-z-]*:[a-z0-9-]+:[a-z0-9-]*:[0-9]*:[^\s\"']*"),
    "AWS resource id": re.compile(
        r"\b(?:i|vol|vpc|subnet|sg|eni|ami|igw|nat|rtb|eipalloc|snap|lt|tgw|vpce)-[0-9a-f]{8}(?:[0-9a-f]{9})?\b"),
    "Route 53 zone id": re.compile(r"\bZ[0-9A-Z]{12,21}\b"),
    "EC2 host name": re.compile(r"\bip-[0-9]{1,3}-[0-9]{1,3}-[0-9]{1,3}-[0-9]{1,3}\b"),
    "IPv4": re.compile(r"(?<![0-9.])(?:[0-9]{1,3}\.){3}[0-9]{1,3}(?![0-9]|\.[0-9])"),
    "IPv6": re.compile(r"(?<![0-9A-Za-z:.])[0-9A-Fa-f]{0,4}(?::[0-9A-Fa-f]{0,4}){2,7}(?![0-9A-Za-z:])"),
}
STRIP = re.compile(r"sha(?:256|512):[0-9a-f]{32,}|[0-9a-f]{40,}|\bv[0-9]+\.[0-9]+\.[0-9]+-(?:[0-9a-z.]+\.)?[0-9]{14}-[0-9a-f]{12}\b")
GOSUM_HASH = re.compile(r"\bh1:[A-Za-z0-9+/=]+")
CONTROL = re.compile(r"[\x00-\x08\x0b-\x1f\x7f-\x9f]")
GITLEAKS_FILES = (".gitleaks.toml", ".gitleaksignore", ".gitattributes")
GO_VARS = ("GOROOT", "GOCACHE", "GOMODCACHE", "GOPATH", "GOPROXY", "GONOSUMDB", "GONOPROXY", "GOPRIVATE", "GOFLAGS",
           "GOSUMDB")

findings = {"fail": 0, "judge": 0}


class Usage(Exception):
    """A usage error: exit 2, before any check runs."""


class Interrupted(Exception):
    """SIGTERM or SIGHUP: the cleanup runs as for Ctrl-C."""


_stopping = False


def on_signal(signum, _frame):
    """The first signal stops the run; any later one is ignored, so that it cannot cut the cleanup short (a second TERM
    that arrives before the signal mask is set would otherwise skip the killing of the tests)."""
    global _stopping
    if _stopping:
        return
    _stopping = True
    raise Interrupted(f"signal {signum}")


def clean(text):
    """Text from the repository, made safe for a terminal (no escape sequences)."""
    return CONTROL.sub("?", text)


def ok(msg):
    print(f"[ok] {msg}")


def fail(msg, lines=()):
    findings["fail"] += 1
    print(f"[FAIL] {msg}", file=sys.stderr)
    for line in lines:
        print(f"      {line}", file=sys.stderr)


def judge(msg, lines=()):
    findings["judge"] += 1
    print(f"[JUDGE] {msg}", file=sys.stderr)
    for line in lines:
        print(f"      {line}", file=sys.stderr)


# Replacement objects and grafts could make git show other commits than the real ones: never use them (see check_history).
os.environ["GIT_NO_REPLACE_OBJECTS"] = "1"
os.environ["GIT_GRAFT_FILE"] = os.path.join(os.devnull, "no-grafts")  # a path that cannot exist: no grafts, no warning


def git(repo, *args, check=True, text=True):
    cmd = ["git", "--no-replace-objects", "-c", "core.hooksPath=/dev/null", "-c", "color.ui=never", "-c", "core.quotePath=false",
           "-c", "log.showSignature=false", "-c", "log.showRoot=true", "-c", "i18n.logOutputEncoding=UTF-8", "-C", repo, *args]
    res = subprocess.run(cmd, capture_output=True, text=text, errors="surrogateescape" if text else None)
    if check and res.returncode != 0:
        err = res.stderr if text else res.stderr.decode("utf-8", "replace")
        raise RuntimeError(f"git {' '.join(args[:3])}: {clean(err.strip())}")
    return res


def mask(value, show):
    return value if show else f"{value[:4]}… ({len(value)} chars)"


def resolve_range(repo, rng):
    """A..B to the full SHAs of both ends, resolved once, so that a commit made during the run changes nothing."""
    if rng.count("..") != 1 or "..." in rng:
        raise Usage(f"the range must be A..B, not {rng!r}")
    left, right = rng.split("..")
    if not left or not right:
        raise Usage(f"the range must name both ends: {rng!r}")
    shas = []
    for ref in (left, right):
        res = git(repo, "rev-parse", "--verify", "--quiet", f"{ref}^{{commit}}", check=False)
        if res.returncode != 0:
            raise Usage(f"{ref!r} is not a commit of the repository")
        shas.append(res.stdout.strip())
    return f"{shas[0]}..{shas[1]}", shas[1]


def check_signatures(repo, rng):
    out = git(repo, "log", "--format=%H%x09%G?%x09%s", rng).stdout.splitlines()
    bad = [f"{h[:7]} {g} {clean(s)}" for h, g, s in (l.split("\t", 2) for l in out) if g != "G"]
    if bad:
        fail("signatures: not G:", bad)
    else:
        ok(f"signatures: {len(out)}/{len(out)} G")


def check_gitleaks(repo, rng, context):
    if not shutil.which("gitleaks"):
        fail("gitleaks is not installed")
        return
    conf = git(context, "show", "origin/main:.gitleaks.toml", check=False)
    if conf.returncode != 0:
        fail("cannot read .gitleaks.toml from origin/main of lsn-startx-context")
        return
    # gitleaks reads a .gitleaksignore from the folder it scans, whatever -i says: scan the git directory, where none
    # belongs, and refuse to go on if one is there.
    gitdir = git_dir(repo)
    if os.path.exists(os.path.join(gitdir, ".gitleaksignore")):
        fail(f"{gitdir}/.gitleaksignore exists: it would silence gitleaks; remove it")
        return
    with tempfile.TemporaryDirectory() as tmp:
        cfg, ignore, report = os.path.join(tmp, "gitleaks.toml"), os.path.join(tmp, "empty"), os.path.join(tmp, "r.json")
        with open(cfg, "w") as f:
            f.write(conf.stdout)
        os.mkdir(ignore)
        res = subprocess.run(["gitleaks", "git", f"--log-opts=--root --text --no-textconv --no-ext-diff {rng}", "-c", cfg, "-i", ignore, "--ignore-gitleaks-allow",
                              "--no-banner", "--redact", "-f", "json", "-r", report, gitdir],
                             capture_output=True, text=True, errors="replace")
        leaks = []
        if os.path.exists(report):
            try:
                with open(report) as f:
                    leaks = json.load(f) or []
            except ValueError:
                leaks = []
    if res.returncode == 0 and not leaks:
        ok("gitleaks: no leaks (config of origin/main, no ignore file, gitleaks:allow ignored)")
    elif leaks:
        fail(f"gitleaks: {len(leaks)} finding(s):",
             [clean(f"{l.get('Commit', '?')[:7]}:{l.get('File', '?')}:{l.get('StartLine', '?')}: {l.get('RuleID', '?')}")
              for l in leaks[:40]])
    else:
        fail("gitleaks did not run:", [clean(l) for l in (res.stdout + res.stderr).splitlines() if l.strip()][-10:])


def git_dir(repo):
    return os.path.abspath(os.path.join(repo, git(repo, "rev-parse", "--git-common-dir").stdout.strip()))


def check_attributes(repo):
    """Local attributes (`* -diff`, `binary`) hide changes from git log -p, so from gitleaks and from the scan: refuse them.
    Every diff of this script also passes --text, --no-textconv and --no-ext-diff, so attributes from elsewhere
    (core.attributesFile, the XDG file, a textconv driver) change nothing either."""
    path = os.path.join(git_dir(repo), "info", "attributes")
    try:
        with open(path, errors="replace") as f:
            used = any(l.strip() and not l.lstrip().startswith("#") for l in f)
    except FileNotFoundError:
        return True
    except OSError as e:
        fail(f"cannot read {path}: {e}")
        return False
    if used:
        fail(f"{path} is not empty: local attributes can hide changes from the checks; empty it")
        return False
    return True


def check_history(repo):
    """Replacement refs, grafts and a shallow clone change which commits git walks: refuse to review such a repository."""
    gd = git_dir(repo)
    problems = []
    replaced = git(repo, "for-each-ref", "--format=%(refname)", "refs/replace/").stdout.split()
    if replaced:
        problems.append(f"replacement refs: {', '.join(clean(r) for r in replaced[:5])}")
    for name in ("info/grafts", "shallow"):
        if os.path.exists(os.path.join(gd, name)):
            problems.append(f"{gd}/{name} exists")
    if problems:
        fail("the history of the repository is altered or incomplete; the checks would not see the real commits:", problems)
        return False
    return True


def load_patterns(path):
    if not os.path.exists(path):
        judge(f"no local patterns file {path}: the real ids and IPs of the lab are not looked for")
        return []
    mode = stat.S_IMODE(os.stat(path).st_mode)
    if mode & 0o077:
        fail(f"{path} is readable by others (mode {mode:o}): chmod 600 it; it is not used")
        return []
    with open(path, encoding="utf-8", errors="surrogateescape") as f:
        return [l.strip() for l in f if l.strip() and not l.lstrip().startswith("#")]


def reportable_ipv6(v):
    try:
        addr = ipaddress.IPv6Address(v)
    except ValueError:
        return False
    if "::" not in v and v.count(":") < 7:
        return False
    return not (addr in ALLOWED_IPV6 or addr.is_loopback or addr.is_link_local or addr.is_unspecified
                or addr in ipaddress.IPv6Network("2001:db8::/32") or addr.is_multicast)


def scan_text(text, where, patterns, show, hits):
    scan = STRIP.sub("", text)
    for what, rx in PATTERNS.items():
        for mm in rx.finditer(scan):
            v = mm.group(0)
            if what == "IPv4" and (ALLOWED_IPV4.match(v) or any(int(o) > 255 for o in v.split("."))):
                continue
            if what == "IPv6" and not reportable_ipv6(v):
                continue
            hits.append(f"{where}: {what}: {clean(mask(v, show))}")
    for i, s in enumerate(patterns, 1):
        if s in text:
            if show:
                hits.append(f"{where}: local pattern {clean(s)}")
            elif len(s) < 8:
                hits.append(f"{where}: local pattern #{i}")
            else:
                hits.append(f"{where}: local pattern #{i} ({clean(s[:4])}…)")


def unquote_path(p):
    if len(p) > 1 and p[0] == p[-1] == '"':
        p = p[1:-1].encode("latin-1", "backslashreplace").decode("unicode_escape").encode("latin-1").decode("utf-8", "replace")
    return p


def scan_commits(repo, rng, patterns, show):
    """Every added line of every commit of the range (not only the net diff), and every commit message."""
    hits, binaries, merges, gitleaks_changes = [], [], [], []
    for sha in git(repo, "rev-list", rng).stdout.split():
        msg = git(repo, "log", "-1", "--format=%B", sha).stdout
        for n, line in enumerate(msg.splitlines(), 1):
            scan_text(line, f"{sha[:7]}:(message):{n}", patterns, show, hits)
    raw = git(repo, "log", "-p", "--root", "--text", "--unified=0", "--no-color", "--no-ext-diff", "--no-textconv", "--diff-merges=off",
              "--src-prefix=a/", "--dst-prefix=b/", "--format=%x00commit %H %P", rng, text=False).stdout
    commit, path, line_no, in_header = "?", "?", 0, False
    for bline in raw.split(b"\n"):
        line = bline.decode("utf-8", errors="surrogateescape")
        if line.startswith("\x00commit "):
            parts = line[8:].split()
            commit = parts[0][:7]
            if len(parts) > 2:
                merges.append(commit)
            in_header = False
            continue
        if line.startswith("diff --git "):
            in_header, path = True, "?"
            continue
        if in_header:
            if line.startswith("+++ "):
                target = unquote_path(line[4:])
                path = target[2:] if target.startswith("b/") else target
            elif line.startswith("Binary files "):
                binaries.append(f"{commit}:{clean(line)}")
            elif line.startswith("@@"):
                in_header = False
            if os.path.basename(path) in GITLEAKS_FILES and f"{commit}:{path}" not in gitleaks_changes:
                gitleaks_changes.append(f"{commit}:{path}")
            if in_header:
                continue
        m = re.match(r"@@ -\S+ \+(\d+)", line)
        if m:
            line_no = int(m.group(1))
            continue
        if not line.startswith("+"):
            continue
        text = line[1:]
        where = f"{commit}:{clean(path)}:{line_no}"
        line_no += 1
        if "\x00" in text:
            if f"{commit}:{clean(path)}" not in binaries:
                binaries.append(f"{commit}:{clean(path)}")
            text = text.replace("\x00", " ")
        if "gitleaks:allow" in text:
            gitleaks_changes.append(f"{where}: a gitleaks:allow comment")
        if os.path.basename(path) == "go.sum":
            text = GOSUM_HASH.sub("", text)
        scan_text(text, where, patterns, show, hits)
    note = f" (with {len(patterns)} local patterns)" if patterns else ""
    keys = [h for h in hits if ": AWS access key id: " in h]
    if keys:
        fail("AWS access key ids in the added lines or messages (whatever gitleaks allowed by path):", keys[:20])
    hits = [h for h in hits if ": AWS access key id: " not in h]
    if hits:
        judge("sensitive values in the added lines and messages (a public repository gets none; a CI run id is fine):",
              hits[:60] + ([f"… and {len(hits) - 60} more"] if len(hits) > 60 else []))
    else:
        ok(f"sensitive values: none in the added lines or the messages of any commit{note}")
    if binaries:
        judge("binary files: no check can read them; look at each one:", binaries)
    if merges:
        judge("merge commits: their own changes are not scanned line by line:", merges)
    if gitleaks_changes:
        judge("changes to what silences gitleaks:", gitleaks_changes)


def patch_ids(repo, rng):
    """[(full sha, key)] in order; the key is the verbatim patch-id, or the subject for a commit with no diff."""
    out = []
    for sha in git(repo, "rev-list", "--reverse", rng).stdout.split():
        diff = git(repo, "show", "--text", "--no-color", "--no-ext-diff", "--no-textconv", "--format=", sha, text=False).stdout
        res = subprocess.run(["git", "patch-id", "--verbatim"], input=diff, capture_output=True)
        if res.stdout.strip():
            key = res.stdout.decode().split()[0]
        else:
            key = "EMPTY:" + git(repo, "log", "-1", "--format=%s", sha).stdout.strip()
        out.append((sha, key))
    return out


def check_base(repo, rng, base):
    old = {}
    for sha, key in patch_ids(repo, base):
        old.setdefault(key, []).append(sha)
    lines, new = [], 0
    for sha, key in patch_ids(repo, rng):
        subject = clean(git(repo, "log", "-1", "--format=%s", sha).stdout.strip())
        if old.get(key):
            lines.append(f"{old[key].pop(0)[:7]} = {sha[:7]}  {subject}")
        else:
            lines.append(f"NEW     {sha[:7]}  {subject}")
            new += 1
    gone = [s for shas in old.values() for s in shas]
    for sha in gone:
        lines.append(f"GONE    {sha[:7]}  {clean(git(repo, 'log', '-1', '--format=%s', sha).stdout.strip())}")
    print("\n".join(f"      {l}" for l in lines))
    msg = f"patch-ids (verbatim) against the base: {new} new or changed, {len(gone)} gone"
    if new or gone:
        judge(msg + ": read them")
    else:
        ok(msg)


def version_key(name):
    return [int(x) if x.isdigit() else x for x in re.split(r"[.-]", name)]


def go_env(repo, wt, home, run_tmp):
    """The toolchain that the reviewed module selects (asked in the worktree, with the user's environment), then a
    minimal environment for running its code: no kubeconfig, no cloud credentials, an empty HOME."""
    res = subprocess.run(["go", "env", "-json", *GO_VARS], cwd=wt, capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"go env in the worktree: {clean(res.stderr.strip())}")
    keep = {k: v for k, v in json.loads(res.stdout).items() if v}
    path = os.environ.get("PATH", "/usr/bin:/bin")
    if keep.get("GOROOT"):
        path = os.path.join(keep["GOROOT"], "bin") + os.pathsep + path
    env = {"PATH": path, "HOME": home, "TMPDIR": run_tmp, "GOTMPDIR": run_tmp, "LANG": "C", "GOTOOLCHAIN": "local",
           "GOTELEMETRY": "off", **keep}
    k8s = os.path.join(repo, "bin", "k8s")
    assets = sorted((d for d in (os.listdir(k8s) if os.path.isdir(k8s) else []) if d.endswith("-linux-amd64")),
                    key=version_key)
    if assets:
        env["KUBEBUILDER_ASSETS"] = os.path.join(k8s, assets[-1])
    return env


def run_go_test(wt, env, pkgs, timeout):
    """Return (verdict, detail): pass, fail-test, timeout, build, killed, other."""
    cmd = ["go", "test", "-count=1", f"-timeout={timeout}s", "-json", *([pkgs] if isinstance(pkgs, str) else pkgs)]
    # Its own process group: on a timeout or an interrupt the test binaries, children of go, are killed with it,
    # instead of living on and writing into the temporary HOME after it is removed.
    proc = subprocess.Popen(cmd, cwd=wt, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                            errors="replace", start_new_session=True)
    try:
        stdout, stderr = proc.communicate(timeout=timeout + 120)
    except subprocess.TimeoutExpired:
        kill_group(proc)
        return "timeout", "the go command did not end"
    except BaseException:
        kill_group(proc)
        raise
    res = subprocess.CompletedProcess(cmd, proc.returncode, stdout, stderr)
    if res.returncode < 0:
        return "killed", f"signal {-res.returncode}"
    failed_tests, build_lines, raw_other, built_fail = [], [], [], False
    for line in res.stdout.splitlines():
        try:
            ev = json.loads(line)
        except ValueError:
            raw_other.append(line)
            continue
        out = ev.get("Output") or ""
        if "panic: test timed out" in out:
            return "timeout", "test timed out"
        if ev.get("Action") == "build-output":
            build_lines.append(out.strip())
        if ev.get("FailedBuild") or ev.get("Action") == "build-fail":
            built_fail = True
        if ev.get("Action") == "fail" and ev.get("Test"):
            failed_tests.append(ev["Test"])
        if ev.get("Action") == "output" and "[no test files]" in out:
            raw_other.append(out.strip())
    text = "\n".join(build_lines + raw_other + res.stderr.splitlines())
    first = clean(next((l for l in text.splitlines() if l.strip()), ""))
    if built_fail or "[build failed]" in text or "[setup failed]" in text:
        return "build", first or "build or setup failure"
    if res.returncode == 0:
        if "no Go files" in text or "matched no packages" in text:
            return "other", first
        return "pass", ""
    if failed_tests:
        return "fail-test", ", ".join(failed_tests[:3])
    return "other", first or f"exit {res.returncode}"


def kill_group(proc):
    blocked = signal.pthread_sigmask(signal.SIG_BLOCK, {signal.SIGTERM, signal.SIGHUP, signal.SIGINT})
    try:
        _kill_group(proc)
    finally:
        signal.pthread_sigmask(signal.SIG_SETMASK, blocked)


def _kill_group(proc):
    for sig, wait in ((signal.SIGTERM, 5), (signal.SIGKILL, None)):
        try:
            os.killpg(proc.pid, sig)
        except ProcessLookupError:
            break
        try:
            proc.wait(timeout=wait)
            break
        except subprocess.TimeoutExpired:
            continue
    try:
        os.killpg(proc.pid, signal.SIGKILL)  # what is left of the group, test binaries included
    except ProcessLookupError:
        pass
    proc.wait()


def remove_home(home):
    """The temporary HOME. A test that ran a rootless container engine leaves files of other user ids there."""
    shutil.rmtree(home, ignore_errors=True)
    if os.path.exists(home) and shutil.which("podman"):
        try:
            subprocess.run(["podman", "unshare", "sh", "-c",
                            'grep -F " $1" /proc/self/mountinfo | cut -d" " -f5 | sort -r | while read -r m; do umount -l "$m"; done; '
                            'rm -rf "$1"', "sh", home], capture_output=True, timeout=120)
        except subprocess.TimeoutExpired:
            pass
    if os.path.exists(home):
        fail(f"the temporary HOME {home} could not be removed: a test ran a container engine; remove it by hand")


def unescape(s):
    out, i = [], 0
    while i < len(s):
        if s[i] == "\\" and i + 1 < len(s) and s[i + 1] in "nt\\":
            out.append({"n": "\n", "t": "\t", "\\": "\\"}[s[i + 1]])
            i += 2
        else:
            out.append(s[i])
            i += 1
    return "".join(out)


def parse_mutations(path):
    try:
        with open(path, encoding="utf-8", errors="strict") as f:
            lines = f.read().splitlines()
    except (OSError, UnicodeDecodeError) as e:
        raise Usage(f"cannot read the mutation file {path}: {e}")
    rows = []
    for n, line in enumerate(lines, 1):
        if not line.strip() or line.startswith("#"):
            continue
        fields = line.split("\t")
        if len(fields) != 5:
            raise Usage(f"{path}:{n}: 5 tab-separated fields expected, got {len(fields)}")
        name, file, old, new, pkg = fields
        parts = file.split("/")
        if not re.fullmatch(r"\./[A-Za-z0-9_./-]*", pkg) or ".." in pkg.split("/") or "..." in pkg:
            raise Usage(f"{path}:{n}: the package must be a relative ./ path: {pkg!r}")
        if not file or os.path.isabs(file) or ".." in parts or ".git" in parts:
            raise Usage(f"{path}:{n}: the file must be relative, inside the repository, outside .git: {file!r}")
        if not old:
            raise Usage(f"{path}:{n}: the old text is empty")
        rows.append((name, file, unescape(old), unescape(new), pkg))
    return rows


def safe_target(wt, file):
    real_wt = os.path.realpath(wt)
    target = os.path.join(wt, file)
    if os.path.islink(target):
        return None
    real = os.path.realpath(target)
    if real != os.path.join(real_wt, os.path.normpath(file)) or not real.startswith(real_wt + os.sep):
        return None
    return target


def restore(wt):
    git(wt, "reset", "--hard", "--quiet")
    git(wt, "clean", "-fdxq")


LOCK_REASON = "lsn-security-review "


def proc_start(pid):
    """The start time of a process, in clock ticks since boot, or None when there is none."""
    try:
        with open(f"/proc/{pid}/stat") as f:
            return f.read().rsplit(")", 1)[1].split()[19]
    except (OSError, IndexError):
        return None


def pid_ns():
    try:
        return os.readlink("/proc/self/ns/pid")
    except OSError:
        return "?"


def lock_reason():
    return f"{LOCK_REASON}host={os.uname().nodename} pidns={pid_ns()} pid={os.getpid()} start={proc_start(os.getpid())}"


def pid_gone(pid):
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return True
    except PermissionError:
        return False
    return False


def lock_is_dead(reason):
    """A lock of ours whose run is gone: same host and PID namespace, and no process with that pid and start time.
    A lock of another host or namespace is never judged dead from here, nor one that cannot be judged (no /proc)."""
    rest = reason[len(LOCK_REASON):]
    if rest.startswith("pid ") and "=" not in rest:  # the format of before eb1d809: "pid N", this host only
        try:
            return pid_gone(int(rest.split()[1]))
        except (ValueError, IndexError):
            return False
    fields = dict(f.split("=", 1) for f in rest.split() if "=" in f)
    if fields.get("host") != os.uname().nodename or fields.get("pidns") in (None, "?") or fields.get("pidns") != pid_ns():
        return False
    try:
        pid = int(fields.get("pid", ""))
    except ValueError:
        return False
    recorded, now = fields.get("start"), proc_start(pid)
    if recorded in (None, "None") or now is None:
        return pid_gone(pid)  # no start time to compare (no /proc, hidepid): only a pid that no longer exists counts as dead
    return now != recorded


def prune_stale(repo):
    """Worktrees left by a run that was killed: ours carry a lock with the pid of their run; only a dead run's is removed.
    A worktree of a run that is still going is never touched."""
    entries, cur = [], {}
    for line in git(repo, "worktree", "list", "--porcelain").stdout.splitlines() + [""]:
        if not line:
            if cur:
                entries.append(cur)
            cur = {}
        elif line.startswith("worktree "):
            cur["path"] = line[9:]
        elif line.startswith("locked"):
            cur["locked"] = line[7:] if len(line) > 6 else ""
    tmp = os.path.realpath(tempfile.gettempdir())
    for e in entries:
        reason = e.get("locked") or ""
        path = e.get("path", "")
        if not reason.startswith(LOCK_REASON) or not lock_is_dead(reason):
            continue
        if os.path.dirname(os.path.realpath(path)) != tmp or not os.path.basename(path).startswith(WT_PREFIX):
            continue  # only our own worktrees, in the temporary folder, are ever removed
        git(repo, "worktree", "unlock", e["path"], check=False)
        git(repo, "worktree", "remove", "--force", "--force", e["path"], check=False)
        shutil.rmtree(e["path"], ignore_errors=True)
    git(repo, "worktree", "prune", check=False)


def test_packages(wt, env, exclude):
    """The packages of ./..., without those that need a cluster (the end-to-end suites, by default)."""
    res = subprocess.run(["go", "list", "./..."], cwd=wt, env=env, capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"go list ./...: {clean(res.stderr.strip())}")
    pkgs = res.stdout.split()
    kept = [p for p in pkgs if not re.search(exclude, p)]
    return kept, len(pkgs) - len(kept)


def check_tests_and_mutations(repo, tip, do_tests, rows, timeout, exclude):
    if not shutil.which("go"):
        fail("go is not installed")
        return
    prune_stale(repo)
    wt = home = run_tmp = None
    try:
        home = tempfile.mkdtemp(prefix=HOME_PREFIX)
        run_tmp = tempfile.mkdtemp(prefix="lsn-review-tmp.")
        wt = tempfile.mkdtemp(prefix=WT_PREFIX)
        os.rmdir(wt)
        git(repo, "worktree", "add", "--force", "--detach", "--lock", "--reason", lock_reason(), wt, tip)
        env = go_env(repo, wt, home, run_tmp)
        if do_tests:
            pkgs, skipped = test_packages(wt, env, exclude)
            verdict, detail = run_go_test(wt, env, pkgs, timeout)
            label = f"go test ({len(pkgs)} packages, {skipped} excluded by {exclude!r})"
            if verdict == "pass":
                ok(f"{label}: ok (clean environment, {os.path.basename(env.get('GOROOT', 'go'))})")
            else:
                fail(f"{label}: {verdict}: {detail}")
        baseline, caught = {}, 0
        for name, file, old, new, pkg in rows:
            if pkg not in baseline:
                baseline[pkg] = run_go_test(wt, env, pkg, timeout)
                if baseline[pkg][0] != "pass":
                    fail(f"baseline of {pkg} does not pass ({baseline[pkg][0]}: {baseline[pkg][1]}): its mutations are INCONCLUSIVE")
            if baseline[pkg][0] != "pass":
                continue
            target = safe_target(wt, file)
            if target is None or not os.path.isfile(target):
                fail(f"mutation {clean(name)}: INCONCLUSIVE ({clean(file)} is not a regular file inside the worktree)")
                continue
            with open(target, encoding="utf-8", errors="surrogateescape") as f:
                text = f.read()
            count = text.count(old)
            if count != 1:
                fail(f"mutation {clean(name)}: INCONCLUSIVE (the old text is {'absent' if count == 0 else 'not unique'} in {clean(file)})")
                continue
            with open(target, "w", encoding="utf-8", errors="surrogateescape") as f:
                f.write(text.replace(old, new, 1))
            try:
                verdict, detail = run_go_test(wt, env, pkg, timeout)
            finally:
                restore(wt)
            if verdict == "fail-test":
                caught += 1
                print(f"      caught: {clean(name)} ({clean(detail)})")
            elif verdict == "pass":
                fail(f"mutation {clean(name)}: SURVIVED (no test of {pkg} fails)")
            else:
                fail(f"mutation {clean(name)}: INCONCLUSIVE ({verdict}: {detail}); a mutation must keep the code building and end in time")
        if rows and caught == len(rows):
            ok(f"mutations: {caught}/{len(rows)} caught, each against a passing baseline")
    finally:
        # A second signal must not cut the cleanup short.
        blocked = signal.pthread_sigmask(signal.SIG_BLOCK, {signal.SIGTERM, signal.SIGHUP, signal.SIGINT})
        if wt:
            git(repo, "worktree", "unlock", wt, check=False)
            git(repo, "worktree", "remove", "--force", "--force", wt, check=False)
            shutil.rmtree(wt, ignore_errors=True)
            git(repo, "worktree", "prune", check=False)
        if run_tmp:
            shutil.rmtree(run_tmp, ignore_errors=True)
        if home:
            remove_home(home)
        signal.pthread_sigmask(signal.SIG_SETMASK, blocked)


def main():
    for sig in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
        signal.signal(sig, on_signal)
    p = argparse.ArgumentParser(prog="lsn-security-review.sh", add_help=False)
    p.add_argument("repo_dir")
    p.add_argument("name")
    p.add_argument("context_dir")
    p.add_argument("range", nargs="?", default="origin/devel..devel")
    p.add_argument("--base")
    p.add_argument("--tests", action="store_true")
    p.add_argument("--mutations")
    p.add_argument("--no-fetch", action="store_true")
    p.add_argument("--show-values", action="store_true")
    p.add_argument("--timeout", type=int, default=900)
    p.add_argument("--exclude", default=r"(^|/)e2e($|/)")
    a = p.parse_intermixed_args()
    repo, context = a.repo_dir, a.context_dir
    try:
        # Everything that can be a usage error is checked before the first check runs.
        if a.timeout <= 0:
            raise Usage("--timeout must be a positive number of seconds")
        try:
            re.compile(a.exclude)
        except re.error as e:
            raise Usage(f"--exclude is not a regular expression: {e}")
        rows = parse_mutations(a.mutations) if a.mutations else []
        for row in rows:
            if re.search(a.exclude, row[4].lstrip("./")):
                raise Usage(f"mutation {row[0]}: the package {row[4]} matches --exclude {a.exclude!r} (a suite that needs a cluster)")
        if (a.tests or a.mutations) and not os.path.isfile(os.path.join(repo, "go.mod")):
            raise Usage("--tests and --mutations run go test, and this repository has no go.mod")
        if not a.no_fetch:
            for d in {repo, context}:
                if git(d, "fetch", "--quiet", "origin", check=False).returncode != 0:
                    print(f"[warn] fetch origin failed in {d}: the remote refs may be old", file=sys.stderr)
        rng, tip = resolve_range(repo, a.range)
        base = resolve_range(repo, a.base)[0] if a.base else None
        n = len(git(repo, "rev-list", rng).stdout.split())
        print(f"== {a.name}  {clean(a.range)} = {rng.split('..')[0][:7]}..{tip[:7]}  ({n} commits)")
        if n == 0:
            ok("nothing to review")
            return EXIT_OK
        if not check_history(repo):
            # The checks still read the real commits (no replacement objects, no grafts), but an "ok" below is partial: the
            # run fails anyway, and its other results are a help to clean the repository, not evidence.
            print("[warn] PARTIAL: the history is altered; every [ok] below is partial and the run fails", file=sys.stderr)
        check_signatures(repo, rng)
        check_attributes(repo)
        check_gitleaks(repo, rng, context)
        patterns = load_patterns(os.environ.get("LSN_REVIEW_PATTERNS", os.path.expanduser("~/.config/lsn/review-patterns")))
        scan_commits(repo, rng, patterns, a.show_values)
        if base:
            check_base(repo, rng, base)
        if a.tests or rows:
            check_tests_and_mutations(repo, tip, a.tests, rows, a.timeout, a.exclude)
    except Usage as e:
        print(f"[usage] {e}", file=sys.stderr)
        return EXIT_USAGE
    except (RuntimeError, Interrupted, KeyboardInterrupt) as e:
        print(f"[FAIL] stopped: {clean(str(e)) or 'interrupted'}", file=sys.stderr)
        return EXIT_FAIL
    print()
    if findings["fail"]:
        print(f"[warn] {findings['fail']} check(s) failed: not OK as is", file=sys.stderr)
        return EXIT_FAIL
    if findings["judge"]:
        print("[warn] no check failed, but the findings above are to judge before an OK", file=sys.stderr)
        return EXIT_JUDGE
    ok("every mechanical check passed: the reading of the code is still to do")
    return EXIT_OK


if __name__ == "__main__":
    sys.exit(main())
