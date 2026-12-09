#!/usr/bin/env bash
# Steps 3 of WP-0007, by hand, to validate what lsn-operator ADR-0014 says the operator will do for `cnpgClusterRef`.
# Needs KUBECONFIG set for this shell only. Nothing is printed that is a password.
set -euo pipefail
PGNS=lsn-kc-pg; KCNS=lsn-kc-test; CLUSTER=shared-pg; ROLE=keycloak-m2; DB=keycloak-m2
rnd() { openssl rand -hex 16 | tr -d '\n'; }
mksecret() { # name namespace username [label]
  local n=$1 ns=$2 u=$3; oc -n "$ns" get secret "$n" >/dev/null 2>&1 && return 0
  oc -n "$ns" create secret generic "$n" --type=kubernetes.io/basic-auth --from-literal=username="$u" --from-file=password=<(rnd)
}
case "${1:-}" in
  prepare)  # the existing cluster and its owner's role
    oc apply -f "$(dirname "$0")/30-cnpg-mode2-existing.yaml" >/dev/null
    mksecret other-app-pw "$PGNS" other-app
    oc -n "$PGNS" wait cluster/$CLUSTER --for=condition=Ready --timeout=300s ;;
  role)     # password Secret in the cluster namespace and its copy for Keycloak, from ONE generated value (never read back),
            # then the JSON Patch guarded by resourceVersion
    if ! oc -n "$PGNS" get secret "$ROLE-pw" >/dev/null 2>&1; then
      pw=$(rnd)
      oc -n "$PGNS" create secret generic "$ROLE-pw" --type=kubernetes.io/basic-auth --from-literal=username="$ROLE" --from-file=password=<(printf %s "$pw")
      oc -n "$KCNS" create secret generic keycloak-db-m2 --from-literal=username="$ROLE" --from-literal=host="$CLUSTER-rw.$PGNS.svc" \
        --from-literal=database="$DB" --from-file=password=<(printf %s "$pw")
      unset pw
    fi
    rv=$(oc -n "$PGNS" get cluster "$CLUSTER" -o jsonpath='{.metadata.resourceVersion}')
    patch=$(printf '[{"op":"test","path":"/metadata/resourceVersion","value":"%s"},{"op":"add","path":"/spec/managed/roles/-","value":{"name":"%s","ensure":"present","login":true,"passwordSecret":{"name":"%s-pw"}}}]' "$rv" "$ROLE" "$ROLE")
    oc -n "$PGNS" patch cluster "$CLUSTER" --type json -p "$patch" ;;
  stale)    # the same patch with a stale resourceVersion: must be refused
    patch=$(printf '[{"op":"test","path":"/metadata/resourceVersion","value":"1"},{"op":"add","path":"/spec/managed/roles/-","value":{"name":"stale","ensure":"present","login":true}}]')
    oc -n "$PGNS" patch cluster "$CLUSTER" --type json -p "$patch" ;;
  database) # a CNPG Database owned by the role
    oc apply -f - <<YAML
apiVersion: postgresql.cnpg.io/v1
kind: Database
metadata: {name: $DB, namespace: $PGNS}
spec:
  cluster: {name: $CLUSTER}
  name: $DB
  owner: $ROLE
  databaseReclaimPolicy: retain
YAML
    ;;
  *) echo "usage: $0 prepare|role|stale|database" >&2; exit 2 ;;
esac
