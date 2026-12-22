#!/usr/bin/env bash
# The lab users of one Suite realm on a Keycloak managed by lsn-operator: an admin of the users of that realm and one test user.
# Idempotent: run it again to check, or after a failure.
#
# Why this way: since v0.11 the operator disables the initial admin of the master realm as soon as its own client works (lsn-operator
# ADR-0025 D3, docs/user-guide/identity.md), and the Keycloak command `bootstrap-admin` needs every Keycloak node stopped. The client of the
# operator (the Secret <keycloak>-operator-client) is the service account that created the realms of the Suites, so Keycloak lets it
# administer those realms, and only those; it cannot grant realm-admin (only an admin of the master realm can).
#
# A PERSON runs it, at a terminal, never an agent: it uses an admin credential of Keycloak (user decision of 2026-12-22). Outside --dry-run it
# refuses to run without a terminal, has no CONFIRM switch, and asks you to type the name of the realm.
#
# Usage: realm-users.sh demo|allinone [--dry-run]          (for the demo: make demo-users)
#   demo      KUBECONFIG must be set to the cluster of the demo; namespace lasuite-demo (PLATFORM_NS) of the SuitePlatform demo, Keycloak
#             demo-keycloak, realm demo of the Suite lasuite-demo-suite/demo (SUITE_NS); users admin and demo (demo@<mail domain>);
#             passwords in ~/.config/lsn/secrets/lsn-demo.env: DEMO_ADMIN_PASSWORD, DEMO_USER_PASSWORD
#   allinone  the lab: KUBECONFIG is always ~/.kube/lsnsno.kubeconfig; namespace lasuite-dev of the SuitePlatform dev, Keycloak dev-keycloak,
#             realm allinone of the Suite lasuite-dev-allinone/allinone; users admin and docs1 (docs1@<mail domain>);
#             passwords in ~/.config/lsn/secrets/lsn-allinone.env: ALLINONE_ADMIN_PASSWORD, ALLINONE_USER_PASSWORD
#   --dry-run    read only: the checks and the plan; no password is read or generated, nothing is changed
# The e-mail of the test user is in the mail domain of the Suite (spec.apps.messages.technicalDomain, read on the cluster): with the autojoin
# of messages-autojoin.sh, Messages gives it its mailbox at its first sign-in. An existing user made by this script gets that e-mail too.
# Production does not autojoin its technical domain (Messages sends system mail as noreply@ of it and takes its bounces): it gives the users a mail
# domain of their own. The lab and the demo use the technical domain, with the fixed users demo and docs1 only.
# The roles of admin (user decision of 2026-12-22, least privilege): manage-users, view-users, query-users, query-groups and view-realm of the
# client realm-management of that realm. It manages the users and groups and sees the settings; the clients, the identity providers and the
# settings of the realm stay with the operator. These are the roles of the Messages identity sync (serviceaccount-messages), so a holder of
# manage-users who resets the password of admin gains nothing new.
# Passwords: 32 hex digits, generated on first use into the file above (directory mode 700, file mode 600), kept on later runs (24 to 64 hex
# digits are accepted: older demo.sh runs made 24). They are never printed and never on a command line: they reach the pod on its standard
# input, with the secret of the client of the operator.
# In that realm only, it: checks that the realm belongs to the expected Suite; creates each missing user DISABLED, tagged
# lsn.startx.fr/made-by=realm-users.sh, with names and a verified e-mail (Keycloak asks for nothing at the first sign-in); refuses an existing
# user without that tag, or with a federation link, a federated identity or a credential other than a password; maps the roles of admin and
# reads back the exact effective list (so no realm-admin, no impersonation); reads back that the test user has no role of realm-management;
# only then sets each password (not temporary), enables the user and logs out its sessions. It never touches the master realm, another realm,
# a client or a Secret, and keeps nothing in the pod (its working directory, with the kcadm config, is deleted on exit).
# Residual (lsn-security, 2026-12-22): the tag stops accidents, not a holder of manage-users in that realm (the Messages identity sync
# can make a tagged `admin` itself). Under the chosen role list this gains it nothing it does not already have.
# The admin signs in to https://<the host of the Keycloak>/admin/<realm>/console/.
set -Eeuo pipefail
set +x
trap 'echo "FAILED (exit $?) at line $LINENO" >&2' ERR

