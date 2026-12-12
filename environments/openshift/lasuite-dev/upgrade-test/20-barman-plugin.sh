#!/usr/bin/env bash
# The Barman Cloud plugin v0.16.0 of CloudNativePG on the SNO, pinned, with its undo (v0.10 gate, prerequisite of V5: ../v0.10-gate.md).
#
# Why a script and not a manifest: the upstream manifest names the namespace `cnpg-system`, and on the SNO the CloudNativePG operator (certified build, OLM,
# Subscription in openshift-operators) is in `openshift-operators`; the plugin must run in the namespace of the CloudNativePG operator. The script downloads the
# upstream manifest, refuses it unless its SHA-256 is the one that lsn-operator tests against (test/e2e/backup_test.go), then changes ONLY:
#   1. every `namespace: cnpg-system` (12 lines) to the namespace of the operator;
#   2. the image of the plugin and the one of its sidecar (carried as base64 in a Secret of the manifest) to their digests, as the e2e does;
#   3. it sets the log level of the plugin to `info` (upstream: `debug`), and drops `runAsUser: 10001` and `runAsGroup: 10001` of the plugin container: the restricted-v2 SCC of OpenShift refuses a fixed UID outside the range of the
#      namespace, and the SCC then assigns one (`runAsNonRoot`, read-only root, no capability and the seccomp profile stay). If the pod is still refused, the fallback is
#      `oc adm policy add-scc-to-user nonroot-v2 -z plugin-barman-cloud -n <namespace>` (a user write; to review with lsn-security first).
# Each change is counted: the script stops if the manifest does not have exactly the expected number of occurrences. Nothing else is touched.
#
# Usage: 20-barman-plugin.sh render | check | apply --yes | undo --yes
#   render     download, verify, transform; write ~/.local/state/lsn-gate/barman-plugin-v0.16.0.yaml and print what changed. No cluster access.
#   check      read-only: cert-manager, the CloudNativePG operator, the plugin and its CRD, the object stores.
#   apply      (a cluster write, the user's) render, then `oc apply --server-side`, retried up to 3 minutes while the cert-manager webhook starts, then wait for the Deployment.
#   undo       (a cluster write, the user's) delete exactly the objects of the rendered manifest. REFUSES while any ObjectStore exists: deleting the CRD deletes them.
# Environment: PLUGIN_NAMESPACE [openshift-operators], OUT_DIR [~/.local/state/lsn-gate]. The kubeconfig is ~/.kube/lsnsno.kubeconfig; $KUBECONFIG is ignored and
# ~/.kube/config is never used. Never run by Claude: apply and undo are user actions.
set -euo pipefail

URL=https://github.com/cloudnative-pg/plugin-barman-cloud/releases/download/v0.16.0/manifest.yaml
SHA256=aee614683892dd4b44ff9f7afaca55254f1c28de17abbaa0552bf2e1228f7155
export PLUGIN_NAMESPACE=${PLUGIN_NAMESPACE:-openshift-operators}
OUT_DIR=${OUT_DIR:-$HOME/.local/state/lsn-gate}
OUT=$OUT_DIR/barman-plugin-v0.16.0.yaml
KUBECONFIG_FILE=$HOME/.kube/lsnsno.kubeconfig

cmd=${1:-}; yes=false; [ "${2:-}" = --yes ] && yes=true
case $cmd in render|check|apply|undo) ;; -h|--help|"") sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; *) echo "unknown command: $cmd (see --help)" >&2; exit 2 ;; esac

k() { KUBECONFIG=$KUBECONFIG_FILE oc "$@"; }

