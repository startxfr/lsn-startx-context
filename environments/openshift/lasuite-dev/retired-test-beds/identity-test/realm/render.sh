#!/usr/bin/env bash
# Renders and applies the lab realm of WP-0007 (Suite `lab` in the namespace lsn-docs-test: realm lsn-docs-test-lab).
#   ./render.sh secrets   create the random Secrets, once (never printed): lsn-kc-clients (in lsn-kc-test, read by the import
#                         through spec.placeholders) and docs-oidc (in lsn-docs-test, clientId and clientSecret of Docs, from the same value)
#   ./render.sh apply     render the template and apply it
#   ./render.sh print     render only (no secret in the output)
# KUBECONFIG set for this shell only.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KCNS=lsn-kc-test; APPNS=lsn-docs-test
SUITE_NS=$APPNS; SUITE_NAME=lab
REALM="$SUITE_NS-$SUITE_NAME"
DOCS_HOST=docs-test.apps.lsnsno.startx.fr; DRIVE_HOST=drive-test.apps.lsnsno.startx.fr; MESSAGES_HOST=messages-test.apps.lsnsno.startx.fr
rnd() { openssl rand -hex "${1:-24}" | tr -d '\n'; }
render() {
  sed -e "s/__NAME__/$REALM/g" -e "s/__REALM__/$REALM/g" -e "s/__DOCS_HOST__/$DOCS_HOST/g" \
      -e "s/__DRIVE_HOST__/$DRIVE_HOST/g" -e "s/__MESSAGES_HOST__/$MESSAGES_HOST/g" "$here/realm-template.yaml.tpl"
  cat "$here/lab-users.yaml.tpl"
  # the ProConnect broker is added by proconnect-idp.sh, only in public-sector mode
}
case "${1:-}" in
  secrets)
    if oc -n "$KCNS" get secret lsn-kc-clients >/dev/null 2>&1; then echo "lsn-kc-clients exists: left alone"; exit 0; fi
    docs=$(rnd)
    oc -n "$KCNS" create secret generic lsn-kc-clients --from-file=docs=<(printf %s "$docs") --from-file=drive=<(rnd) \
      --from-file=messages=<(rnd) --from-file=messages-sa=<(rnd) --from-file=lab-password=<(rnd 8)
    oc -n "$APPNS" create secret generic docs-oidc --from-literal=clientId=docs --from-file=clientSecret=<(printf %s "$docs")
    unset docs ;;
  print) render ;;
  apply) render | oc apply -f - ;;
  *) echo "usage: $0 secrets|print|apply" >&2; exit 2 ;;
esac