usage() { sed -n '2,/^set -Eeuo/p' "${BASH_SOURCE[0]}" | sed '$d; s/^# \{0,1\}//'; }
case ${1:-} in -h|--help) usage; exit 0 ;; esac
SET=${1:-}; [ $# -gt 0 ] && shift || true
DRY=no
for a in "$@"; do case $a in --dry-run) DRY=yes ;; -h|--help) usage; exit 0 ;; *) echo "unknown option: $a" >&2; exit 2 ;; esac; done
LAB_SERVER=https://api.lsnsno.startx.fr:6443
ADMIN=admin; ADMIN_EMAIL=admin@example.com; ADMIN_FIRST=Realm; ADMIN_LAST=Admin
ADMIN_ROLES="manage-users query-groups query-users view-realm view-users"   # sorted (C locale): the read-back compares the exact effective list
case $SET in
  demo)     NS=${PLATFORM_NS:-lasuite-demo}; PLATFORM=demo; KC=demo-keycloak; REALM=demo; OWNER=${SUITE_NS:-lasuite-demo-suite}/demo
            TUSER=demo; TFIRST=Demo; TLAST=User
            FILE=$HOME/.config/lsn/secrets/lsn-demo.env; AKEY=DEMO_ADMIN_PASSWORD; UKEY=DEMO_USER_PASSWORD ;;
  allinone) export KUBECONFIG=$HOME/.kube/lsnsno.kubeconfig   # the lab: an exported KUBECONFIG (another cluster) is ignored
            NS=lasuite-dev; PLATFORM=dev; KC=dev-keycloak; REALM=allinone; OWNER=lasuite-dev-allinone/allinone
            TUSER=docs1; TFIRST=Docs; TLAST=One
            FILE=$HOME/.config/lsn/secrets/lsn-allinone.env; AKEY=ALLINONE_ADMIN_PASSWORD; UKEY=ALLINONE_USER_PASSWORD ;;
  *) echo "usage: $0 demo|allinone [--dry-run]" >&2; exit 2 ;;
esac
POD=$KC-0; SERVER=https://$KC-serving.$NS.svc:8443   # the serving certificate of OpenShift names this Service

