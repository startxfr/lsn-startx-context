#!/usr/bin/env bash
# Create or delete the kind cluster and its local registry. Idempotent.
#
# Usage: cluster.sh up [--bare] | down | coredns
#   up --bare  cluster and registry only: no host ports 80/443 (no ingress). For tests that do not need HTTP access.
#   up         cluster with host ports 80/443 mapped, for the ingress.
#   down       delete the cluster and the registry container.
#   coredns    make *.<domain> resolve to the ingress controller inside the cluster.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need kind kubectl yq "$CTR"

node="${CLUSTER}-control-plane"
reg_in_cluster="${REG_NAME}:5000"

registry_up() {
  if [[ "$("$CTR" inspect -f '{{.State.Running}}' "$REG_NAME" 2>/dev/null || true)" == true ]]; then
    ok "registry $REG_NAME already running"
  else
    "$CTR" rm -f "$REG_NAME" >/dev/null 2>&1 || true
    info "starting registry $REG_NAME on localhost:$REG_PORT"
    "$CTR" run -d --restart=always -p "127.0.0.1:${REG_PORT}:5000" --network bridge --name "$REG_NAME" "$(v .registry.image)" >/dev/null
  fi
}

cluster_up() {
  local bare="$1" cfg
  if kind get clusters 2>/dev/null | grep -qx "$CLUSTER"; then
    if ! ((bare)) && ! "$CTR" port "$node" 30080/tcp >/dev/null 2>&1; then
      die "cluster '$CLUSTER' exists without host ports 80/443 (created with up-bare). Run: make down up"
    fi
    ok "cluster $CLUSTER already exists"
  else
    cfg="$(mktemp)"; trap 'rm -f "$cfg"' RETURN
    if ((bare)); then yq 'del(.nodes[0].extraPortMappings)' "$KIND_DIR/kind-config.yaml" > "$cfg"; else cp "$KIND_DIR/kind-config.yaml" "$cfg"; fi
    info "creating cluster $CLUSTER ($(v .cluster.nodeImage | sed 's/@.*//'))"
    # Rootless podman: kind needs the cpu, cpuset and io controllers in its own cgroup. A shell
    # started from a desktop app (app.slice) often only has memory and pids, even when the user
    # service delegates all of them, so create the cluster in a delegated transient scope.
    local run=()
    if [[ " $(cat "/sys/fs/cgroup$(cut -d: -f3 /proc/self/cgroup)/cgroup.controllers" 2>/dev/null) " != *" cpu "* ]] \
      && [[ "$("$CTR" info --format '{{.Host.Security.Rootless}}' 2>/dev/null)" == true ]]; then
      run=(systemd-run --user --scope --quiet -p Delegate=yes)
    fi
    "${run[@]}" kind create cluster --name "$CLUSTER" --image "$(v .cluster.nodeImage)" --config "$cfg" --wait 180s
  fi
  # A container gets 2048 pids from podman by default, and the node hosts every pod. An ingress-nginx reload (one
  # worker per CPU, each with a thread pool) then fails with pthread_create EAGAIN and the controller stays unready.
  "$CTR" update --pids-limit -1 "$node" >/dev/null 2>&1 || warn "could not lift the pids limit of $node"
  kubectl config use-context "$CONTEXT" >/dev/null
}

registry_wiring() {
  # containerd alias: localhost:<port> on a node reaches the registry container.
  local dir="/etc/containerd/certs.d/localhost:${REG_PORT}" n
  for n in $(kind get nodes --name "$CLUSTER"); do
    "$CTR" exec "$n" mkdir -p "$dir"
    printf '[host."http://%s"]\n' "$reg_in_cluster" | "$CTR" exec -i "$n" cp /dev/stdin "$dir/hosts.toml"
  done
  # The registry and the nodes must share a network. kind creates "kind"; with podman it may be absent.
  if [[ "$("$CTR" inspect -f '{{json .NetworkSettings.Networks.kind}}' "$REG_NAME")" == null ]]; then
    "$CTR" network connect kind "$REG_NAME"
  fi
  # https://github.com/kubernetes/enhancements/tree/master/keps/sig-cluster-lifecycle/generic/1755-communicating-a-local-registry
  kc apply -f - >/dev/null <<EOF
apiVersion: v1
kind: ConfigMap
metadata: {name: local-registry-hosting, namespace: kube-public}
data:
  localRegistryHosting.v1: |
    host: "localhost:${REG_PORT}"
    help: "https://kind.sigs.k8s.io/docs/user/local-registry/"
EOF
  ok "registry: host localhost:${REG_PORT}, in cluster ${reg_in_cluster} (plain HTTP)"
}

coredns() {
  local svc; svc="ingress-nginx-controller.$(v .ingressNginx.namespace).svc.cluster.local"
  local re="${DOMAIN//./\\.}"
  kc apply -f - >/dev/null <<EOF
apiVersion: v1
kind: ConfigMap
metadata: {name: coredns, namespace: kube-system}
data:
  Corefile: |
    .:53 {
        errors
        health {
          lameduck 5s
        }
        ready
        kubernetes cluster.local in-addr.arpa ip6.arpa {
          pods insecure
          fallthrough in-addr.arpa ip6.arpa
          ttl 30
        }
        prometheus :9153
        forward . /etc/resolv.conf {
          max_concurrent 1000
        }
        rewrite stop {
          name regex (.*)\\.${re} ${svc} answer auto
        }
        cache 30
        loop
        reload
        loadbalance
    }
EOF
  kc -n kube-system rollout restart deployment/coredns >/dev/null
  kc -n kube-system rollout status deployment/coredns --timeout=120s >/dev/null
  ok "CoreDNS: *.${DOMAIN} resolves to the ingress controller inside the cluster"
}

case "${1:-}" in
  up)
    bare=0; [[ "${2:-}" == "--bare" ]] && bare=1
    registry_up
    cluster_up "$bare"
    registry_wiring
    ;;
  down)
    if kind get clusters 2>/dev/null | grep -qx "$CLUSTER"; then kind delete cluster --name "$CLUSTER"; else info "no cluster $CLUSTER"; fi
    "$CTR" rm -f "$REG_NAME" >/dev/null 2>&1 && info "registry $REG_NAME removed" || true
    ;;
  coredns) coredns ;;
  *) sed -n '2,8p' "$0"; exit 2 ;;
esac
