#!/usr/bin/env bash
# Random Secrets of the Drive test namespace (WP-0005), through pipes: nothing printed, written or kept. KUBECONFIG set for this shell only.
#   drive-secrets (lsn-drive-test): django-secret-key, server-to-server-token, superuser-password
#   drive-oidc    (lsn-drive-test): clientId and clientSecret of the client `drive` of the RHBK lab realm; the client secret is RESET in Keycloak to the same
#                 value by oidc-client-secret.yaml (Secret drive-client-secret in lsn-kc-test), so that nobody reads a Secret
# The S3 credentials (Secret lasuite-s3) are NOT created here: they come from the user's local files, see README.md.
set -euo pipefail
NS=lsn-drive-test; KCNS=lsn-kc-test
rnd() { openssl rand -hex "${1:-24}" | tr -d '\n'; }
if ! oc -n $NS get secret drive-secrets >/dev/null 2>&1; then
  oc -n $NS create secret generic drive-secrets --from-file=django-secret-key=<(rnd 32) --from-file=server-to-server-token=<(rnd 16) --from-file=superuser-password=<(rnd 12)
fi
if ! oc -n $NS get secret drive-oidc >/dev/null 2>&1; then
  v=$(rnd)
  oc -n $KCNS create secret generic drive-client-secret --from-file=clientSecret=<(printf %s "$v")
  oc -n $NS create secret generic drive-oidc --from-literal=clientId=drive --from-file=clientSecret=<(printf %s "$v")
  unset v
fi
