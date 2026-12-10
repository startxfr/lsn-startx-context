#!/usr/bin/env bash
# The demo of La Suite numérique on an OpenShift 4.22 cluster (WP-0013 L2, ADR-0022): a platform `demo` with its own managed Keycloak, and one Suite with Docs, Drive and Messages in ONE realm,
# to show the single sign-on and the global logout. Idempotent: run it again after a failure.
#
# Usage: demo.sh deploy|destroy|status|preflight|mailbox [--dry-run]   (through `make demo-deploy`, `make demo-destroy`, `make demo-status`, `make demo-preflight`, `make demo-mailbox`)
#   CONFIRM=yes        do not ask for confirmation (the plan is still printed)
#   --dry-run          print what it would do and validate the manifests (client side YAML check, server side where the namespace exists); change nothing
#   EMPTY_BUCKETS=yes  (destroy only) also remove the OBJECTS of the three demo buckets with `aws s3 rm --recursive`; never deletes a bucket, never anything else in S3
# Settings, with their defaults (environment, no secret in any of them):
#   KUBECONFIG         the cluster; the script prints its API server and asks before acting. Never your default kubeconfig by accident: set it.
#   PLATFORM_NS=lasuite-demo   SUITE_NS=lasuite-demo-suite   DOMAIN=<the router wildcard domain of the cluster>   REGION=eu-north-1   PREFIX=startx-lsnsno-demo
#   S3_ENDPOINT=https://s3.<REGION>.amazonaws.com (any S3-compatible endpoint)   SUITE_VERSION=2027.1.0-alpha.4   RHBK_CSV=rhbk-operator.v26.6.9-opr.2   DRIVE_CHART=<oci reference with a digest>   MESSAGES_CHART=<same>   (a chart left at PIN is skipped)
# Needs lsn-operator v0.6 or later (the shared OpenSearch, the client per platform, the single sign-on settings); there is no path for v0.5.
# Secrets: the S3 Secret `lasuite-s3` is made by the person with AWS access (environments/openshift/s3/create-s3-set.sh demo); the lab user password is generated on first use into
# ~/.config/lsn/secrets/lsn-demo.env (mode 600), the other Secrets at random through pipes. Nothing is printed, nothing goes to the repository.
# Touches only: the namespaces $PLATFORM_NS and $SUITE_NS (with the RHBK Subscription and OperatorGroup of the first) and the cluster-scoped SuitePlatform `demo`.
set -euo pipefail

