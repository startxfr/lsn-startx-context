#!/usr/bin/env bash
# Read-only view of the upgrade test Suite (v0.10 gate, V3 to V5): versions, the gate, the backup, the archiving, the apps and the pods.
# Usage: 30-observe.sh [--watch [SECONDS]]    (--watch repeats every SECONDS, default 10, until Ctrl-C)
# Only `oc get`. Never reads a Secret. The kubeconfig is ~/.kube/lsnsno.kubeconfig; $KUBECONFIG is ignored.
set -euo pipefail
ns=lasuite-dev-upgrade; suite=upgrade
export KUBECONFIG=$HOME/.kube/lsnsno.kubeconfig
once() {
  date -u +"== %Y-%m-%dT%H:%M:%SZ"
  oc -n "$ns" get suite "$suite" -o jsonpath='spec.version={.spec.version}  status.version={.status.version}{"\n"}{range .status.conditions[*]}  {.type}={.status} ({.reason}) {.message}{"\n"}{end}' 2>&1 | cut -c1-230
  echo "-- status.upgrade, apps"
  oc -n "$ns" get suite "$suite" -o jsonpath='{.status.upgrade}{"\n"}{range .status.apps[*]}  {.name} release={.release} ready={.ready}{"\n"}{end}' 2>&1 | cut -c1-230
  echo "-- backups (CloudNativePG)"
  oc -n "$ns" get backups.postgresql.cnpg.io --no-headers 2>&1 | head -5
  echo "-- object store, cluster archiving"
  oc -n "$ns" get objectstores.barmancloud.cnpg.io --no-headers 2>&1 | head -3
  oc -n "$ns" get clusters.postgresql.cnpg.io -o jsonpath='{range .items[*]}{.metadata.name}{": "}{range .status.conditions[?(@.type=="ContinuousArchiving")]}ContinuousArchiving={.status} ({.reason}){end}{"\n"}{end}' 2>&1 | head -3
  echo "-- Docs, pods"
  oc -n "$ns" get docs docs -o jsonpath='release={.spec.version}  {range .status.conditions[?(@.type=="Available")]}Available={.status}{end}{"\n"}' 2>&1 | head -2
  oc -n "$ns" get pods --no-headers 2>&1 | awk '{print $1, $2, $3, $4, $5}' | head -25
}
if [ "${1:-}" = --watch ]; then while :; do once; sleep "${2:-10}"; done; else once; fi
