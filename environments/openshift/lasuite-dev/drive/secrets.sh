#!/usr/bin/env bash
# Random Secrets of the Drive namespace of the dev platform (ADR-0021), through pipes: nothing printed, written or kept. KUBECONFIG set for this shell only.
#   drive-secrets (lasuite-dev-drive): django-secret-key, server-to-server-token
# Not created here: drive-oidc (made by ../keycloak/realms.sh), lasuite-s3 (copied by the user), and the Secrets the Suite writes (drive-drive-database, -cache, -durable-cache, -object-storage).
set -euo pipefail
NS=lasuite-dev-drive
rnd() { openssl rand -hex "${1:-24}" | tr -d '\n'; }
if ! oc -n $NS get secret drive-secrets >/dev/null 2>&1; then
  oc -n $NS create secret generic drive-secrets --from-file=django-secret-key=<(rnd 32) --from-file=server-to-server-token=<(rnd 16)
fi