CMD=${1:-}; [ $# -gt 0 ] && shift || true
DRY=no
for a in "$@"; do case $a in --dry-run) DRY=yes ;; -h|--help) sed -n '2,20p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;; *) echo "unknown option: $a" >&2; exit 2 ;; esac; done
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); DEMO=$(dirname "$HERE"); OS=$(dirname "$DEMO")
PLATFORM_NS=${PLATFORM_NS:-lasuite-demo}; SUITE_NS=${SUITE_NS:-lasuite-demo-suite}
REGION=${REGION:-eu-north-1}; PREFIX=${PREFIX:-startx-lsnsno-demo}
SUITE_VERSION=${SUITE_VERSION:-2027.1.0-alpha.4}; RHBK_CSV=${RHBK_CSV:-rhbk-operator.v26.6.9-opr.2}
DRIVE_CHART=${DRIVE_CHART:-oci://quay.io/startx_lsn/charts/drive@sha256:9227f596b902c3ac0e89e0ff413919fa3a4c5f6a0d1c63804d8c6ef67b5c5a37}          # chart 1.2.0-startx.5 (OIDC_OP_URL)
MESSAGES_CHART=${MESSAGES_CHART:-oci://quay.io/startx_lsn/charts/messages@sha256:d3871af300e9cb3644ed711ab2281befa84fa25a8f1d4d2c9eae056727a6212b}   # chart 0.1.0-startx.10 (OIDC_OP_URL)
SECRETS_FILE=${SECRETS_FILE:-$HOME/.config/lsn/secrets/lsn-demo.env}
S3_ENDPOINT=${S3_ENDPOINT:-https://s3.$REGION.amazonaws.com}      # any S3-compatible endpoint; the default is AWS
S3_SCHEME=${S3_ENDPOINT%%://*}; _hp=${S3_ENDPOINT#*://}; S3_HOST=${_hp%%[:/]*}
S3_PORT=$(printf '%s' "${_hp%%/*}" | sed -n 's/^[^:]*:\([0-9]*\)$/\1/p'); S3_PORT=${S3_PORT:-$([ "$S3_SCHEME" = http ] && echo 80 || echo 443)}
TIMEOUT=${TIMEOUT:-900}

say()  { printf '\033[1m== %s\033[0m\n' "$*"; }
ok()   { printf '   ok: %s\n' "$*"; }
warn() { printf '   WARNING: %s\n' "$*" >&2; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "missing command: $1"; }
need oc
[ -n "${KUBECONFIG:-}" ] || die "set KUBECONFIG to the cluster of the demo (the script never picks a default kubeconfig)"
[ "$KUBECONFIG" != "$HOME/.kube/config" ] || die "KUBECONFIG is your default kubeconfig: point it at the demo cluster explicitly"

DOMAIN=${DOMAIN:-$(oc get ingresses.config/cluster -o jsonpath='{.spec.domain}' 2>/dev/null || true)}
[ -n "$DOMAIN" ] || die "cannot read the router domain: set DOMAIN (for example apps.example.com)"

fill() { # fill the placeholders of a manifest; the output is the manifest
  sed -e "s|__PLATFORM_NS__|$PLATFORM_NS|g" -e "s|__SUITE_NS__|$SUITE_NS|g" -e "s|__DOMAIN__|$DOMAIN|g" -e "s|__REGION__|$REGION|g" \
      -e "s|__PREFIX__|$PREFIX|g" -e "s|__S3_ENDPOINT__|$S3_ENDPOINT|g" -e "s|__S3_SCHEME__|$S3_SCHEME|g" -e "s|__S3_HOST__|$S3_HOST|g" -e "s|__S3_PORT__|$S3_PORT|g" -e "s|__SUITE_VERSION__|$SUITE_VERSION|g" -e "s|__RHBK_CSV__|$RHBK_CSV|g" "$1"
}
apply() { # apply a filled manifest; in a dry run only validate it
  if [ "$DRY" = yes ]; then
    if fill "$1" | oc apply --dry-run=server -f - >/dev/null 2>&1; then ok "[dry-run] $(basename "$1") validated on the server"
    elif fill "$1" | oc apply --dry-run=client -f - >/dev/null 2>&1; then ok "[dry-run] $(basename "$1") parses (a namespace it needs does not exist yet, so no server check)"
    else die "$1 does not parse"; fi
  else fill "$1" | oc apply -f - ; fi
}
act() { # run a command, or print it in a dry run
  if [ "$DRY" = yes ]; then printf '   [dry-run] %s\n' "$*"; else "$@"; fi
}
wait_for() { # wait_for "description" "command that succeeds when ready"
  [ "$DRY" = yes ] && { printf '   [dry-run] wait for %s\n' "$1"; return 0; }
  local t=0; printf '   waiting for %s ' "$1"
  until bash -c "$2" >/dev/null 2>&1; do t=$((t+10)); [ "$t" -le "$TIMEOUT" ] || { echo; die "timeout (${TIMEOUT}s) waiting for $1"; }; printf '.'; sleep 10; done
  echo " ok"
}
confirm() {
  [ "$CONFIRM_DONE" = yes ] && return 0
  if [ "${CONFIRM:-}" = yes ] || [ "$DRY" = yes ]; then CONFIRM_DONE=yes; return 0; fi
  read -r -p "Type 'yes' to continue: " answer; [ "$answer" = yes ] || die "not confirmed"; CONFIRM_DONE=yes
}
CONFIRM_DONE=no
plan_header() {
  echo "Cluster : $(oc whoami --show-server 2>/dev/null || echo unknown) as $(oc whoami 2>/dev/null || echo unknown)"
  echo "Domain  : $DOMAIN    Platform namespace: $PLATFORM_NS    Suite namespace: $SUITE_NS    Buckets: $PREFIX-{docs,drive,messages} ($REGION)    S3: $S3_ENDPOINT"
}

preflight() {
  say "Preflight (read only)"
  local bad=0
  chk() { if eval "$2" >/dev/null 2>&1; then ok "$1"; else warn "MISSING: $1"; bad=1; fi; }
  chk "the cluster answers, you are $(oc whoami 2>/dev/null)" "oc whoami"
  chk "cluster-admin (the script creates namespaces and an OLM subscription)" "[ \"\$(oc auth can-i '*' '*' --all-namespaces)\" = yes ]"
  chk "lsn-operator (the CRD suiteplatforms.lasuite.startx.fr)" "oc get crd suiteplatforms.lasuite.startx.fr"
  chk "CloudNativePG (the CRD clusters.postgresql.cnpg.io)" "oc get crd clusters.postgresql.cnpg.io"
  chk "cert-manager (the CRD certificates.cert-manager.io)" "oc get crd certificates.cert-manager.io"
  chk "the OpenSearch operator (the CRD opensearchclusters.opensearch.org)" "oc get crd opensearchclusters.opensearch.org"
  chk "the SCC lsn-opensearch of ADR-0020 ($OS/opensearch/scc.yaml, applied once by the cluster administrator)" "oc get scc lsn-opensearch"
  chk "the package rhbk-operator in the catalog redhat-operators" "oc -n openshift-marketplace get packagemanifest rhbk-operator"
  chk "a default StorageClass" "oc get sc -o jsonpath='{.items[?(@.metadata.annotations.storageclass\\.kubernetes\\.io/is-default-class==\"true\")].metadata.name}' | grep -q ."
  [ "$bad" = 0 ] && ok "all prerequisites are there" || warn "fix the missing prerequisites (the guide docs/guides/demo-on-openshift.md lists them)"
  return $bad
}

secret_present() { oc -n "$1" get secret "$2" >/dev/null 2>&1; }
rnd() { openssl rand -hex "${1:-24}" | tr -d '\n'; }

deploy() {
  say "Plan: deploy the demo"; plan_header
  cat <<EOP
   1. the namespaces $PLATFORM_NS and $SUITE_NS, the RHBK operator in $PLATFORM_NS (OperatorGroup, Subscription $RHBK_CSV, its InstallPlan approved)
   2. the SuitePlatform 'demo' (cluster-scoped): a managed Keycloak and its database
   3. the Suite 'demo' with Docs, Drive and Messages in the realm 'demo', and the Docs resource
   4. the random Secrets of Drive and Messages; the shared OpenSearch of the platform is run by the operator (its ServiceAccount and SCC binding are applied in $PLATFORM_NS before the platform)
   5. Drive and Messages from their charts (skipped while their chart or image is not pinned)
   6. the lab user 'demo' in the realm, its password in $SECRETS_FILE
   Needs, from the person with AWS access: the Secret 'lasuite-s3' in $SUITE_NS (environments/openshift/s3/create-s3-set.sh demo).
EOP
  preflight || { [ "$DRY" = yes ] || die "preflight failed"; }
  confirm

  say "1. Namespaces and the RHBK operator"
  apply "$DEMO/manifests/00-platform-operators.yaml"
  wait_for "the InstallPlan of $RHBK_CSV" "oc -n $PLATFORM_NS get installplan -o jsonpath='{range .items[*]}{.spec.clusterServiceVersionNames}{\"\\n\"}{end}' | grep -q $RHBK_CSV"
  if [ "$DRY" = no ]; then
    for ip in $(oc -n "$PLATFORM_NS" get installplan -o jsonpath='{range .items[?(@.spec.approved==false)]}{.metadata.name}{"\n"}{end}'); do
      names=$(oc -n "$PLATFORM_NS" get installplan "$ip" -o jsonpath='{.spec.clusterServiceVersionNames[*]}')
      if [ "$names" = "$RHBK_CSV" ]; then oc -n "$PLATFORM_NS" patch installplan "$ip" --type merge -p '{"spec":{"approved":true}}' >/dev/null; ok "InstallPlan $ip approved ($names)"
      else warn "InstallPlan $ip installs '$names', not only $RHBK_CSV: left for you to approve"; fi
    done
  fi
  wait_for "the CSV $RHBK_CSV" "[ \"\$(oc -n $PLATFORM_NS get csv $RHBK_CSV -o jsonpath='{.status.phase}')\" = Succeeded ]"

  say "2. The S3 Secret"
  if [ "$DRY" = yes ]; then printf '   [dry-run] the Secret lasuite-s3 must exist in %s (create-s3-set.sh demo)\n' "$SUITE_NS"
  elif ! secret_present "$SUITE_NS" lasuite-s3; then
    die "the Secret lasuite-s3 is missing in $SUITE_NS. Ask the person with AWS access to run:  $OS/s3/create-s3-set.sh demo   (the first time; with --secret-only once the bucket set exists), then run this again"
  else ok "lasuite-s3 in $SUITE_NS"; fi

  say "3. The platform, its Keycloak and its OpenSearch"
  if [ "$DRY" = no ]; then
    sed "s/__NAMESPACE__/$PLATFORM_NS/g" "$OS/opensearch/rbac-per-namespace.yaml" | oc apply -f -        # the ServiceAccount `opensearch` and its SCC binding, BEFORE the platform asks for the cluster (ADR-0020)
  else act "oc apply the RBAC of the OpenSearch ServiceAccount in $PLATFORM_NS"; fi
  apply "$DEMO/manifests/10-platform.yaml"
  wait_for "the platform identity (IdentityReady)" "[ \"\$(oc get suiteplatform demo -o jsonpath='{.status.conditions[?(@.type==\"IdentityReady\")].status}')\" = True ]"

  say "4. The Suite, Docs and the Secrets"
  apply "$DEMO/manifests/20-suite.yaml"
  if [ "$DRY" = no ]; then
    if ! secret_present "$SUITE_NS" drive-secrets; then oc -n "$SUITE_NS" create secret generic drive-secrets --from-file=django-secret-key=<(rnd 32) --from-file=server-to-server-token=<(rnd 16); fi
    if ! secret_present "$SUITE_NS" messages-secrets; then oc -n "$SUITE_NS" create secret generic messages-secrets --from-file=DJANGO_SECRET_KEY=<(rnd 32) --from-file=MDA_API_SECRET=<(rnd 16) --from-file=SALT_KEY=<(rnd 32); fi
  else act "create drive-secrets and messages-secrets (random, through pipes)"; fi
  wait_for "the Suite identity (the realm and its clients)" "[ \"\$(oc -n $SUITE_NS get suite demo -o jsonpath='{.status.conditions[?(@.type==\"IdentityReady\")].status}')\" = True ]"
  wait_for "the Docs resource (Available)" "[ \"\$(oc -n $SUITE_NS get docs docs -o jsonpath='{.status.conditions[?(@.type==\"Available\")].status}')\" = True ]"
  wait_for "the shared OpenSearch (SearchReady: the cluster, the user of the Suite, the Secret demo-messages-search)" "[ \"\$(oc -n $SUITE_NS get suite demo -o jsonpath='{.status.conditions[?(@.type==\"SearchReady\")].status}')\" = True ]"

  say "5. Drive and Messages (charts by hand until operator v0.7)"
  install_chart drive "$DRIVE_CHART" "$DEMO/manifests/drive-overlay.yaml"
  install_chart messages "$MESSAGES_CHART" "$DEMO/manifests/messages-overlay.yaml"

  say "6. The lab user"
  lab_user
  say "Done"
  echo "   Docs     https://docs-demo.$DOMAIN"
  echo "   Drive    https://drive-demo.$DOMAIN"
  echo "   Messages https://messages-demo.$DOMAIN"
  echo "   Keycloak https://auth-demo.$DOMAIN   realm demo   user demo   password: the value DEMO_USER_PASSWORD in $SECRETS_FILE"
  echo "   Checks   make demo-status"
  if [ "$DRY" = no ] && [ "$MAILBOX_DONE" != yes ]; then
    echo
    echo "   NEXT, one step by hand: the Messages mailbox of the user cannot exist before the first sign-in."
    echo "     1. Sign in once to https://messages-demo.$DOMAIN as the user 'demo' (password: DEMO_USER_PASSWORD in $SECRETS_FILE)."
    echo "        You will see 'No access': that is expected, it created the user."
    echo "     2. Then run:   make demo-mailbox      (or:  CONFIRM=yes make demo-deploy)"
  fi
}

install_chart() { # install_chart <name> <oci reference or PIN> <overlay>
  local name=$1 ref=$2 overlay=$3 f
  if [ "$ref" = PIN ] || fill "$overlay" | grep -qE '(tag|digest): "?PIN'; then
    warn "$name skipped: its chart or its image is not pinned yet (DRIVE_CHART / MESSAGES_CHART, and the PIN values of $(basename "$overlay"))"; return 0
  fi
  if [ "$DRY" = yes ]; then printf '   [dry-run] helm upgrade --install %s %s -n %s -f <filled %s>\n' "$name" "$ref" "$SUITE_NS" "$(basename "$overlay")"; return 0; fi
  need helm
  f=$(mktemp --suffix=.yaml); fill "$overlay" > "$f"
  helm upgrade --install "$name" "$ref" -n "$SUITE_NS" -f "$f"; rm -f "$f"
}

lab_user() {
  if [ "$DRY" = yes ]; then printf '   [dry-run] create the realm user demo with the password of %s (generated, mode 600, on first use)\n' "$SECRETS_FILE"; return 0; fi
  mkdir -p "$(dirname "$SECRETS_FILE")"; chmod 700 "$(dirname "$SECRETS_FILE")"
  if [ ! -s "$SECRETS_FILE" ] || ! grep -q '^DEMO_USER_PASSWORD=' "$SECRETS_FILE"; then
    ( umask 077; printf 'DEMO_USER_PASSWORD=%s\n' "$(rnd 12)" > "$SECRETS_FILE" ); ok "password generated into $SECRETS_FILE"
  fi
  chmod 600 "$SECRETS_FILE"
  # the password goes to kcadm through the standard input of the pod; the admin credentials are the container's own environment
  grep '^DEMO_USER_PASSWORD=' "$SECRETS_FILE" | cut -d= -f2- | oc -n "$PLATFORM_NS" exec -i demo-keycloak-0 -c keycloak -- bash -c '
    K=/opt/keycloak/bin/kcadm.sh; export HOME=/tmp; read -r PW
    $K config credentials --server http://localhost:8080 --realm master --user "$KC_BOOTSTRAP_ADMIN_USERNAME" --password "$KC_BOOTSTRAP_ADMIN_PASSWORD" >/dev/null 2>&1 || { echo "kcadm login failed"; exit 1; }
    if [ -z "$($K get users -r demo -q username=demo --fields id 2>/dev/null | grep id)" ]; then
      $K create users -r demo -s username=demo -s email=demo@example.com -s firstName=Demo -s lastName=User -s enabled=true -s emailVerified=true >/dev/null
    fi
    $K set-password -r demo --username demo --new-password "$PW"' && ok "realm user demo (demo@example.com) ready"
  mailbox || true
}

# The Messages mailbox of the demo user. Messages creates its user at the first SIGN-IN, and the mailbox needs that user: right after the deployment it cannot exist yet.
# Sign in once to Messages as the demo user, then run `make demo-mailbox` (or run `CONFIRM=yes make demo-deploy` again). Without it Messages shows "No access".
MAILBOX_DONE=no
mailbox() {
  [ "$DRY" = no ] || { printf '   [dry-run] create the Messages mailbox of demo@example.com (needs the first sign-in)\n'; return 0; }
  if ! oc -n "$SUITE_NS" get deploy messages-backend >/dev/null 2>&1; then warn "Messages is not installed (its chart is not pinned yet): no mailbox to make"; return 1; fi
  if oc -n "$SUITE_NS" exec -i deploy/messages-backend -- python manage.py shell >/dev/null 2>&1 <<'PY'
from core import models as m
u = m.User.objects.get(email="demo@example.com")
d, _ = m.MailDomain.objects.get_or_create(name="demo.example.com")
mb, _ = m.Mailbox.objects.get_or_create(local_part="demo", domain=d)
m.MailboxAccess.objects.get_or_create(mailbox=mb, user=u, defaults={"role": m.MailboxRoleChoices.ADMIN})
m.MailDomainAccess.objects.get_or_create(maildomain=d, user=u, defaults={"role": 1})
PY
  then MAILBOX_DONE=yes; ok "the Messages mailbox of the demo user is there"; return 0
  else warn "the Messages mailbox is not made yet: Messages creates the user at the first sign-in"; return 1; fi
}

status() {
  say "Status of the demo"; plan_header
  oc get suiteplatform demo 2>&1 | sed 's/^/   /'
  oc -n "$SUITE_NS" get suite,docs 2>&1 | sed 's/^/   /'
  oc -n "$SUITE_NS" get pods --no-headers 2>/dev/null | awk '{printf "   %-52s %-6s %s\n",$1,$2,$3}'
  for h in auth docs drive messages; do printf '   %-9s ' "$h"; curl -sk -o /dev/null -w '%{http_code}\n' "https://$h-demo.$DOMAIN/" 2>/dev/null || echo unreachable; done
}

destroy() {
  say "Plan: DESTROY the demo"; plan_header
  cat <<EOP
   It deletes, and only this:
   - the Suite 'demo' (deletionPolicy Delete: its realm 'demo'), the Drive and Messages releases, then the SuitePlatform 'demo' (cluster-scoped)
   - the RHBK Subscription, CSV and OperatorGroup of $PLATFORM_NS, then the namespaces $SUITE_NS and $PLATFORM_NS (their volumes, databases and Secrets)
   It never deletes an S3 bucket. The objects in the buckets are removed only with EMPTY_BUCKETS=yes.
EOP
  if [ "${EMPTY_BUCKETS:-}" = yes ]; then echo "   EMPTY_BUCKETS=yes: the OBJECTS of the three demo buckets will be removed too."; fi
  # a guard: the namespaces must be the demo ones, and the platform namespace must belong to the platform 'demo'
  case "$PLATFORM_NS$SUITE_NS" in *dev*|*prod*|openshift*|kube*|default*) die "refusing: the namespace names look like another environment";; esac
  if oc get ns "$PLATFORM_NS" >/dev/null 2>&1; then
    owner=$(oc get ns "$PLATFORM_NS" -o jsonpath='{.metadata.labels.lasuite\.startx\.fr/platform}' 2>/dev/null || true)
    [ -z "$owner" ] || [ "$owner" = demo ] || die "the namespace $PLATFORM_NS belongs to the platform '$owner', not 'demo'"
  fi
  confirm
  say "1. The Suite, the charts and the platform"
  if oc -n "$SUITE_NS" get suite demo >/dev/null 2>&1 || [ "$DRY" = yes ]; then
    for r in drive messages; do if command -v helm >/dev/null 2>&1 && helm -n "$SUITE_NS" status "$r" >/dev/null 2>&1; then act helm -n "$SUITE_NS" uninstall "$r"; fi; done
    act oc -n "$SUITE_NS" delete docs docs --ignore-not-found --wait=false
    act oc -n "$SUITE_NS" delete suite demo --ignore-not-found --wait=true --timeout=300s
  fi
  act oc delete suiteplatform demo --ignore-not-found --wait=true --timeout=600s
  say "2. The RHBK operator and the namespaces"
  act oc -n "$PLATFORM_NS" delete subscription rhbk-operator --ignore-not-found
  act oc -n "$PLATFORM_NS" delete csv "$RHBK_CSV" --ignore-not-found
  act oc -n "$PLATFORM_NS" delete operatorgroup rhbk-operator --ignore-not-found
  act oc delete namespace "$SUITE_NS" "$PLATFORM_NS" --ignore-not-found --wait=true --timeout=600s
  if [ "${EMPTY_BUCKETS:-}" = yes ]; then
    say "3. The objects of the demo buckets (never the buckets)"
    need aws
    for a in docs drive messages; do act aws s3 rm "s3://$PREFIX-$a" --recursive --only-show-errors --region "$REGION"; done
  else
    ok "the buckets $PREFIX-{docs,drive,messages} and their objects are untouched (EMPTY_BUCKETS=yes to empty them)"
  fi
  say "Done"; echo "   The password file $SECRETS_FILE is kept (delete it by hand if you wish)."
}

case $CMD in
  deploy) deploy ;; destroy) destroy ;; status) status ;; preflight) plan_header; preflight ;; mailbox) say "The Messages mailbox of the demo user"; mailbox ;;
  *) echo "usage: $0 deploy|destroy|status|preflight|mailbox [--dry-run]" >&2; exit 2 ;;
esac
