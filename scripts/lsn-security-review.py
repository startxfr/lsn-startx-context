"""Mechanical checks of a security review (rule R11), read-only. Run through lsn-security-review.sh.

Exit codes: 0 every check ok; 1 a check failed; 2 usage error; 3 no failure but findings to judge.
See lsn-security-review.sh --help for what each check does.
"""

import argparse
import json
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile

EXIT_OK, EXIT_FAIL, EXIT_USAGE, EXIT_JUDGE = 0, 1, 2, 3

# Values that are public or documentation-only and never reported.
ALLOWED_IPV4 = re.compile(
    r"^(127\.0\.0\.1|0\.0\.0\.0|255\.255\.255\.\d+|169\.254\.\d+\.\d+|168\.63\.129\.16|100\.100\.100\.200"
    r"|192\.0\.2\.\d+|198\.51\.100\.\d+|203\.0\.113\.\d+)$")
ALLOWED_IPV6 = {"::1", "::", "fd00:ec2::254", "fd00:ec2::23", "fe80::a9fe:a9fe", "fd20:ce::254"}
PATTERNS = {
    "AWS account id": re.compile(r"(?<![0-9])(?:[0-9]{12}|[0-9]{4}-[0-9]{4}-[0-9]{4})(?![0-9])"),
    "AWS access key id": re.compile(r"\b(?:AKIA|ASIA)[0-9A-Z]{16}\b"),
    "ARN": re.compile(r"\barn:aws[a-z-]*:[a-z0-9-]+:[a-z0-9-]*:[0-9]*:[^\s\"']*"),
    "AWS resource id": re.compile(
        r"\b(?:i|vol|vpc|subnet|sg|eni|ami|igw|nat|rtb|eipalloc|snap|lt|tgw|vpce)-[0-9a-f]{8}(?:[0-9a-f]{9})?\b"),
    "Route 53 zone id": re.compile(r"\bZ[0-9A-Z]{12,21}\b"),
    "IPv4": re.compile(r"(?<![0-9.])(?:[0-9]{1,3}\.){3}[0-9]{1,3}(?![0-9]|\.[0-9])"),
    "IPv6": re.compile(r"(?<![0-9A-Fa-f:])(?:[0-9A-Fa-f]{1,4}:){2,7}[0-9A-Fa-f]{0,4}(?::[0-9A-Fa-f]{1,4})*(?![0-9A-Fa-f:])"),
}
STRIP = re.compile(r"sha(?:256|512):[0-9a-f]{32,}|[0-9a-f]{40,}|-[0-9]{14}-[0-9a-f]{12}")
CONTROL = re.compile(r"[\x00-\x08\x0b-\x1f\x7f-\x9f]")
GITLEAKS_FILES = (".gitleaks.toml", ".gitleaksignore")

findings = {"fail": 0, "judge": 0}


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


def git(repo, *args, check=True, text=True):
    cmd = ["git", "-c", "core.hooksPath=/dev/null", "-c", "color.ui=never", "-c", "core.quotePath=true", "-C", repo, *args]
    res = subprocess.run(cmd, capture_output=True, text=text, errors="surrogateescape" if text else None)
    if check and res.returncode != 0:
        raise RuntimeError(f"git {' '.join(args[:3])}: {clean(res.stderr.strip() if text else '')}")
    return res


def mask(value, show):
    if show:
        return value
    return f"{value[:4]}… ({len(value)} chars)"


def resolve_range(repo, rng):
    if ".." not in rng or rng.count("..") != 1 or "..." in rng:
        raise SystemExit(f"usage: the range must be A..B, not {rng!r}")
    left, right = rng.split("..")
    if not left or not right:
        raise SystemExit(f"usage: the range must name both ends: {rng!r}")
    for ref in (left, right):
        if git(repo, "rev-parse", "--verify", "--quiet", f"{ref}^{{commit}}", check=False).returncode != 0:
            raise SystemExit(f"usage: {ref!r} is not a commit of {repo}")
    return left, right


def check_signatures(repo, rng):
    out = git(repo, "log", "--format=%H%x09%G?%x09%s", rng).stdout.splitlines()
    bad = [f"{h[:7]} {g} {clean(s)}" for h, g, s in (l.split("\t", 2) for l in out) if g != "G"]
    if bad:
        fail("signatures: not G:", bad)
    else:
        ok(f"signatures: {len(out)}/{len(out)} G")
    return len(out)


