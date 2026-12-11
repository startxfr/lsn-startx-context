#!/usr/bin/env bash
# Read-only check of the v0.9 gate items S1 (scanner availability) and S2 (scheduled re-scans).
# Run it before the suite release move (a baseline) and again after it, then compare the two outputs.
# It only runs `oc get`: no resource is changed, and no secret is printed (names, counts, UIDs and replicas only).
#
# Usage: v0.9-precheck.sh [--kubeconfig PATH] [--namespaces "NS1 NS2"]
#   default kubeconfig: ~/.kube/lsnsno.kubeconfig (the SNO lab); another lab cluster with --kubeconfig
#   the personal ~/.kube/config is refused, whatever the flag or KUBECONFIG says
#   default namespaces: lasuite-dev-allinone lasuite-demo-suite
set -u

PERSONAL_KUBECONFIG="$(readlink -f "$HOME/.kube/config" 2>/dev/null || echo "$HOME/.kube/config")"
KUBECONFIG_PATH="$HOME/.kube/lsnsno.kubeconfig"
NAMESPACES="lasuite-dev-allinone lasuite-demo-suite"
while [ $# -gt 0 ]; do
  case "$1" in
    --kubeconfig) KUBECONFIG_PATH="$2"; shift 2 ;;
    --namespaces) NAMESPACES="$2"; shift 2 ;;
    -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

# Refuse the personal kubeconfig. The default above is explicit, so oc never falls back to ~/.kube/config.
RESOLVED_PATH="$(readlink -f "$KUBECONFIG_PATH" 2>/dev/null || echo "$KUBECONFIG_PATH")"
if [ "$RESOLVED_PATH" = "$PERSONAL_KUBECONFIG" ]; then
  echo "refused: $KUBECONFIG_PATH is the personal kubeconfig (~/.kube/config); give a lab kubeconfig with --kubeconfig" >&2
  exit 2
fi
export KUBECONFIG="$KUBECONFIG_PATH"

# section TITLE COMMAND...: prints the output of the command, or "(none)" when it is empty
section() {
  local title="$1"; shift
  local out
  out="$("$@" 2>&1)"
  echo "-- $title"
  if [ -z "$out" ]; then
    echo "   (none)"
  else
    printf '%s\n' "$out" | sed 's/^/   /'
  fi
}

echo "== date (UTC): $(date -u '+%Y-%m-%dT%H:%MZ')"
echo "== kubeconfig: $KUBECONFIG_PATH"

echo "== cluster (S1: no scanner PDB is expected on a single-replica control plane)"
echo "control plane topology: $(oc get infrastructure cluster -o jsonpath='{.status.controlPlaneTopology}' 2>&1)"
section "nodes" bash -c "oc get nodes --no-headers 2>&1 | awk '{print \$1, \$2}'"
section "lsn-operator CSV (name, phase; copied in every namespace, shown once)" bash -c "oc get csv -A --no-headers 2>&1 | grep -i 'lsn-operator' | awk '{print \$2, \$NF}' | sort -u"

for ns in $NAMESPACES; do
  echo
  echo "== namespace $ns"
  section "Suite (name, spec.version)" bash -c "oc -n $ns get suite -o jsonpath='{range .items[*]}{.metadata.name}{\" \"}{.spec.version}{\"\n\"}{end}' 2>&1"

  echo "-- S1 scanner Deployments (name, UID: unchanged across the move for ClamAV, replicas)"
  section "filescanner Deployments" bash -c "oc -n $ns get deploy --no-headers -o custom-columns=NAME:.metadata.name,UID:.metadata.uid,SPEC:.spec.replicas,READY:.status.readyReplicas 2>&1 | grep -i filescanner"

  section "S1 PodDisruptionBudgets of the scanner (none expected on the SNO: single-replica control plane)" bash -c "oc -n $ns get pdb --no-headers 2>&1 | grep -i filescanner"
  section "other PDBs, already there before the move (apps and database, not S1): name, minAvailable, maxUnavailable" bash -c "oc -n $ns get pdb --no-headers 2>&1 | grep -vi filescanner | awk '{print \$1, \$2, \$3}'"
  section "S1 PVCs of the scanner (none expected with clamav persistence off)" bash -c "oc -n $ns get pvc --no-headers 2>&1 | grep -i clamav"

  echo "-- S2 scheduled re-scans (expected in v0.9: a re-scan CronJob for Docs and one for Drive)"
  section "S2 re-scan CronJobs (name, schedule)" bash -c "oc -n $ns get cronjob --no-headers 2>&1 | grep -i rescan | awk '{print \$1, \$2}'"
  section "all CronJobs (name, schedule)" bash -c "oc -n $ns get cronjob --no-headers 2>&1 | awk '{print \$1, \$2}'"
done

echo
echo "== read-only: nothing above was changed. Compare the baseline with the run after the move."
