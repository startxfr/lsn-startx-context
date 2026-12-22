#!/usr/bin/env bash
# The lab users of one Suite realm on a Keycloak managed by lsn-operator: a realm admin (the client role realm-admin of that realm, nothing in
# the master realm) and one test user. Idempotent: run it again to check, or after a failure.
#
# Why this way: since v0.11 the operator disables the initial admin of the master realm as soon as its own client works (lsn-operator
# ADR-0025 D3, docs/user-guide/identity.md), and the Keycloak command `bootstrap-admin` needs every Keycloak node stopped. The client of the
# operator (the Secret <keycloak>-operator-client) is the service account that created the realms of the Suites, so Keycloak lets it
# administer those realms, and only those. This script logs in with it, inside the Keycloak pod, over HTTPS.
#
# A PERSON runs it, never an agent: it uses an admin credential of Keycloak (user decision of 2026-12-22).
#
# Usage: realm-users.sh demo|allinone [--dry-run]          (for the demo: make demo-users)
#   demo      KUBECONFIG must be set to the cluster of the demo; namespace lasuite-demo (PLATFORM_NS), Keycloak demo-keycloak, realm demo,
#             users admin and demo (demo@example.com); passwords in ~/.config/lsn/secrets/lsn-demo.env: DEMO_ADMIN_PASSWORD, DEMO_USER_PASSWORD
#   allinone  the lab: KUBECONFIG is always ~/.kube/lsnsno.kubeconfig; namespace lasuite-dev, Keycloak dev-keycloak, realm allinone,
#             users admin and docs1 (docs1@example.com); passwords in ~/.config/lsn/secrets/lsn-allinone.env: ALLINONE_ADMIN_PASSWORD, ALLINONE_USER_PASSWORD
#   --dry-run    read only: the checks and the plan; no password is generated, nothing is changed
#   CONFIRM=yes  do not ask for confirmation (the plan is still printed)
# Passwords: generated on first use (32 hex digits) into the file above (directory mode 700, file mode 600), kept on later runs. They are never
# printed and never on a command line: they reach the pod on its standard input, with the secret of the client of the operator.
# It does, in that realm only: create the two users when missing (enabled, e-mail verified, with names, so Keycloak asks for nothing at the
# first sign-in), set both passwords (not temporary), give the admin the role realm-admin of the client realm-management, then read back that
# the admin has it and the test user has no role of realm-management. It never changes an existing user otherwise, never touches the master
# realm, another realm, a client or a Secret, and keeps nothing in the pod (its working directory is deleted on exit).
# The admin signs in to https://auth-<demo|dev>.<domain>/admin/<realm>/console/.
set -Eeuo pipefail
trap 'echo "FAILED (exit $?) at line $LINENO: $BASH_COMMAND" >&2' ERR

SET=${1:-}; [ $# -gt 0 ] && shift || true
DRY=no
for a in "$@"; do case $a in --dry-run) DRY=yes ;; -h|--help) sed -n '2,32p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;; *) echo "unknown option: $a" >&2; exit 2 ;; esac; done
LAB_SERVER=https://api.lsnsno.startx.fr:6443
ADMIN=admin; ADMIN_EMAIL=admin@example.com; ADMIN_FIRST=Realm; ADMIN_LAST=Admin
case $SET in
  demo)     NS=${PLATFORM_NS:-lasuite-demo}; KC=demo-keycloak; REALM=demo; TUSER=demo; TEMAIL=demo@example.com; TFIRST=Demo; TLAST=User
            FILE=$HOME/.config/lsn/secrets/lsn-demo.env; AKEY=DEMO_ADMIN_PASSWORD; UKEY=DEMO_USER_PASSWORD ;;
  allinone) export KUBECONFIG=$HOME/.kube/lsnsno.kubeconfig   # the lab: an exported KUBECONFIG (another cluster) is ignored
            NS=lasuite-dev; KC=dev-keycloak; REALM=allinone; TUSER=docs1; TEMAIL=docs1@example.com; TFIRST=Docs; TLAST=One
            FILE=$HOME/.config/lsn/secrets/lsn-allinone.env; AKEY=ALLINONE_ADMIN_PASSWORD; UKEY=ALLINONE_USER_PASSWORD ;;
  *) echo "usage: $0 demo|allinone [--dry-run]" >&2; exit 2 ;;
esac
POD=$KC-0; SERVER=https://$KC-serving.$NS.svc:8443   # the serving certificate of OpenShift names this Service

