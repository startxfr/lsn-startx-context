#!/usr/bin/env bash
# Read-only trace of the SNO before and after an OLM upgrade or a suite release change, and the comparison of two traces.
#
# Why: a gate asks "what rolled, and what did not?". This records pod names, UIDs and restarts, the Keycloak UIDs, the operator
# (CSV, Subscription, InstallPlans, CatalogSource image), the platforms and Suites with their conditions, the images of the
# Deployments and the Drive values, then lists what changed between two traces. Lesson of the v0.8.1 gate: an AFTER trace taken
# 15 s after the CSV was Succeeded came before the new operator reconciled the Suites; use --wait.
#
# Usage:
#   trace.sh [--label NAME] [--out FILE] [--kubeconfig PATH] [--namespaces "NS1 NS2"] [--wait [SECONDS]]
#   trace.sh compare BEFORE AFTER [--all]
#   trace.sh --help
#
#   --label NAME        word put in the file name and the header (default: trace)
#   --out FILE          output file (default: ~/.local/state/lsn-gate/trace-<label>-<UTC time>.txt); refused inside a Git repository
#   --kubeconfig PATH   kubeconfig to use. Default: ~/.kube/lsnsno.kubeconfig. Any other path needs this option; ~/.kube/config is
#                       always refused, and the KUBECONFIG variable is ignored
#   --namespaces "..."  namespaces whose pods are listed (default: lasuite-dev lasuite-dev-allinone lasuite-demo lasuite-demo-suite)
#   --wait [SECONDS]    before tracing, wait until the latest lsn-operator CSV is Succeeded, SECONDS (default 90) have passed since it
#                       became Succeeded, and every Suite is Available with Progressing False; gives up after 15 minutes and traces
#                       anyway, saying so in the header. Without --wait: take the AFTER trace about 1 to 2 minutes after the CSV
#                       is Succeeded, never at once
#   compare             list, per namespace, the Running pods that disappeared, appeared or restarted, then the other differences
#                       (operator, Suites, conditions, Keycloak, images, Drive values). Completed pods (Jobs and CronJobs rotate by
#                       themselves) are only counted, unless --all
#
# Read-only by construction: the only oc verbs the script can run are get, describe and logs (a wrapper refuses the others). It never
# reads a Secret and never prints a ConfigMap. Container environment variables and Drive values are printed only for an allow-list of
# non-secret settings; any name that looks like a credential is shown as <redacted>.
set -euo pipefail

STATE_DIR="${HOME}/.local/state/lsn-gate"
DEFAULT_KUBECONFIG="${HOME}/.kube/lsnsno.kubeconfig"
DEFAULT_NAMESPACES="lasuite-dev lasuite-dev-allinone lasuite-demo lasuite-demo-suite"
SELF="$(basename "$0")"

