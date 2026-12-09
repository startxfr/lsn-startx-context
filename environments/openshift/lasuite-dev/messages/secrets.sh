#!/usr/bin/env bash
# Random Secrets of the Messages namespace of the dev platform (ADR-0021), through pipes: nothing printed, written or kept. KUBECONFIG set for this shell only.
#   messages-secrets    (lasuite-dev-messages): DJANGO_SECRET_KEY, MDA_API_SECRET, SALT_KEY
#   opensearch-admin    (lasuite-dev-messages): username and password of the OpenSearch admin (read by the operator)
#   messages-opensearch (lasuite-dev-messages): the URL with the same credentials, read by the application as OPENSEARCH_URL
# Not created here: messages-oidc (made by ../keycloak/realms.sh, with the client secret the Keycloak realm holds) and lasuite-s3 (copied by the user, README.md).
set -euo pipefail
NS=lasuite-dev-messages
rnd() { openssl rand -hex "${1:-24}" | tr -d '\n'; }
if ! oc -n $NS get secret messages-secrets >/dev/null 2>&1; then
  oc -n $NS create secret generic messages-secrets --from-file=DJANGO_SECRET_KEY=<(rnd 32) --from-file=MDA_API_SECRET=<(rnd 16) --from-file=SALT_KEY=<(rnd 32)
fi
if ! oc -n $NS get secret opensearch-admin >/dev/null 2>&1; then
  pw=$(rnd 16)
  oc -n $NS create secret generic opensearch-admin --from-literal=username=admin --from-file=password=<(printf %s "$pw")
  oc -n $NS create secret generic messages-opensearch --from-file=url=<(printf 'https://admin:%s@opensearch.%s.svc:9200' "$pw" "$NS")
  unset pw
fi
