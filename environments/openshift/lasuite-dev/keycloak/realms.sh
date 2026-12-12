#!/usr/bin/env bash
# The three realms of the Keycloak of the SuitePlatform `dev` (namespace lasuite-dev), one per app, and the OIDC Secrets the Suites read.
#   ./realms.sh secrets   create the random Secrets once, never printed: lsn-kc-clients (lasuite-dev, read by the realm import through spec.placeholders)
#                         and <app>-oidc in each app namespace (clientId, clientSecret = the same value, issuer, internalIssuer)
#   ./realms.sh apply     render the three realms from realm/realm-template.yaml.tpl and apply them
#   ./realms.sh print     render only (no secret in the output)
# Realm names are the app names (docs, drive, messages): lsn-operator declares this Keycloak external, with realmManagement None, so the realms are ours.
# The template is the one of WP-0007 (the operator will encode the same content through the Admin API). KUBECONFIG set for this shell only.
set -euo pipefail
export KUBECONFIG=$HOME/.kube/lsnsno.kubeconfig   # lab only (dev platform): an exported KUBECONFIG (another cluster in the same shell) is ignored
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KCNS=lasuite-dev
PUBLIC=https://auth-dev.apps.lsnsno.startx.fr
INTERNAL=http://keycloak-service.$KCNS.svc:8080       # RHBK serves plain HTTP on its Service: the pods call it there, the browser uses the public name
APPS=(docs drive messages)
rnd() { openssl rand -hex "${1:-24}" | tr -d '\n'; }
render() {   # render <app>
  local app=$1
  sed -e "s/__NAME__/realm-$app/g" -e "s/__REALM__/$app/g" -e "s/lsn-kc-test/$KCNS/g" \
      -e "s/__DOCS_HOST__/docs-dev.apps.lsnsno.startx.fr/g" -e "s/__DRIVE_HOST__/drive-dev.apps.lsnsno.startx.fr/g" -e "s/__MESSAGES_HOST__/messages-dev.apps.lsnsno.startx.fr/g" \
      "$here/realm/realm-template.yaml.tpl"
  cat "$here/realm/lab-users.yaml.tpl"
}
filter() {   # keep the clients and the service account user of one app
  local app=$1 keep
  if [[ $app == messages ]]; then keep='.clientId == "messages" or .clientId == "serviceaccount-messages"'; else keep=".clientId == \"$app\""; fi
  yq e 'explode(.)' - | yq e "del(.spec.realm.clients[] | select(($keep) | not))" - | { if [[ $app == messages ]]; then cat; else yq e 'del(.spec.realm.users[] | select(.username | test("^service-account-")))' -; fi; }
}
case "${1:-}" in
  secrets)
    if oc -n "$KCNS" get secret lsn-kc-clients >/dev/null 2>&1; then echo "lsn-kc-clients exists: left alone"; exit 0; fi
    docs=$(rnd); drive=$(rnd); messages=$(rnd)
    oc -n "$KCNS" create secret generic lsn-kc-clients --from-file=docs=<(printf %s "$docs") --from-file=drive=<(printf %s "$drive") \
      --from-file=messages=<(printf %s "$messages") --from-file=messages-sa=<(rnd) --from-file=lab-password=<(rnd 8)
    for app in "${APPS[@]}"; do
      v=${!app}
      oc -n "lasuite-dev-$app" create secret generic "$app-oidc" --from-literal=clientId="$app" --from-file=clientSecret=<(printf %s "$v") \
        --from-literal=issuer="$PUBLIC/realms/$app" --from-literal=internalIssuer="$INTERNAL/realms/$app"
    done
    unset docs drive messages v ;;
  print) for app in "${APPS[@]}"; do echo "---"; render "$app" | filter "$app"; done ;;
  apply) for app in "${APPS[@]}"; do render "$app" | filter "$app" | oc apply -f -; done ;;
  *) echo "usage: $0 secrets|print|apply" >&2; exit 2 ;;
esac