def check_gitleaks(repo, rng, context):
    if not shutil.which("gitleaks"):
        fail("gitleaks is not installed")
        return
    conf = git(context, "show", "origin/main:.gitleaks.toml", check=False)
    if conf.returncode != 0:
        fail("cannot read .gitleaks.toml from origin/main of lsn-startx-context")
        return
    with tempfile.TemporaryDirectory() as tmp:
        cfg = os.path.join(tmp, "gitleaks.toml")
        with open(cfg, "w") as f:
            f.write(conf.stdout)
        ignore = os.path.join(tmp, "empty")
        os.mkdir(ignore)  # a folder with no .gitleaksignore: nothing in the range can silence a finding
        res = subprocess.run(["gitleaks", "git", f"--log-opts={rng}", "-c", cfg, "-i", ignore, "--ignore-gitleaks-allow",
                              "--no-banner", "--redact", repo], capture_output=True, text=True, errors="replace")
    if res.returncode == 0:
        ok("gitleaks: no leaks (config of origin/main, no ignore file, gitleaks:allow ignored)")
    else:
        fail("gitleaks:", [clean(l) for l in (res.stdout + res.stderr).splitlines() if l.strip()][-20:])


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


def scan_added_lines(repo, rng, patterns, show):
    """Every added line of every commit of the range, not only the net diff."""
    raw = git(repo, "log", "-p", "--unified=0", "--no-color", "--no-ext-diff", "--no-textconv", "--diff-merges=off",
              "--src-prefix=a/", "--dst-prefix=b/", "--format=%x00commit %H %P", rng, text=False).stdout
    hits, binaries, merges, gitleaks_changes = [], [], [], []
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
                path = line[6:] if line.startswith("+++ b/") else line[4:]
            elif line.startswith("Binary files "):
                binaries.append(f"{commit}:{clean(line)}")
            elif line.startswith("@@"):
                in_header = False
            if path.rsplit("/", 1)[-1] in GITLEAKS_FILES and f"{commit}:{path}" not in gitleaks_changes:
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
        if "gitleaks:allow" in text:
            gitleaks_changes.append(f"{where}: a gitleaks:allow comment")
        if path.endswith("go.sum"):
            continue
        scan = STRIP.sub("", text)
        for what, rx in PATTERNS.items():
            for mm in rx.finditer(scan):
                v = mm.group(0)
                if what == "IPv4" and (ALLOWED_IPV4.match(v) or any(int(o) > 255 for o in v.split("."))):
                    continue
                if what == "IPv6" and (v.lower() in ALLOWED_IPV6 or v.count(":") < 2 or re.fullmatch(r"[0-9:]+", v)
                                       or v.lower().startswith(("fe80:", "2001:db8:", "2001:0db8:"))):
                    continue
                if what == "ARN" and v.startswith("arn:aws:iam::aws:policy/"):
                    continue
                hits.append(f"{where}: {what}: {clean(mask(v, show))}")
        for i, s in enumerate(patterns, 1):
            if s in text:
                shown = f"local pattern #{i}" if len(s) < 8 or not show else f"local pattern {s}"
                if len(s) >= 8 and not show:
                    shown = f"local pattern #{i} ({s[:4]}…)"
                hits.append(f"{where}: {shown}")
    note = f" (with {len(patterns)} local patterns)" if patterns else ""
    if hits:
        judge("sensitive values in the added lines (a public repository gets none, even partial; a CI run id is fine):",
              hits[:60] + ([f"… and {len(hits) - 60} more"] if len(hits) > 60 else []))
    else:
        ok(f"sensitive values: none in the added lines of any commit{note}")
    if binaries:
        judge("binary files: no check can read them; look at each one:", binaries)
    if merges:
        judge("merge commits: their own changes are not scanned line by line:", merges)
    if gitleaks_changes:
        judge("changes to what silences gitleaks:", gitleaks_changes)


def patch_ids(repo, rng):
    """[(full sha, patch-id or 'EMPTY')] in order."""
    out = []
    for sha in git(repo, "rev-list", "--reverse", rng).stdout.split():
        diff = git(repo, "show", "--no-color", "--no-ext-diff", "--no-textconv", "--format=", sha, text=False).stdout
        res = subprocess.run(["git", "patch-id", "--verbatim"], input=diff, capture_output=True)
        pid = res.stdout.decode().split()[0] if res.stdout.strip() else f"EMPTY:{sha}"
        out.append((sha, pid))
    return out


