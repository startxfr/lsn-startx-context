#!/usr/bin/env bash
# Local TLS for *.127.0.0.1.nip.io with mkcert, and the secrets/configmaps that use it.
#
# Usage: tls.sh certs | cluster
#   certs    create the mkcert wildcard certificate in .tls/ (git-ignored). Needs `mkcert -install` once.
#   cluster  create, in the cluster, the ingress default certificate Secret and the certifi ConfigMap
#            (Python CA bundle + the mkcert root CA) that the Docs, Drive and Messages backends mount.
# Generated keys never leave this machine and are never committed.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

ns_ingress="$(v .ingressNginx.namespace)"; ns_docs="$(v .docs.namespace)"; ns_drive="$(v .drive.namespace)"; ns_messages="$(v .messages.namespace)"

certs() {
  need mkcert
  mkdir -p "$TLS_DIR"; chmod 700 "$TLS_DIR"
  if [[ -s "$TLS_DIR/tls.crt" && -s "$TLS_DIR/tls.key" ]]; then ok "certificate already in $TLS_DIR"; return; fi
  [[ -f "$(mkcert -CAROOT)/rootCA.pem" ]] || die "no mkcert root CA: run 'mkcert -install' once (it adds the CA to your system and browser trust stores)"
  mkcert -cert-file "$TLS_DIR/tls.crt" -key-file "$TLS_DIR/tls.key" "$DOMAIN" "*.$DOMAIN"
  chmod 600 "$TLS_DIR/tls.key"
  ok "certificate for $DOMAIN and *.$DOMAIN in $TLS_DIR"
}

cluster() {
  need kubectl curl mkcert
  [[ -s "$TLS_DIR/tls.crt" ]] || die "no certificate: run 'make tls' first"
  kc create namespace "$ns_ingress" --dry-run=client -o yaml | kc apply -f - >/dev/null
  kc -n "$ns_ingress" create secret tls mkcert --cert "$TLS_DIR/tls.crt" --key "$TLS_DIR/tls.key" --dry-run=client -o yaml | kc apply -f - >/dev/null
  ok "Secret $ns_ingress/mkcert (ingress default certificate)"

  local bundle ns; bundle="$(mktemp)"; trap 'rm -f "$bundle"' RETURN
  curl -fsSL "https://raw.githubusercontent.com/certifi/python-certifi/$(v .certifi.tag)/certifi/cacert.pem" -o "$bundle"
  cat "$(mkcert -CAROOT)/rootCA.pem" >> "$bundle"
  for ns in "$ns_docs" "$ns_drive" "$ns_messages"; do
    kc create namespace "$ns" --dry-run=client -o yaml | kc apply -f - >/dev/null
    kc -n "$ns" create configmap certifi --from-file=cacert.pem="$bundle" --dry-run=client -o yaml | kc apply -f - >/dev/null
    ok "ConfigMap $ns/certifi (certifi $(v .certifi.tag) + mkcert root CA)"
  done
}

case "${1:-}" in
  certs) certs ;;
  cluster) cluster ;;
  *) sed -n '2,8p' "$0"; exit 2 ;;
esac