say()  { printf '\033[1m== %s\033[0m\n' "$*"; }
ok()   { printf '   ok: %s\n' "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
command -v oc >/dev/null 2>&1 || die "missing command: oc"
command -v openssl >/dev/null 2>&1 || die "missing command: openssl"

# The cluster: KUBECONFIG set explicitly, never the personal ~/.kube/config (it holds other clusters), nor a list that includes it.
[ -n "${KUBECONFIG:-}" ] || die "set KUBECONFIG to the cluster of the demo (the script never picks a default kubeconfig)"
personal=$(readlink -f "$HOME/.kube/config" 2>/dev/null || echo "$HOME/.kube/config")
IFS=: read -ra kcs <<<"$KUBECONFIG"
for p in "${kcs[@]}"; do [ "$(readlink -f "$p" 2>/dev/null || echo "$p")" != "$personal" ] || die "KUBECONFIG is, or includes, ~/.kube/config: set it to the kubeconfig of the cluster only"; done
server=$(oc whoami --show-server 2>/dev/null) || die "the cluster of KUBECONFIG does not answer: run oc login --kubeconfig <that file>, then run again"
who=$(oc whoami 2>/dev/null) || die "not logged in to $server: run oc login --kubeconfig <that file>, then run again"
if [ "$SET" = allinone ] && [ "$server" != "$LAB_SERVER" ]; then die "the set allinone is the lab, but ~/.kube/lsnsno.kubeconfig points at $server"; fi

say "Plan: the users of the realm $REALM"
echo "   Cluster : $server as $who    Keycloak: $POD in $NS ($SERVER)"
echo "   1. the user $ADMIN ($ADMIN_EMAIL), with the role realm-admin of the realm $REALM only; password $AKEY in $FILE"
echo "   2. the user $TUSER ($TEMAIL), no admin role; password $UKEY in $FILE"
echo "   Logs in with the client of the operator (the Secret $KC-operator-client, never printed)."

say "Checks (read only)"
[ "$(oc -n "$NS" get pod "$POD" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)" = True ] || die "the pod $POD in $NS is not Ready"
ok "$POD is Ready"
[ "$(oc auth can-i create pods/exec -n "$NS")" = yes ] || die "you cannot exec into the pods of $NS"
keys=$(oc -n "$NS" get secret "$KC-operator-client" -o go-template='{{range $k, $v := .data}}{{$k}} {{end}}' 2>/dev/null) || die "cannot read the Secret $KC-operator-client in $NS"
case " $keys" in *" clientId "*) ;; *) die "the Secret $KC-operator-client has no key clientId";; esac
case " $keys" in *" clientSecret "*) ;; *) die "the Secret $KC-operator-client has no key clientSecret";; esac
ok "the Secret $KC-operator-client has clientId and clientSecret"

# The passwords: 32 hex digits, made on first use, kept after. A value of another shape is refused (it is put in JSON as it is).
getv() { local line; line=$(grep -m1 "^$1=" "$FILE" 2>/dev/null) || return 0; printf '%s' "${line#*=}"; }
check_shape() { [[ $2 =~ ^[A-Za-z0-9]{12,}$ ]] || die "$1 in $FILE is not 12 or more letters and digits: fix or remove that line"; }
if [ "$DRY" = yes ]; then
  for k in "$AKEY" "$UKEY"; do
    if grep -q "^$k=" "$FILE" 2>/dev/null; then ok "[dry-run] $k is in $FILE (its value is not read in a dry run)"; else ok "[dry-run] $k would be generated into $FILE"; fi
  done
  say "Done (dry run): nothing was changed"; exit 0
fi

if [ "${CONFIRM:-}" != yes ]; then printf "Type 'yes' to continue: " >&2; read -r answer; [ "$answer" = yes ] || die "not confirmed"; fi

say "1. The passwords"
mkdir -p "$(dirname "$FILE")"; chmod 700 "$(dirname "$FILE")"
[ -e "$FILE" ] || ( umask 077; : > "$FILE" )
chmod 600 "$FILE"
for k in "$AKEY" "$UKEY"; do
  v=$(getv "$k")
  if [ -z "$v" ]; then ( umask 077; printf '%s=%s\n' "$k" "$(openssl rand -hex 16)" >> "$FILE" ); ok "$k generated into $FILE"; else ok "$k kept from $FILE"; fi
done
APW=$(getv "$AKEY"); UPW=$(getv "$UKEY")
check_shape "$AKEY" "$APW"; check_shape "$UKEY" "$UPW"

say "2. The users, in the Keycloak pod"
CID=$(oc -n "$NS" get secret "$KC-operator-client" -o jsonpath='{.data.clientId}' | base64 -d)
[[ $CID =~ ^[A-Za-z0-9._-]+$ ]] || die "the clientId of $KC-operator-client has an unexpected shape"
CSEC=$(oc -n "$NS" get secret "$KC-operator-client" -o jsonpath='{.data.clientSecret}' | base64 -d)
[ -n "$CSEC" ] || die "the clientSecret of $KC-operator-client is empty"