def check_base(repo, rng, base):
    old = {}
    for sha, pid in patch_ids(repo, base):
        old.setdefault(pid, []).append(sha)
    lines, new = [], 0
    for sha, pid in patch_ids(repo, rng):
        subject = clean(git(repo, "log", "-1", "--format=%s", sha).stdout.strip())
        if old.get(pid):
            lines.append(f"{old[pid].pop(0)[:7]} = {sha[:7]}  {subject}")
        else:
            lines.append(f"NEW     {sha[:7]}  {subject}")
            new += 1
    gone = [s for shas in old.values() for s in shas]
    for sha in gone:
        lines.append(f"GONE    {sha[:7]}  {clean(git(repo, 'log', '-1', '--format=%s', sha).stdout.strip())}")
    print("\n".join(f"      {l}" for l in lines))
    msg = f"patch-ids (verbatim) against {base}: {new} new or changed, {len(gone)} gone"
    if new or gone:
        judge(msg + ": read them")
    else:
        ok(msg)


def go_env(repo):
    """A minimal environment for running the reviewed code: no kubeconfig, no cloud credentials, an empty HOME."""
    keep = {}
    for var in ("GOCACHE", "GOMODCACHE", "GOPATH", "GOPROXY", "GONOSUMDB", "GOPRIVATE", "GOFLAGS", "GOROOT"):
        val = subprocess.run(["go", "env", var], capture_output=True, text=True).stdout.strip()
        if val:
            keep[var] = val
    home = tempfile.mkdtemp(prefix="lsn-review-home.")
    env = {"PATH": os.environ.get("PATH", "/usr/bin:/bin"), "HOME": home, "TMPDIR": tempfile.gettempdir(), "LANG": "C",
           "GOTOOLCHAIN": "local", **keep}
    assets = sorted(d for d in (os.listdir(os.path.join(repo, "bin", "k8s")) if os.path.isdir(os.path.join(repo, "bin", "k8s")) else [])
                    if d.endswith("-linux-amd64"))
    if assets:
        env["KUBEBUILDER_ASSETS"] = os.path.join(repo, "bin", "k8s", assets[-1])
    return env, home


def run_go_test(wt, env, pkg, timeout):
    """Return (verdict, detail): pass, fail-test, timeout, build, setup, killed, other."""
    cmd = ["go", "test", "-count=1", f"-timeout={timeout}s", "-json", "--", pkg]
    try:
        res = subprocess.run(cmd, cwd=wt, env=env, capture_output=True, text=True, errors="replace", timeout=timeout + 120)
    except subprocess.TimeoutExpired:
        return "timeout", "the go command did not end"
    if res.returncode < 0:
        return "killed", f"signal {-res.returncode}"
    failed_tests, actions, raw_other = [], set(), []
    for line in res.stdout.splitlines():
        try:
            ev = json.loads(line)
        except ValueError:
            raw_other.append(line)
            continue
        actions.add(ev.get("Action"))
        out = ev.get("Output") or ""
        if "panic: test timed out" in out:
            return "timeout", "test timed out"
        if ev.get("FailedBuild") or ev.get("Action") == "build-fail":
            actions.add("build-fail")
        if ev.get("Action") == "fail" and ev.get("Test"):
            failed_tests.append(ev["Test"])
    text = res.stderr + "\n".join(raw_other)
    if "build-fail" in actions or "[build failed]" in text or "[setup failed]" in text:
        return "build", clean(text.strip().splitlines()[0] if text.strip() else "build or setup failure")
    if res.returncode == 0:
        return "pass", ""
    if failed_tests:
        return "fail-test", ", ".join(failed_tests[:3])
    return "other", clean(text.strip().splitlines()[0] if text.strip() else f"exit {res.returncode}")