usage() { sed -n '2,/^set -euo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; }
die() { echo "${SELF}: $*" >&2; exit 2; }

# ---------------------------------------------------------------- compare
compare() {
  [ "$#" -ge 2 ] || die "compare needs BEFORE and AFTER"
  local before=$1 after=$2 all=${3:-}
  [ -r "$before" ] || die "cannot read $before"
  [ -r "$after" ] || die "cannot read $after"
  python3 - "$before" "$after" "$all" <<'PY'
import sys, re

before, after, show_all = sys.argv[1], sys.argv[2], sys.argv[3] == "--all"


def parse(path):
    sections, cur = {}, None
    for line in open(path, encoding="utf-8"):
        line = line.rstrip("\n")
        if line.startswith("## "):
            cur = line[3:]
            sections[cur] = []
        elif cur is not None and line:
            sections[cur].append(line)
        elif cur is None and line.startswith("# "):
            sections.setdefault("header", []).append(line)
    return sections


b, a = parse(before), parse(after)
print(f"compare BEFORE {before}\n        AFTER  {after}")
for s in (b, a):
    for h in s.get("header", []):
        print("   ", h)
changes = 0

# pods: tab separated  namespace, name, uid, restarts, phase
def pods(sec):
    out = {}
    for line in sec.get("pods", []):
        f = line.split("\t")
        if len(f) == 5:
            out[(f[0], f[1])] = f
    return out


pb, pa = pods(b), pods(a)
namespaces = sorted({k[0] for k in list(pb) + list(pa)})
print("\n## Pods")
for ns in namespaces:
    nb = {k[1]: v for k, v in pb.items() if k[0] == ns}
    na = {k[1]: v for k, v in pa.items() if k[0] == ns}
    done = ("Succeeded", "Failed")
    rows = []
    for name in sorted(set(nb) | set(na)):
        x, y = nb.get(name), na.get(name)
        run_x = x is not None and x[4] not in done
        run_y = y is not None and y[4] not in done
        if x and y and x[2] == y[2] and x[3] == y[3] and x[4] == y[4]:
            continue
        if x and not y:
            rows.append((run_x, f"  - gone      {name}  uid {x[2]}  restarts {x[3]}  {x[4]}"))
        elif y and not x:
            rows.append((run_y, f"  + new       {name}  uid {y[2]}  restarts {y[3]}  {y[4]}"))
        else:
            what = []
            if x[2] != y[2]:
                what.append(f"uid {x[2]} -> {y[2]}")
            if x[3] != y[3]:
                what.append(f"restarts {x[3]} -> {y[3]}")
            if x[4] != y[4]:
                what.append(f"phase {x[4]} -> {y[4]}")
            rows.append((run_y or run_x, f"  ~ changed   {name}  " + ", ".join(what)))
    live = [r for r in rows if r[0]]
    jobs = [r for r in rows if not r[0]]
    changes += len(live)
    print(f"{ns}: {len(nb)} pods before, {len(na)} after; Running pods changed: {len(live)}; completed (Job, CronJob) pods changed: {len(jobs)}")
    for _, text in live:
        print(text)
    if show_all:
        for _, text in jobs:
            print(text)

# every other section: a plain line difference
print("\n## Other differences")
other = False
for name in sorted(set(b) | set(a)):
    if name in ("pods", "header"):
        continue
    x, y = b.get(name, []), a.get(name, [])
    if x == y:
        continue
    other = True
    changes += 1
    print(f"[{name}]")
    sx, sy = set(x), set(y)
    for line in x:
        if line not in sy:
            print("  - " + line[:240])
    for line in y:
        if line not in sx:
            print("  + " + line[:240])
if not other:
    print("none")
print(f"\n{changes} difference group(s). Read the pod rows against what the change is expected to roll.")
PY
}

# ---------------------------------------------------------------- trace
trace() {
  local label=trace out="" kubeconfig="" namespaces="$DEFAULT_NAMESPACES" wait_s="" settle=90
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --label) label=${2:?--label needs a value}; shift 2 ;;
      --out) out=${2:?--out needs a file}; shift 2 ;;
      --kubeconfig) kubeconfig=${2:?--kubeconfig needs a path}; shift 2 ;;
      --namespaces) namespaces=${2:?--namespaces needs a list}; shift 2 ;;
      --wait)
        wait_s=yes
        if [ "$#" -ge 2 ] && [[ "$2" =~ ^[0-9]+$ ]]; then settle=$2; shift; fi
        shift ;;
      -h|--help) usage; exit 0 ;;
      *) die "unknown option $1 (see --help)" ;;
    esac
  done
  [[ "$label" =~ ^[A-Za-z0-9._-]+$ ]] || die "the label may only hold letters, digits, dot, dash and underscore"
  command -v oc >/dev/null || die "oc not found"
  command -v python3 >/dev/null || die "python3 not found"

  # kubeconfig: the lab one by default, anything else only when asked, never the default kubeconfig of the user
  local kc=${kubeconfig:-$DEFAULT_KUBECONFIG}
  kc="$(readlink -f -- "$kc")"
  [ -r "$kc" ] || die "cannot read the kubeconfig $kc"
  [ "$kc" != "$(readlink -f -- "${HOME}/.kube/config" 2>/dev/null || echo /nonexistent)" ] || die "refusing ~/.kube/config"
  KC="$kc"

  # output: outside every Git repository
  local stamp; stamp="$(date -u +%Y%m%dT%H%M%SZ)"
  [ -n "$out" ] || out="${STATE_DIR}/trace-${label}-${stamp}.txt"
  local dir; dir="$(dirname -- "$out")"
  mkdir -p -- "$dir"; chmod 700 -- "$dir" 2>/dev/null || true
  if git -C "$dir" rev-parse --is-inside-work-tree >/dev/null 2>&1; then die "refusing to write inside a Git repository ($dir)"; fi

  k get --raw /version >/dev/null 2>&1 || k version >/dev/null 2>&1 || die "the cluster does not answer with $KC"

  local waited="not requested"
  if [ -n "$wait_s" ]; then waited="$(wait_settled "$settle")"; fi

  umask 077
  {
    echo "# trace ${label}"
    echo "# taken $(date -u +%FT%TZ) with the kubeconfig $(basename -- "$KC"), read-only"
    echo "# wait: ${waited}"
    sec "operator"
    k get csv -n openshift-operators -o custom-columns=NAME:.metadata.name,PHASE:.status.phase,REPLACES:.spec.replaces --no-headers 2>/dev/null | grep -i lsn-operator || true
    local opns
    opns="$(k get subscription -A -o jsonpath='{range .items[?(@.spec.name=="lsn-operator")]}{.metadata.namespace}{"\n"}{end}' 2>/dev/null | head -1)"
    opns=${opns:-lasuite-operator}
    k get csv -n "$opns" -o custom-columns=NAME:.metadata.name,PHASE:.status.phase,REPLACES:.spec.replaces --no-headers 2>/dev/null | grep -i lsn-operator || true
    k get subscription -n "$opns" -o custom-columns=NAME:.metadata.name,CHANNEL:.spec.channel,SOURCE:.spec.source,CURRENT:.status.currentCSV --no-headers 2>/dev/null || true
    k get installplan -n "$opns" -o custom-columns=NAME:.metadata.name,CSV:.spec.clusterServiceVersionNames[*],APPROVAL:.spec.approval,PHASE:.status.phase --no-headers 2>/dev/null | sort || true
    k get catalogsource -A -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.spec.image}{"\n"}{end}' 2>/dev/null | grep -i lsn || true
    k get pods -n "$opns" -o custom-columns=NAME:.metadata.name,UID:.metadata.uid,RESTARTS:.status.containerStatuses[*].restartCount,PHASE:.status.phase --no-headers 2>/dev/null | grep -i lsn || true

    sec "platforms and Suites"
    k get suiteplatform,suite -A --no-headers 2>/dev/null || true
    sec "conditions"
    k get suiteplatform,suite -A -o jsonpath='{range .items[*]}{.kind}{"/"}{.metadata.namespace}{"/"}{.metadata.name}{": "}{range .status.conditions[*]}{.type}{"="}{.status}{" "}{end}{"\n"}{end}' 2>/dev/null || true
    sec "apps ready"
    k get suite -A -o jsonpath='{range .items[*]}{.metadata.namespace}{"/"}{.metadata.name}{" release="}{.spec.release}{"\n"}{range .status.apps[*]}{"  "}{.name}{" ready="}{.ready}{"\n"}{end}{end}' 2>/dev/null || true
    sec "keycloak pods"
    k get pods -A -o custom-columns=NS:.metadata.namespace,NAME:.metadata.name,UID:.metadata.uid,RESTARTS:.status.containerStatuses[0].restartCount --no-headers 2>/dev/null | grep -i keycloak || true
    sec "images of the deployments"
    local ns
    for ns in $namespaces; do
      k get deploy -n "$ns" -o jsonpath='{range .items[*]}{.metadata.namespace}{"/"}{.metadata.name}{" "}{range .spec.template.spec.containers[*]}{.image}{" "}{end}{"\n"}{end}' 2>/dev/null || true
    done
    sec "drive values"
    for ns in $namespaces; do
      k get drives.lasuite.startx.fr -n "$ns" -o json 2>/dev/null | redact_json "$ns" suiteValues || true
    done
    sec "suite apps.drive"
    for ns in $namespaces; do
      k get suite -n "$ns" -o json 2>/dev/null | redact_json "$ns" suite-drive || true
    done
    sec "allowed environment of the deployments"
    for ns in $namespaces; do
      k get deploy -n "$ns" -o json 2>/dev/null | env_json "$ns" || true
    done
    sec "pods"
    for ns in $namespaces; do
      k get pods -n "$ns" -o json 2>/dev/null | pods_json "$ns" || true
    done
  } > "$out" 2>&1
  chmod 600 -- "$out"
  echo "trace written: $out ($(wc -l < "$out") lines)"
}