say()  { printf '\033[1m== %s\033[0m\n' "$*"; }
ok()   { printf '   ok: %s\n' "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
command -v oc >/dev/null 2>&1 || die "missing command: oc"
command -v openssl >/dev/null 2>&1 || die "missing command: openssl"

# A person at a terminal, outside a dry run.
if [ "$DRY" = no ] && { [ ! -t 0 ] || [ ! -t 1 ]; }; then
  die "run it yourself at a terminal (it uses an admin credential of Keycloak; agents and pipelines never run it). --dry-run works anywhere"
fi

# The cluster: KUBECONFIG set explicitly, never the personal ~/.kube/config (it holds other clusters), nor a list that includes it; the
# context is read once and pinned on every call.
[ -n "${KUBECONFIG:-}" ] || die "set KUBECONFIG to the cluster of the demo (the script never picks a default kubeconfig)"
personal=$(readlink -f "$HOME/.kube/config" 2>/dev/null || echo "$HOME/.kube/config")
IFS=: read -ra kcs <<<"$KUBECONFIG"
for p in "${kcs[@]}"; do [ "$(readlink -f "$p" 2>/dev/null || echo "$p")" != "$personal" ] || die "KUBECONFIG is, or includes, ~/.kube/config: set it to the kubeconfig of the cluster only"; done
CTX=$(oc config current-context) || die "no current context in KUBECONFIG"
occ() { oc --context "$CTX" "$@"; }
server=$(occ whoami --show-server) || die "the cluster of KUBECONFIG does not answer: run oc login --kubeconfig <that file>, then run again"
who=$(occ whoami) || die "not logged in to $server: run oc login --kubeconfig <that file>, then run again"
if [ "$SET" = allinone ] && [ "$server" != "$LAB_SERVER" ]; then die "the set allinone is the lab, but ~/.kube/lsnsno.kubeconfig points at $server"; fi

# the e-mail of the test user: its local part at the mail domain of Messages in the Suite
mdom=$(occ -n "${OWNER%/*}" get suite "${OWNER#*/}" -o jsonpath='{.spec.apps.messages.technicalDomain}') || die "cannot read the Suite $OWNER"
[[ $mdom =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$ ]] || die "the Suite $OWNER has no usable technicalDomain for Messages ('$mdom')"
TEMAIL=$TUSER@$mdom

say "Plan: the users of the realm $REALM"
echo "   Cluster : $server as $who (context pinned)    Keycloak: $POD in $NS ($SERVER)    realm of the Suite $OWNER"
echo "   1. the user $ADMIN ($ADMIN_EMAIL), with the roles $ADMIN_ROLES of realm-management in the realm $REALM only; password $AKEY in $FILE"
echo "   2. the user $TUSER ($TEMAIL), no role of realm-management; password $UKEY in $FILE"
echo "   Logs in with the client of the operator (the Secret $KC-operator-client, never printed)."

say "Checks (read only)"
pns=$(occ get suiteplatform "$PLATFORM" -o jsonpath='{.spec.namespace}') || die "cannot read the SuitePlatform $PLATFORM"
[ "$pns" = "$NS" ] || die "the SuitePlatform $PLATFORM runs in '$pns', not in $NS"
ok "the SuitePlatform $PLATFORM runs in $NS"
[ "$(occ -n "$NS" get pod "$POD" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')" = True ] || die "the pod $POD in $NS is not Ready"
ok "$POD is Ready"
[ "$(occ auth can-i create pods/exec -n "$NS")" = yes ] || die "you cannot exec into the pods of $NS"
keys=$(occ -n "$NS" get secret "$KC-operator-client" -o go-template='{{range $k, $v := .data}}{{$k}} {{end}}') || die "cannot read the Secret $KC-operator-client in $NS"
case " $keys" in *" clientId "*) ;; *) die "the Secret $KC-operator-client has no key clientId";; esac
case " $keys" in *" clientSecret "*) ;; *) die "the Secret $KC-operator-client has no key clientSecret";; esac
ok "the Secret $KC-operator-client has clientId and clientSecret"

# The passwords: hex digits, made on first use, kept after. A value of another shape, or an empty one, is refused.
count() { # how many lines set the key; a missing file counts 0, an unreadable one stops
  [ -e "$FILE" ] || { echo 0; return 0; }
  local c rc=0; c=$(grep -c "^$1=" "$FILE") || rc=$?
  case $rc in 0|1) echo "$c" ;; *) die "cannot read $FILE" ;; esac; }
getv() { local line; line=$(grep -m1 "^$1=" "$FILE") || die "cannot read $1 from $FILE"; printf '%s' "${line#*=}"; }
check_shape() { [[ $2 =~ ^[0-9a-f]{24,64}$ ]] || die "$1 in $FILE is not 24 to 64 hex digits (empty, or changed by hand): fix or remove that line"; }
if [ "$DRY" = yes ]; then
  for k in "$AKEY" "$UKEY"; do
    case $(count "$k") in 0) ok "[dry-run] $k would be generated into $FILE" ;; 1) ok "[dry-run] $k is in $FILE (its value is not read in a dry run)" ;; *) die "$k is in $FILE more than once" ;; esac
  done
  say "Done (dry run): nothing was changed"; exit 0
fi

printf 'To go on, type the name of the realm (%s): ' "$REALM" >&2; read -r answer
[ "$answer" = "$REALM" ] || die "not confirmed"