def parse_mutations(path):
    rows = []
    with open(path, encoding="utf-8", errors="strict") as f:
        for n, line in enumerate(f.read().splitlines(), 1):
            if not line.strip() or line.startswith("#"):
                continue
            fields = line.split("\t")
            if len(fields) != 5:
                raise SystemExit(f"usage: {path}:{n}: 5 tab-separated fields expected, got {len(fields)}")
            name, file, old, new, pkg = fields
            unesc = lambda s: s.replace("\\n", "\n").replace("\\t", "\t")
            if not pkg.startswith("./") or ".." in pkg.split("/"):
                raise SystemExit(f"usage: {path}:{n}: the package must be a relative ./ path: {pkg!r}")
            if os.path.isabs(file) or ".." in file.split("/") or not file:
                raise SystemExit(f"usage: {path}:{n}: the file must be relative, inside the repository: {file!r}")
            if not old:
                raise SystemExit(f"usage: {path}:{n}: the old text is empty")
            rows.append((name, file, unesc(old), unesc(new), pkg))
    return rows


def safe_target(wt, file):
    real_wt = os.path.realpath(wt)
    target = os.path.join(wt, file)
    if os.path.islink(target) or os.path.realpath(target) != os.path.join(real_wt, os.path.normpath(file)):
        return None
    if not os.path.realpath(target).startswith(real_wt + os.sep):
        return None
    return target


def restore(wt):
    git(wt, "reset", "--hard", "--quiet")
    git(wt, "clean", "-fdxq")


def check_tests_and_mutations(repo, tip, do_tests, mutations_file, timeout):
    if not os.path.isfile(os.path.join(repo, "go.mod")):
        raise SystemExit("usage: --tests and --mutations run go test, and this repository has no go.mod")
    if not shutil.which("go"):
        fail("go is not installed")
        return
    rows = parse_mutations(mutations_file) if mutations_file else []
    wt = tempfile.mkdtemp(prefix="lsn-review.")
    os.rmdir(wt)
    env, home = go_env(repo)
    try:
        git(repo, "worktree", "add", "--force", "--detach", wt, tip)
        if do_tests:
            verdict, detail = run_go_test(wt, env, "./...", timeout)
            if verdict == "pass":
                ok("go test ./...: ok (clean environment)")
            else:
                fail(f"go test ./...: {verdict} {detail}")
        baseline = {}
        caught = 0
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
                print(f"      caught: {clean(name)} ({detail})")
            elif verdict == "pass":
                fail(f"mutation {clean(name)}: SURVIVED (no test of {pkg} fails)")
            else:
                fail(f"mutation {clean(name)}: INCONCLUSIVE ({verdict}: {detail}); a mutation must keep the code building and end in time")
        if rows and caught == len(rows):
            ok(f"mutations: {caught}/{len(rows)} caught, each against a passing baseline")
    finally:
        git(repo, "worktree", "remove", "--force", wt, check=False)
        git(repo, "worktree", "prune", check=False)
        shutil.rmtree(wt, ignore_errors=True)
        shutil.rmtree(home, ignore_errors=True)


def main():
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
    a = p.parse_intermixed_args()
    repo, context = a.repo_dir, a.context_dir
    try:
        if not a.no_fetch:
            for d in {repo, context}:
                if git(d, "fetch", "--quiet", "origin", check=False).returncode != 0:
                    print(f"[warn] fetch origin failed in {d}: the remote refs may be old", file=sys.stderr)
        resolve_range(repo, a.range)
        if a.base:
            resolve_range(repo, a.base)
        if a.mutations and not os.path.isfile(a.mutations):
            raise SystemExit(f"usage: mutation file not found: {a.mutations}")
        tip = git(repo, "rev-parse", a.range.split("..")[1] + "^{commit}").stdout.strip()
        n = len(git(repo, "rev-list", a.range).stdout.split())
        print(f"== {a.name}  {clean(a.range)}  ({n} commits, tip {tip[:7]})")
        if n == 0:
            ok("nothing to review")
            return EXIT_OK
        check_signatures(repo, a.range)
        check_gitleaks(repo, a.range, context)
        patterns = load_patterns(os.environ.get("LSN_REVIEW_PATTERNS", os.path.expanduser("~/.config/lsn/review-patterns")))
        scan_added_lines(repo, a.range, patterns, a.show_values)
        if a.base:
            check_base(repo, a.range, a.base)
        if a.tests or a.mutations:
            check_tests_and_mutations(repo, tip, a.tests, a.mutations, a.timeout)
    except SystemExit as e:
        if isinstance(e.code, str):
            print(f"[usage] {e.code[7:] if e.code.startswith('usage: ') else e.code}", file=sys.stderr)
            return EXIT_USAGE
        raise
    except RuntimeError as e:
        print(f"[FAIL] {e}", file=sys.stderr)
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
