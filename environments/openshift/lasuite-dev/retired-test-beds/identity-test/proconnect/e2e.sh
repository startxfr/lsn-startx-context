#!/usr/bin/env bash
# Brokered login against the FAKE upstream, driven with curl as a browser would (WP-0007 step 5). Single shot: it creates the fake realm with
# random passwords held only in this shell. KUBECONFIG set for this shell only. Nothing secret is printed.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KCNS=lsn-kc-test
R=https://kc-test.apps.lsnsno.startx.fr/realms/lsn-docs-test-lab
APP=docs-test.apps.lsnsno.startx.fr
jar=$(mktemp); trap 'rm -f "$jar"' EXIT
rnd() { openssl rand -hex "${1:-24}" | tr -d '\n'; }

setup() {
  # start clean: the passwords of a previous run are unknown (Secrets are never read back)
  oc -n $KCNS delete keycloakrealmimport/fake-proconnect secret/lsn-kc-fake-pc job/proconnect-idp job/fake-delete --ignore-not-found >/dev/null
  oc apply -f "$here/80-fake-delete.yaml" >/dev/null; oc -n $KCNS wait job/fake-delete --for=condition=Complete --timeout=120s
  PW=$(rnd 12)
  oc -n $KCNS create secret generic lsn-kc-fake-pc --from-file=client-secret=<(rnd) --from-file=agent-password=<(printf %s "$PW")
  oc apply -f "$here/fake-realm.yaml" >/dev/null
  oc -n $KCNS wait keycloakrealmimport/fake-proconnect --for=condition=Done --timeout=180s
  oc apply -f "$here/70-idp-job.yaml" >/dev/null
  oc -n $KCNS wait job/proconnect-idp --for=condition=Complete --timeout=180s
}
# one HTTP hop, no redirect followed; prints the Location, keeps cookies
hop() { curl -sSk -b "$jar" -c "$jar" -o /tmp/e2e.body -D /tmp/e2e.head "$@"; head -1 /tmp/e2e.head | tr -d '\r' >&2; grep -i '^location:' /tmp/e2e.head | head -1 | cut -d' ' -f2- | tr -d "\r\n" || true; }
login_as() { # $1 user ; follows the browser flow up to the application or a page of Keycloak that stops it
  local user=$1 url n
  state=$(rnd 16); nonce=$(rnd 16)
  url=$(hop "$R/protocol/openid-connect/auth?client_id=docs&redirect_uri=https://$APP/api/v1.0/callback/&response_type=code&scope=openid%20email%20profile&kc_idp_hint=proconnect&state=$state&nonce=$nonce")
  url=$(hop "$url")                       # the broker endpoint of the Suite realm, redirecting to the upstream
  echo "AUTHORIZE REQUEST SENT TO THE UPSTREAM:" >&2
  python3 - "$url" >&2 <<'PY'
import sys, urllib.parse as u
q = u.urlparse(sys.argv[1]); p = u.parse_qs(q.query)
print("  path:", q.path)
print("  parameter names:", ", ".join(p))
for k, v in p.items(): print(f"  {k}: " + (v[0] if k in ("scope", "response_type", "claims", "code_challenge_method", "prompt", "ui_locales", "acr_values") else f"(len {len(v[0])})"))
PY
  AUTHZ_URL=$url
  for n in 1 2 3 4; do                     # upstream: authorize, then the redirects to its login page (200)
    next=$(hop "$url"); [ -z "$next" ] && break; url=$next
  done
  action=$(python3 - <<'PY'
import re, html
b = open("/tmp/e2e.body").read()
m = re.search(r'<form[^>]*id="kc-form-login"[^>]*action="([^"]+)"', b) or re.search(r'action="([^"]+)"[^>]*id="kc-form-login"', b)
print(html.unescape(m.group(1)) if m else "")
PY
)
  [ -n "$action" ] || { echo "no login form" >&2; return 1; }
  url=$(hop --data-urlencode "username=$user" --data-urlencode "password=$PW" "$action")
  for n in 1 2 3 4 5 6; do
    case "$url" in https://$APP/*) echo "REACHED THE APPLICATION: ${url%%\?*}" >&2; return 0;; "") break;; esac
    url=$(hop "$url")
  done
  echo "STOPPED ON A PAGE OF KEYCLOAK:" >&2
  python3 - >&2 <<'PY'
import re, html
b = open("/tmp/e2e.body").read()
for a in re.findall(r'(?:kc-feedback-text|alert-error)[^>]*>\s*([^<]{3,200})', b): print("  message:", html.unescape(a.strip()))
t = re.search(r'<title>(.*?)</title>', b, re.S); h = re.search(r'id="kc-page-title"[^>]*>(.*?)<', b, re.S)
print("  title:", (html.unescape((t.group(1) if t else "").strip())), "| heading:", html.unescape((h.group(1) if h else "").strip()))
for s in ("already exists", "Add to existing account", "idp-confirm-link", "Review", "Update Account Information"):
    if s.lower() in b.lower(): print("  page mentions:", s)
PY
}
logout_probe() { # RP-initiated logout from the application client, then the redirect to the upstream logout endpoint
  local url
  hop "$R/protocol/openid-connect/logout?client_id=docs&post_logout_redirect_uri=https://$APP/" >/dev/null
  python3 - <<'PY' > /tmp/e2e.form
import re, html, urllib.parse as u
b = open("/tmp/e2e.body").read()
m = re.search(r'<form[^>]*action="([^"]+)"', b)
if m:
    print(html.unescape(m.group(1)))
    for n, v in re.findall(r'<input[^>]*type="hidden"[^>]*name="([^"]+)"[^>]*value="([^"]*)"', b): print(n + "=" + html.unescape(v))
PY
  [ -s /tmp/e2e.form ] || { echo "  (no form on the logout page; body:)" >&2; sed -e 's/<[^>]*>/ /g' /tmp/e2e.body | tr -s ' \n' ' ' | cut -c1-400 >&2; echo >&2; grep -io '<form[^>]*>' /tmp/e2e.body | head -3 >&2; grep -io 'location[^;]\{0,120\}' /tmp/e2e.body | head -3 >&2; }
  if [ -s /tmp/e2e.form ]; then   # confirmation page of a logout without id_token_hint: confirm it
    action=$(head -1 /tmp/e2e.form); case "$action" in /*) action="https://kc-test.apps.lsnsno.startx.fr$action";; esac; args=(); while read -r l; do args+=(--data-urlencode "$l"); done < <(tail -n +2 /tmp/e2e.form)
    url=$(hop "${args[@]}" --data-urlencode confirmLogout=1 "$action")
  else url=$(grep -i '^location:' /tmp/e2e.head | cut -d' ' -f2- | tr -d '\r\n' || true); fi
  python3 - "$url" <<'PY'
import sys, urllib.parse as u
if not sys.argv[1]:
    import re
    print("  no redirect; last status:", open("/tmp/e2e.head").readline().strip(), "| body title:", (re.search(r"<title>(.*?)</title>", open("/tmp/e2e.body").read(), re.S) or [0, ""])[1].strip()[:80]); sys.exit()
q = u.urlparse(sys.argv[1]); p = u.parse_qs(q.query)
print("  to:", q.netloc + q.path); print("  parameter names:", ", ".join(p))
for k in ("post_logout_redirect_uri", "client_id"): 
    if k in p: print(f"  {k}: {p[k][0]}")
for k in ("state", "id_token_hint"):
    if k in p: print(f"  {k}: (len {len(p[k][0])})")
PY
}
case "${1:-}" in
  run)
    setup
    echo "=== agent1: a new user, through the broker"; : > "$jar"; login_as agent1
    echo "=== logout of agent1: what Keycloak sends to the upstream"; logout_probe
    echo "=== agent2: same email as the existing local user docs1 (detect existing user)"; : > "$jar"; login_as agent2 ;;
  probe)  # only the first two hops (no login): the authorize request that Keycloak would send upstream, with an extra query appended to the application's request
    state=$(rnd 16); nonce=$(rnd 16)
    url=$(hop "$R/protocol/openid-connect/auth?client_id=docs&redirect_uri=https://$APP/api/v1.0/callback/&response_type=code&scope=openid%20email%20profile&kc_idp_hint=proconnect&state=$state&nonce=$nonce${2:-}")
    url=$(hop "$url")
    python3 - "$url" <<'PY'
import sys, urllib.parse as u
p = u.parse_qs(u.urlparse(sys.argv[1]).query)
print("parameter names:", ", ".join(p))
for k in ("claims", "acr_values", "nonce", "prompt", "ui_locales"):
    if k in p: print(f"  {k}: " + (p[k][0] if k in ("claims", "acr_values") else f"(len {len(p[k][0])})"))
PY
    ;;
  *) echo "usage: $0 run | probe [extra query]" >&2; exit 2 ;;
esac