say "1. The passwords"
mkdir -p "$(dirname "$FILE")"; chmod 700 "$(dirname "$FILE")"
[ -e "$FILE" ] || ( umask 077; : > "$FILE" )
chmod 600 "$FILE"
for k in "$AKEY" "$UKEY"; do
  case $(count "$k") in
    0) v=$(openssl rand -hex 16); [[ $v =~ ^[0-9a-f]{32}$ ]] || die "openssl did not give 32 hex digits"
       ( umask 077; printf '%s=%s\n' "$k" "$v" >> "$FILE" ); unset v; ok "$k generated into $FILE" ;;
    1) ok "$k kept from $FILE" ;;
    *) die "$k is in $FILE more than once" ;;
  esac
done
APW=$(getv "$AKEY"); UPW=$(getv "$UKEY")
check_shape "$AKEY" "$APW"; check_shape "$UKEY" "$UPW"

say "2. The users, in the Keycloak pod"
CID=$(occ -n "$NS" get secret "$KC-operator-client" -o jsonpath='{.data.clientId}' | base64 -d)
[[ $CID =~ ^[A-Za-z0-9._-]+$ ]] || die "the clientId of $KC-operator-client has an unexpected shape"
CSEC=$(occ -n "$NS" get secret "$KC-operator-client" -o jsonpath='{.data.clientSecret}' | base64 -d)
[[ $CSEC =~ ^[[:graph:]]+$ ]] || die "the clientSecret of $KC-operator-client is empty or has spaces or line breaks"

# Runs in the pod. Arguments: no secret. Standard input: the client secret, then the admin password, then the test user password.
INNER=$(cat <<'EOS'
set -Eeuo pipefail
shopt -s inherit_errexit   # a failing command inside $(...) fails the substitution; every Keycloak read below is a plain assignment
set +x
export LC_ALL=C
for c in grep sed sort keytool mktemp seq head base64 tr; do command -v "$c" >/dev/null || { echo "missing in the pod: $c" >&2; exit 1; }; done
server=$1 cid=$2 realm=$3 owner=$4 roles_want=$5 admin=$6 aemail=$7 afirst=$8 alast=$9 tuser=${10} temail=${11} tfirst=${12} tlast=${13}
IFS= read -r csec; IFS= read -r apw; IFS= read -r upw
[[ $csec =~ ^[[:graph:]]+$ ]] || { echo "the client secret did not arrive whole" >&2; exit 1; }
if ! [[ $apw =~ ^[0-9a-f]{24,64}$ && $upw =~ ^[0-9a-f]{24,64}$ ]]; then echo "a password did not arrive whole" >&2; exit 1; fi
umask 077; work=$(mktemp -d); CFG=$work/kcadm.config
left="nothing"
finish() { local rc=$?; rm -rf "$work"; if [ "$rc" != 0 ]; then echo "   NOT DONE. Left in the realm $realm: $left" >&2; fi; }
trap finish EXIT
export HOME=$work
KB=/opt/keycloak/bin/kcadm.sh
kc()   { "$KB" "$1" --config "$CFG" "${@:2}"; }            # every call names its config file: nothing lands in the home of the user
kcfg() { "$KB" config "$1" --config "$CFG" "${@:2}"; }
squash() { local s=$1; printf '%s' "${s//[[:space:]]/}"; }   # JSON without blanks, for exact matches
matches() { # pattern text: the matching parts, one per line; empty when none; stops on an error of grep (rc 2 or more)
  local out rc=0; out=$(grep -o "$1" <<<"$2") || rc=$?
  case $rc in 0) printf '%s\n' "$out" ;; 1) ;; *) echo "grep failed ($rc)" >&2; exit 1 ;; esac; }
names() { local m; m=$(matches '"name":"[^"]*"' "$(squash "$1")"); [ -z "$m" ] || printf '%s\n' "$m" | sed 's/^"name":"//; s/"$//' | sort; }

# the trust: the service CA of OpenShift (it signs the serving certificate); the bundle may hold more than one CA, keytool takes one per file
KC_CLI_TRUSTSTORE_PASSWORD=$(head -c 24 /dev/urandom | base64 | tr -d '/+='); export KC_CLI_TRUSTSTORE_PASSWORD   # kcadm reads it on every call
n=0
while IFS= read -r line || [ -n "$line" ]; do
  case $line in *"BEGIN CERTIFICATE"*) n=$((n + 1)) ;; esac
  if [ "$n" -gt 0 ]; then printf '%s\n' "$line" >> "$work/ca$n.pem"; fi
