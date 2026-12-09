#!/usr/bin/env bash
# Random Secrets of the all-in-one namespace, through pipes: nothing printed, written or kept. KUBECONFIG set for this shell only.
#   drive-secrets    (lasuite-dev-allinone): django-secret-key, server-to-server-token
#   messages-secrets (lasuite-dev-allinone): DJANGO_SECRET_KEY, MDA_API_SECRET, SALT_KEY
# Not created here: lasuite-s3 (../../s3/create-s3-set.sh aio), the OpenSearch access (opensearch-access.sh), and the Secrets the Suite writes
# (allinone-<app>-oidc, -database, -cache, -durable-cache, -object-storage).
set -euo pipefail
export KUBECONFIG=${KUBECONFIG:-$HOME/.kube/lsnsno.kubeconfig}
NS=lasuite-dev-allinone
rnd() { openssl rand -hex "${1:-24}" | tr -d '\n'; }
if ! oc -n $NS get secret drive-secrets >/dev/null 2>&1; then
  oc -n $NS create secret generic drive-secrets --from-file=django-secret-key=<(rnd 32) --from-file=server-to-server-token=<(rnd 16)
fi
if ! oc -n $NS get secret messages-secrets >/dev/null 2>&1; then
  oc -n $NS create secret generic messages-secrets --from-file=DJANGO_SECRET_KEY=<(rnd 32) --from-file=MDA_API_SECRET=<(rnd 16) --from-file=SALT_KEY=<(rnd 32)
fi