render() {
  local tmp; tmp=$(mktemp -d); trap 'rm -rf "$tmp"' RETURN
  mkdir -p "$OUT_DIR"
  curl -fsSL -o "$tmp/upstream.yaml" "$URL"
  [ "$(sha256sum "$tmp/upstream.yaml" | cut -d' ' -f1)" = "$SHA256" ] || { echo "REFUSED: the upstream manifest is not the one pinned ($SHA256)" >&2; return 1; }
  python3 -I - "$tmp/upstream.yaml" "$OUT" <<'PY'
import base64, sys
src, out = sys.argv[1], sys.argv[2]
import os
ns = os.environ["PLUGIN_NAMESPACE"]
m = open(src).read()
def replace(m, old, new, count, what):
    n = m.count(old)
    if n != count:
        sys.exit(f"REFUSED: {what}: expected {count} occurrence(s) of {old!r}, found {n}")
    return m.replace(old, new)
m = replace(m, "namespace: cnpg-system", f"namespace: {ns}", 12, "namespace")
image = "ghcr.io/cloudnative-pg/plugin-barman-cloud:v0.16.0"
digest = "sha256:6404a416718bd7aad943c67a25a7bb20d0558b43edfeab0bf167f013ca435882"
m = replace(m, image, image.split(":")[0] + "@" + digest, 1, "plugin image")
sidecar = "ghcr.io/cloudnative-pg/plugin-barman-cloud-sidecar:v0.16.0"
sidecar_digest = "sha256:c669259e20ed1e11fad821f735c396c19d929985aa05b9544b13ecc8b5a386d0"
old = base64.b64encode(sidecar.encode()).decode()
wrapped = old[:70] + "\n    " + old[70:]
new = base64.b64encode((sidecar.split(":")[0] + "@" + sidecar_digest).encode()).decode()
m = replace(m, wrapped, new, 1, "sidecar image of the plugin Secret")
m = replace(m, "- --log-level=debug", "- --log-level=info", 1, "log level")
m = replace(m, "          runAsGroup: 10001\n", "", 1, "runAsGroup")
m = replace(m, "          runAsUser: 10001\n", "", 1, "runAsUser")
open(out, "w").write(m)
PY
  echo "rendered: $OUT"
  echo "  upstream SHA-256 verified: $SHA256"
  echo "  namespace: cnpg-system -> $PLUGIN_NAMESPACE (12 lines); images by digest (plugin and sidecar); log level info, runAsUser and runAsGroup 10001 dropped"
  python3 -I -c "import sys,yaml; d=[x for x in yaml.safe_load_all(open(sys.argv[1])) if x]; print('  objects:', len(d)); [print('   ', x['kind'], x['metadata']['name']) for x in d]" "$OUT"
}

case $cmd in
  render) render ;;
  check)
    echo "== operator and plugin namespace: $PLUGIN_NAMESPACE"
    k -n "$PLUGIN_NAMESPACE" get deploy 2>/dev/null | grep -Ei "^NAME|cnpg|cloudnative|postgresql-operator|barman" || echo "(no CloudNativePG or plugin Deployment listed)"
    echo "== cert-manager"
    k get crd certificates.cert-manager.io issuers.cert-manager.io 2>&1 | head -4
    k get deploy -A 2>/dev/null | grep -E "cert-manager" | head -5 || true
    echo "== plugin CRD and object stores (any namespace)"
    k get crd objectstores.barmancloud.cnpg.io 2>&1 | head -2
    k get objectstores.barmancloud.cnpg.io -A 2>&1 | head -5
    echo "== plugin Service (label cnpg.io/pluginName)"
    k -n "$PLUGIN_NAMESPACE" get svc -l cnpg.io/pluginName 2>&1 | head -3
    ;;
  apply)
    $yes || { echo "this writes to the cluster: run '$0 apply --yes' yourself, after reading the README" >&2; exit 2; }
    render
    echo "== applying to the SNO ($(k whoami 2>&1) on $(k whoami --show-server 2>&1))"
    end=$(( $(date +%s) + 180 ))
    until k apply --server-side -f "$OUT"; do
      [ "$(date +%s)" -lt "$end" ] || { echo "apply still failing after 3 minutes" >&2; exit 1; }
      echo "retrying in 10 s (the cert-manager webhook may not answer yet)"; sleep 10
    done
    k -n "$PLUGIN_NAMESPACE" rollout status deployment/barman-cloud --timeout=5m
    ;;
  undo)
    $yes || { echo "this writes to the cluster: run '$0 undo --yes' yourself" >&2; exit 2; }
    # Fail closed: delete the CRD only when it is absent for sure (NotFound), or present with no ObjectStore, never on another error (API down, token, RBAC).
    if crd=$(k get crd objectstores.barmancloud.cnpg.io -o name 2>&1); then
      # stderr apart: with no ObjectStore the command exits 0 and says "No resources found" on stderr, which is not a store
      errf=$(mktemp); trap 'rm -f "$errf"' EXIT
      if ! stores=$(k get objectstores.barmancloud.cnpg.io -A -o name 2>"$errf"); then
        echo "REFUSED: cannot list the ObjectStores ($(cat "$errf"))" >&2; exit 1
      fi
      [ -z "$stores" ] || { echo "REFUSED: ObjectStore(s) exist; deleting the plugin deletes its CRD and them. Remove the backup settings of the Suites first:" >&2; echo "$stores" >&2; exit 1; }
    else
      case $crd in
        *NotFound*|*"not found"*) echo "the ObjectStore CRD is absent: nothing to protect" ;;
        *) echo "REFUSED: cannot read the ObjectStore CRD ($crd)" >&2; exit 1 ;;
      esac
    fi
    [ -f "$OUT" ] || render
    k delete -f "$OUT" --ignore-not-found --timeout=5m
    if k get crd objectstores.barmancloud.cnpg.io -o name >/dev/null 2>&1; then echo "WARNING: the ObjectStore CRD is still there" >&2; exit 1; else echo "the plugin is removed (the ObjectStore CRD is gone)"; fi
    ;;
esac