done < /var/run/secrets/kubernetes.io/serviceaccount/service-ca.crt
[ "$n" -gt 0 ] || { echo "no CA in service-ca.crt" >&2; exit 1; }
for i in $(seq 1 "$n"); do
  out=$(keytool -importcert -noprompt -alias "service-ca-$i" -file "$work/ca$i.pem" -keystore "$work/trust.p12" -storetype PKCS12 \
    -storepass:env KC_CLI_TRUSTSTORE_PASSWORD 2>&1) || { echo "keytool: $out" >&2; exit 1; }
done
kcfg truststore "$work/trust.p12" >/dev/null
KC_CLI_CLIENT_SECRET=$csec "$KB" config credentials --config "$CFG" --server "$server" --realm master --client "$cid" >/dev/null
unset csec
echo "   ok: logged in to $server with the client of the operator"

rj=$(kc get "realms/$realm" --fields 'realm,attributes(*)'); r=$(squash "$rj")   # kcadm returns {} for an object field named without brackets
case $r in *"\"realm\":\"$realm\""*) ;; *) echo "the realm $realm is not there (or the client of the operator cannot read it)" >&2; exit 1 ;; esac
case $r in *"\"lasuite.startx.fr/managed\":\"$owner\""*) ;; *) echo "the realm $realm does not belong to the Suite $owner: refusing" >&2; exit 1 ;; esac
echo "   ok: the realm $realm belongs to the Suite $owner"

TAG=lsn.startx.fr/made-by
FOUND=""
find_user() { # sets FOUND to the id of a user by its exact name, or to nothing (not called inside $(...): errexit holds)
  local out; out=$(kc get users -r "$realm" -q "username=$1" -q exact=true --fields id --format csv --noquotes)
  [[ -z $out || $out =~ ^[0-9a-fA-F-]{36}$ ]] || { echo "unexpected answer for the user $1" >&2; exit 1; }
  FOUND=$out; }
prepare() { # username email first last -> sets FOUND to the id; creates the user DISABLED and tagged, or checks an existing one
  local uj u fj cj c bad l
  find_user "$1"
  if [ -z "$FOUND" ]; then
    printf '{"username":"%s","email":"%s","firstName":"%s","lastName":"%s","enabled":false,"emailVerified":true,"attributes":{"%s":["realm-users.sh"]}}' \
      "$1" "$2" "$3" "$4" "$TAG" | kc create users -r "$realm" -f - >/dev/null
    find_user "$1"; [ -n "$FOUND" ] || { echo "the user $1 is not found after its creation" >&2; exit 1; }
    echo "   ok: the user $1 created, disabled until its roles are read back"
  else
    uj=$(kc get "users/$FOUND" -r "$realm"); u=$(squash "$uj")
    case $u in *"\"$TAG\":[\"realm-users.sh\"]"*) ;; *) echo "the user $1 exists and was not made by this script: refusing (remove or rename it yourself)" >&2; exit 1 ;; esac
    case $u in *'"federationLink":'*) echo "the user $1 has a federation link: refusing" >&2; exit 1 ;; esac
    fj=$(kc get "users/$FOUND/federated-identity" -r "$realm"); [ "$(squash "$fj")" = "[]" ] || { echo "the user $1 has a federated identity: refusing" >&2; exit 1; }
    cj=$(kc get "users/$FOUND/credentials" -r "$realm"); c=$(matches '"type":"[^"]*"' "$(squash "$cj")")
    bad=""; while IFS= read -r l; do [ -z "$l" ] || [ "$l" = '"type":"password"' ] || bad="$bad $l"; done <<<"$c"
    [ -z "$bad" ] || { echo "the user $1 has a credential other than a password:$bad: refusing" >&2; exit 1; }
    echo "   ok: the user $1 is there, made by this script (only its e-mail, roles, password and sessions are set)"
    case $u in
      *"\"email\":\"$2\""*) ;;
      *) kc update "users/$FOUND" -r "$realm" -s "email=$2" -s emailVerified=true >/dev/null
         uj=$(kc get "users/$FOUND" -r "$realm"); u=$(squash "$uj")
         case $u in *"\"email\":\"$2\""*) echo "   ok: the e-mail of $1 is now $2 (read back)"; emails_set="$emails_set; the e-mail of $1 set to $2" ;; *) echo "the e-mail of $1 did not change to $2" >&2; exit 1 ;; esac ;;
    esac
  fi; }