# Runs in the pod. Arguments: no secret. Standard input: the client secret, then the admin password, then the test user password.
INNER=$(cat <<'EOS'
set -euo pipefail
server=$1 cid=$2 realm=$3 admin=$4 aemail=$5 afirst=$6 alast=$7 tuser=$8 temail=$9 tfirst=${10} tlast=${11}
IFS= read -r KC_CLI_CLIENT_SECRET; IFS= read -r apw; IFS= read -r upw
export KC_CLI_CLIENT_SECRET
umask 077; work=$(mktemp -d); trap 'rm -rf "$work"' EXIT; export HOME=$work
K=/opt/keycloak/bin/kcadm.sh
# the trust: the service CA of OpenShift (it signs the serving certificate); the bundle may hold more than one CA, keytool takes one per file
KC_CLI_TRUSTSTORE_PASSWORD=$(head -c 24 /dev/urandom | base64 | tr -d '/+='); export KC_CLI_TRUSTSTORE_PASSWORD
n=0
while IFS= read -r line; do
  case $line in *"BEGIN CERTIFICATE"*) n=$((n + 1)) ;; esac
  if [ "$n" -gt 0 ]; then printf '%s\n' "$line" >> "$work/ca$n.pem"; fi
done < /var/run/secrets/kubernetes.io/serviceaccount/service-ca.crt
[ "$n" -gt 0 ] || { echo "no CA in service-ca.crt" >&2; exit 1; }
for i in $(seq 1 "$n"); do
  keytool -importcert -noprompt -alias "service-ca-$i" -file "$work/ca$i.pem" -keystore "$work/trust.p12" -storetype PKCS12 \
    -storepass:env KC_CLI_TRUSTSTORE_PASSWORD >/dev/null
done
$K config truststore "$work/trust.p12" >/dev/null
$K config credentials --server "$server" --realm master --client "$cid" >/dev/null
unset KC_CLI_CLIENT_SECRET
echo "   ok: logged in to $server with the client of the operator"
got=$($K get "realms/$realm" --fields realm --format csv --noquotes)
[ "$got" = "$realm" ] || { echo "the realm $realm is not there (or the client of the operator cannot read it)" >&2; exit 1; }

uid() { $K get users -r "$realm" -q "username=$1" -q exact=true --fields id --format csv --noquotes; }
ensure() { # username email first last password
  local id
  id=$(uid "$1")
  if [ -z "$id" ]; then
    printf '{"username":"%s","email":"%s","firstName":"%s","lastName":"%s","enabled":true,"emailVerified":true}' "$1" "$2" "$3" "$4" \
      | $K create users -r "$realm" -f - >/dev/null
    id=$(uid "$1")
    [ -n "$id" ] || { echo "the user $1 is not found after its creation" >&2; exit 1; }
    echo "   ok: the user $1 created in the realm $realm"
  else
    echo "   ok: the user $1 is already in the realm $realm (left as it is, but its password)"
  fi
  printf '{"type":"password","value":"%s","temporary":false}' "$5" | $K update "users/$id/reset-password" -r "$realm" -f - -n
  echo "   ok: the password of $1 is set (not temporary)"
}
ensure "$admin" "$aemail" "$afirst" "$alast" "$apw"
ensure "$tuser" "$temail" "$tfirst" "$tlast" "$upw"
$K add-roles -r "$realm" --uusername "$admin" --cclientid realm-management --rolename realm-admin
# read back, from the JSON of kcadm (no pipe into grep -q: with pipefail an early exit of grep can fail the reader)
roles() { $K get-roles -r "$realm" --uusername "$1" --cclientid realm-management --effective; }
r=$(roles "$admin")
grep -qE '"name" *: *"realm-admin"' <<<"$r" || { echo "read back: $admin does not have realm-admin" >&2; exit 1; }
echo "   ok: read back: $admin has realm-admin of the realm $realm"
r=$(roles "$tuser")
if grep -qE '"name" *:' <<<"$r"; then echo "read back: $tuser has roles of realm-management" >&2; exit 1; fi
echo "   ok: read back: $tuser has no role of realm-management"
EOS
)

if ! printf '%s\n%s\n%s\n' "$CSEC" "$APW" "$UPW" | oc -n "$NS" exec -i "$POD" -c keycloak -- bash -c "$INNER" realm-users \
     "$SERVER" "$CID" "$REALM" "$ADMIN" "$ADMIN_EMAIL" "$ADMIN_FIRST" "$ADMIN_LAST" "$TUSER" "$TEMAIL" "$TFIRST" "$TLAST"; then
  die "the users of the realm $REALM are NOT done (the step above says why). Nothing is left in the pod; run this again once fixed"
fi
unset CSEC APW UPW

say "Done"
kchost=$(oc -n "$NS" get keycloak "$KC" -o jsonpath='{.spec.hostname.hostname}' 2>/dev/null) || kchost=""
[ -n "$kchost" ] || kchost="<the host of $KC>"
echo "   Console of the realm: https://$kchost/admin/$REALM/console/   user $ADMIN   password: $AKEY in $FILE"
echo "   Test user          : $TUSER ($TEMAIL)   password: $UKEY in $FILE"
