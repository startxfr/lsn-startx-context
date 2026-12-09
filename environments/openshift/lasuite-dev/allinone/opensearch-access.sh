#!/usr/bin/env bash
# The OpenSearch access of the all-in-one Messages, through pipes: nothing printed, written or kept. KUBECONFIG set for this shell only.
#   allinone-opensearch-password (lasuite-dev-messages): the password of the user `allinone-messages`, read by the OpenSearch operator
#   messages-opensearch          (lasuite-dev-allinone): the URL with that user, read by the application as OPENSEARCH_URL
#   opensearch-ca                (lasuite-dev-allinone): ONLY the ca.crt of the OpenSearch cluster (the CA key stays in lasuite-dev-messages)
# then the role, the user and the binding of opensearch-access.yaml. Run it once; it leaves existing Secrets alone.
set -euo pipefail
export KUBECONFIG=${KUBECONFIG:-$HOME/.kube/lsnsno.kubeconfig}
SRC=lasuite-dev-messages NS=lasuite-dev-allinone HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
if ! oc -n $SRC get secret allinone-opensearch-password >/dev/null 2>&1; then
  pw=$(openssl rand -hex 16 | tr -d '\n')
  oc -n $SRC create secret generic allinone-opensearch-password --from-file=password=<(printf %s "$pw")
  oc -n $NS create secret generic messages-opensearch --from-file=url=<(printf 'https://allinone-messages:%s@opensearch.%s.svc:9200' "$pw" "$SRC")
  unset pw
fi
if ! oc -n $NS get secret opensearch-ca >/dev/null 2>&1; then
  oc -n $SRC get secret opensearch-ca -o go-template='{{index .data "ca.crt"}}' | base64 -d \
    | oc -n $NS create secret generic opensearch-ca --from-file=ca.crt=/dev/stdin
fi
oc apply -f "$HERE/opensearch-access.yaml"
