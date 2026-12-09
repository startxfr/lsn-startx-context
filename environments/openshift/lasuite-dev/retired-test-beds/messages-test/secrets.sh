#!/usr/bin/env bash
# Random Secrets of the Messages test namespace (WP-0006), through pipes: nothing printed, written or kept. KUBECONFIG set for this shell only.
#   messages-secrets    (lsn-messages-test): DJANGO_SECRET_KEY, MDA_API_SECRET, SALT_KEY
#   opensearch-admin    (lsn-messages-test): username and password of the OpenSearch admin (read by the operator)
#   messages-opensearch (lsn-messages-test): the URL with the same credentials, read by the application as OPENSEARCH_URL
#   messages-oidc       (lsn-messages-test): clientId and clientSecret of the client `messages` of the RHBK lab realm; the client secret is RESET in Keycloak to the
#                        same value by oidc-client-secret.yaml (Secret messages-client-secret in lsn-kc-test), so that nobody reads a Secret
# The S3 credentials (Secret lasuite-s3) are NOT created here: they come from the user's local files, see README.md.
set -euo pipefail
NS=lsn-messages-test; KCNS=lsn-kc-test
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
if ! oc -n $NS get secret messages-oidc >/dev/null 2>&1; then
  v=$(rnd)
  oc -n $KCNS create secret generic messages-client-secret --from-file=clientSecret=<(printf %s "$v")
  oc -n $NS create secret generic messages-oidc --from-literal=clientId=messages --from-file=clientSecret=<(printf %s "$v")
  unset v
fi