sec() { printf '## %s\n' "$*"; }

# the only way to reach the cluster: get, describe and logs
k() {
  case "${1:-}" in
    get|describe|logs|version) ;;
    *) echo "${SELF}: refusing 'oc $*': read-only (get, describe, logs)" >&2; return 99 ;;
  esac
  case " $* " in *" secret "*|*" secrets "*) echo "${SELF}: refusing to read Secrets" >&2; return 99 ;; esac
  oc --kubeconfig "$KC" "$@"
}

# pods as tab separated lines: namespace, name, uid, restarts (all containers), phase
pods_json() {
  python3 -c '
import json, sys
ns = sys.argv[1]
d = json.load(sys.stdin)
for p in sorted(d.get("items", []), key=lambda p: p["metadata"]["name"]):
    st = p.get("status", {})
    r = sum(c.get("restartCount", 0) for c in st.get("containerStatuses", []) + st.get("initContainerStatuses", []))
    print("\t".join([ns, p["metadata"]["name"], p["metadata"]["uid"], str(r), st.get("phase", "?")]))
' "$1"
}

# JSON of Drive resources or Suites: print only the part we compare, with credential-looking keys redacted
redact_json() {
  python3 -c '
import json, re, sys
ns, what = sys.argv[1], sys.argv[2]
bad = re.compile(r"(?i)(pass|secret|token|key|credential|cert|auth)")
def clean(o):
    if isinstance(o, dict):
        return {k: ("<redacted>" if bad.search(k) and not isinstance(v, (dict, list)) else clean(v)) for k, v in o.items()}
    if isinstance(o, list):
        return [clean(v) for v in o]
    return o
try:
    d = json.load(sys.stdin)
except ValueError:
    sys.exit(0)
for i in d.get("items", []):
    if what == "suiteValues":
        print(ns + "/" + i["metadata"]["name"], json.dumps(clean(i.get("spec", {}).get("suiteValues")), sort_keys=True))
    else:
        print(ns + "/" + i["metadata"]["name"], json.dumps(clean(i.get("spec", {}).get("apps", {}).get("drive")), sort_keys=True))
' "$1" "$2"
}