finalize() { # id username password: password, enabled, sessions out
  printf '{"type":"password","value":"%s","temporary":false}' "$3" | kc update "users/$1/reset-password" -r "$realm" -f - -n
  kc update "users/$1" -r "$realm" -s enabled=true >/dev/null
  printf '{}' | kc create "users/$1/logout" -r "$realm" -f - >/dev/null
  echo "   ok: $2: password set (not temporary), enabled, old sessions logged out"; }

emails_set=""
prepare "$admin" "$aemail" "$afirst" "$alast"; aid=$FOUND; left="the user $admin (disabled, or as it was; no password set by this run)$emails_set"
prepare "$tuser" "$temail" "$tfirst" "$tlast"; tid=$FOUND; left="the users $admin and $tuser (disabled, or as they were; no password set by this run)$emails_set"
args=(); for ro in $roles_want; do args+=(--rolename "$ro"); done
kc add-roles -r "$realm" --uusername "$admin" --cclientid realm-management "${args[@]}"
left="$left; $admin may hold the roles $roles_want"
rj=$(kc get-roles -r "$realm" --uusername "$admin" --cclientid realm-management --effective)
got=$(names "$rj" | tr '\n' ' ')
got=${got% }
[ "$got" = "$roles_want" ] || { echo "read back: the effective roles of $admin are '$got', not '$roles_want'" >&2; exit 1; }
echo "   ok: read back: $admin has exactly $roles_want of realm-management (no realm-admin, no impersonation)"
rj=$(kc get-roles -r "$realm" --uusername "$tuser" --cclientid realm-management --effective)
got=$(names "$rj")
[ -z "$got" ] || { echo "read back: $tuser has roles of realm-management: $got" >&2; exit 1; }
echo "   ok: read back: $tuser has no role of realm-management"
finalize "$aid" "$admin" "$apw"; left="$admin is ready; $tuser is disabled, or as it was"
finalize "$tid" "$tuser" "$upw"; left="nothing"
EOS
)

if ! printf '%s\n%s\n%s\n' "$CSEC" "$APW" "$UPW" | occ -n "$NS" exec -i "$POD" -c keycloak -- \
     env -u BASH_ENV -u ENV -u JAVA_TOOL_OPTIONS -u JDK_JAVA_OPTIONS -u _JAVA_OPTIONS bash --noprofile --norc -c "$INNER" realm-users \
     "$SERVER" "$CID" "$REALM" "$OWNER" "$ADMIN_ROLES" "$ADMIN" "$ADMIN_EMAIL" "$ADMIN_FIRST" "$ADMIN_LAST" "$TUSER" "$TEMAIL" "$TFIRST" "$TLAST"; then
  die "the users of the realm $REALM are NOT done (the lines above say why and what is left). Nothing stays in the pod; run this again once fixed"
fi
unset CSEC APW UPW

say "Done"
kchost=$(occ -n "$NS" get keycloak "$KC" -o jsonpath='{.spec.hostname.hostname}' 2>/dev/null) || kchost=""
kchost=${kchost#https://}; kchost=${kchost#http://}; kchost=${kchost%/}   # the Keycloak resource may hold a URL or a host name
[ -n "$kchost" ] || kchost="<the host of $KC>"
echo "   Console of the realm: https://$kchost/admin/$REALM/console/   user $ADMIN   password: $AKEY in $FILE"
echo "   Test user          : $TUSER ($TEMAIL)   password: $UKEY in $FILE"
