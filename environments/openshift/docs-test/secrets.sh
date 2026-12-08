#!/usr/bin/env bash
# Create the Secrets of the Docs test namespace with random values (WP-0004). TEST ONLY.
# Nothing is printed, written to a file or kept in the shell history: values go from openssl to
# `oc create` through a pipe. A Secret that already exists is left alone (delete it to rotate).
# Run with KUBECONFIG set for this command only, e.g. KUBECONFIG=~/.kube/lsnsno.kubeconfig ./secrets.sh
# Read the two test users' password (to log in) with:
#   oc -n lsn-docs-test get secret keycloak-users -o jsonpath='{.data.password}' | base64 -d
set -euo pipefail
NS=lsn-docs-test
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
rnd() { openssl rand -hex "${1:-16}"; }
have() { oc -n "$NS" get secret "$1" >/dev/null 2>&1; }

have minio-root || oc -n "$NS" create secret generic minio-root --from-literal=user=minio --from-file=password=<(rnd 16 | tr -d '\n')
have keycloak-admin || oc -n "$NS" create secret generic keycloak-admin --from-literal=user=admin --from-file=password=<(rnd 16 | tr -d '\n')
if ! have keycloak-realm || ! have docs-secrets || ! have keycloak-users; then
  cs="$(rnd 24)"; up="$(rnd 8)"
  sed -e "s/__CLIENT_SECRET__/$cs/" -e "s/__USER_PASSWORD__/$up/g" "$here/realm.json.tpl" |
    oc -n "$NS" create secret generic keycloak-realm --from-file=realm.json=/dev/stdin --dry-run=client -o yaml | oc -n "$NS" apply -f - >/dev/null
  printf '%s' "$cs" | oc -n "$NS" create secret generic docs-secrets \
    --from-file=oidc-client-secret=/dev/stdin \
    --from-file=django-secret-key=<(rnd 32 | tr -d '\n') \
    --from-file=y-provider-api-key=<(rnd 16 | tr -d '\n') \
    --from-file=server-to-server-token=<(rnd 16 | tr -d '\n') \
    --dry-run=client -o yaml | oc -n "$NS" apply -f - >/dev/null
  printf '%s' "$up" | oc -n "$NS" create secret generic keycloak-users --from-file=password=/dev/stdin --dry-run=client -o yaml | oc -n "$NS" apply -f - >/dev/null
fi
oc -n "$NS" get secret minio-root keycloak-admin keycloak-realm keycloak-users docs-secrets -o name