# environment variables of the deployments: names always, values only for an allow-list of non-secret settings
env_json() {
  python3 -c '
import json, re, sys
ns = sys.argv[1]
allow = re.compile(r"^(SDK_[A-Z_]+|SECURE_REDIRECT_EXEMPT|MALWARE_DETECTION_BACKEND|MALWARE_DETECTION_RESCHEDULE_PROCESSING_ANALYSIS_DAYS)$")
bad = re.compile(r"(?i)(pass|secret|token|key|credential|cert|auth)")
try:
    d = json.load(sys.stdin)
except ValueError:
    sys.exit(0)
for dep in sorted(d.get("items", []), key=lambda x: x["metadata"]["name"]):
    for c in dep["spec"]["template"]["spec"]["containers"]:
        for e in sorted(c.get("env", []), key=lambda e: e["name"]):
            n = e["name"]
            if "value" in e and allow.match(n) and not bad.search(n):
                v = e["value"]
            elif "value" in e:
                v = "<set, not shown>"
            else:
                v = "<from a Secret or ConfigMap, not shown>"
            if allow.match(n):
                print(ns + "/" + dep["metadata"]["name"] + " " + n + "=" + v)
' "$1"
}

# wait until the operator has reconciled; prints a one-line summary for the header
wait_settled() {
  local settle=$1 deadline=$(( $(date +%s) + 900 )) opns csv phase since now since_s ok
  opns="$(k get subscription -A -o jsonpath='{range .items[?(@.spec.name=="lsn-operator")]}{.metadata.namespace}{"\n"}{end}' 2>/dev/null | head -1)"
  opns=${opns:-lasuite-operator}
  while :; do
    csv="$(k get subscription -n "$opns" -o jsonpath='{.items[0].status.currentCSV}' 2>/dev/null || true)"
    phase="$(k get csv "$csv" -n "$opns" -o jsonpath='{.status.phase}' 2>/dev/null || true)"
    since="$(k get csv "$csv" -n "$opns" -o jsonpath='{.status.lastTransitionTime}' 2>/dev/null || true)"
    now=$(date +%s)
    since_s=$(date -d "${since:-1970-01-01T00:00:00Z}" +%s 2>/dev/null || echo 0)
    ok=no
    if [ "$phase" = Succeeded ] && [ $(( now - since_s )) -ge "$settle" ] && suites_settled; then ok=yes; fi
    if [ "$ok" = yes ]; then echo "settled: CSV ${csv} Succeeded since ${since}, at least ${settle} s, every Suite Available and not Progressing"; return; fi
    if [ "$now" -ge "$deadline" ]; then echo "NOT SETTLED after 15 minutes (CSV ${csv:-?} ${phase:-?}); traced anyway"; return; fi
    sleep 10
  done
}

suites_settled() {
  local out
  out="$(k get suite -A -o jsonpath='{range .items[*]}{range .status.conditions[*]}{.type}{"="}{.status}{" "}{end}{"\n"}{end}' 2>/dev/null || true)"
  [ -n "$out" ] || return 1
  # every line must have Available=True and Progressing=False
  local line
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    case "$line" in *"Available=True"*) ;; *) return 1 ;; esac
    case "$line" in *"Progressing=False"*) ;; *) return 1 ;; esac
  done <<< "$out"
  return 0
}

# ---------------------------------------------------------------- main
case "${1:-}" in
  -h|--help) usage ;;
  compare) shift; compare "$@" ;;
  *) trace "$@" ;;
esac
