#!/usr/bin/env bash
# The Messages mail domain of a lab Suite, with autojoin: at each sign-in, Messages gives a user whose Keycloak e-mail is in that domain the
# mailbox <local part>@<domain>, with ADMIN access (lsn-messages core/authentication/backends.py, autojoin_mailbox). So the test user of the
# realm (realm-users.sh gives it an address in that domain) gets its mailbox at its first sign-in, with no step by hand.
# Idempotent: it creates the MailDomain when missing and turns oidc_autojoin on; it changes nothing else.
#
# Usage: messages-autojoin.sh demo|allinone [--dry-run]          (demo.sh deploy runs it for the demo)
#   demo      KUBECONFIG must be set to the cluster of the demo; the Suite demo in lasuite-demo-suite (SUITE_NS)
#   allinone  the lab: KUBECONFIG is always ~/.kube/lsnsno.kubeconfig; the Suite allinone in lasuite-dev-allinone
#   --dry-run    read only: the domain, and whether it exists and has autojoin; nothing is changed
# The domain is the technicalDomain of Messages in the Suite (spec.apps.messages.technicalDomain), read on the cluster, never typed.
# How: a Django shell in the pod of deploy/messages-backend of the Suite namespace (pod exec, as `make demo-mailbox`); no credential is read.
# Security note: with autojoin, the e-mail in Keycloak decides who gets a mailbox of that domain. Whoever can set the e-mail of a user in the
# realm (the realm admin of realm-users.sh, and the Messages identity sync service account while the operator still makes it) can take any
# mailbox of the domain at a sign-in. Fine for the lab and the demo; a production platform decides per domain.
# Production does not autojoin its technical domain (Messages sends system mail as noreply@ of it and takes its bounces): it gives the users a mail
# domain of their own. The lab and the demo use the technical domain, with the fixed users demo and docs1 only.
set -Eeuo pipefail
set +x
trap 'echo "FAILED (exit $?) at line $LINENO" >&2' ERR

usage() { sed -n '2,/^set -Eeuo/p' "${BASH_SOURCE[0]}" | sed '$d; s/^# \{0,1\}//'; }
case ${1:-} in -h|--help) usage; exit 0 ;; esac
SET=${1:-}; [ $# -gt 0 ] && shift || true
DRY=no
for a in "$@"; do case $a in --dry-run) DRY=yes ;; -h|--help) usage; exit 0 ;; *) echo "unknown option: $a" >&2; exit 2 ;; esac; done
LAB_SERVER=https://api.lsnsno.startx.fr:6443
case $SET in
  demo)     SUITE_NS=${SUITE_NS:-lasuite-demo-suite}; SUITE=demo ;;
  allinone) export KUBECONFIG=$HOME/.kube/lsnsno.kubeconfig; SUITE_NS=lasuite-dev-allinone; SUITE=allinone ;;
  *) echo "usage: $0 demo|allinone [--dry-run]" >&2; exit 2 ;;
esac

ok()   { printf '   ok: %s\n' "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
command -v oc >/dev/null 2>&1 || die "missing command: oc"
[ -n "${KUBECONFIG:-}" ] || die "set KUBECONFIG to the cluster of the demo (the script never picks a default kubeconfig)"
personal=$(readlink -f "$HOME/.kube/config" 2>/dev/null || echo "$HOME/.kube/config")
IFS=: read -ra kcs <<<"$KUBECONFIG"
for p in "${kcs[@]}"; do [ "$(readlink -f "$p" 2>/dev/null || echo "$p")" != "$personal" ] || die "KUBECONFIG is, or includes, ~/.kube/config: set it to the kubeconfig of the cluster only"; done
CTX=$(oc config current-context) || die "no current context in KUBECONFIG"
occ() { oc --context "$CTX" "$@"; }
server=$(occ whoami --show-server) || die "the cluster of KUBECONFIG does not answer: run oc login --kubeconfig <that file>, then run again"
if [ "$SET" = allinone ] && [ "$server" != "$LAB_SERVER" ]; then die "the set allinone is the lab, but ~/.kube/lsnsno.kubeconfig points at $server"; fi

domain=$(occ -n "$SUITE_NS" get suite "$SUITE" -o jsonpath='{.spec.apps.messages.technicalDomain}') || die "cannot read the Suite $SUITE_NS/$SUITE"
[[ $domain =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$ ]] || die "the Suite $SUITE_NS/$SUITE has no usable technicalDomain for Messages ('$domain')"
echo "== The Messages mail domain of the Suite $SUITE_NS/$SUITE: $domain (autojoin)    cluster: $server"
occ -n "$SUITE_NS" get deploy messages-backend >/dev/null || die "Messages is not deployed in $SUITE_NS (no deploy/messages-backend)"

# The Django part: the domain and the mode in the environment of manage.py (no secret; the shape is checked above); one line of result.
PY=$(cat <<'EOS'
import os, sys
from core import models as m
dom, write = os.environ["LSN_DOMAIN"], os.environ["LSN_MODE"] == "write"
d = m.MailDomain.objects.filter(name=dom).first()
if not write:
    print("RESULT", "absent" if d is None else ("autojoin" if d.oidc_autojoin else "no-autojoin"))
    sys.exit(0)
if d is None:
    d = m.MailDomain.objects.create(name=dom, oidc_autojoin=True)
    state = "created"
elif not d.oidc_autojoin:
    d.oidc_autojoin = True
    d.save(update_fields=["oidc_autojoin"])
    state = "autojoin-on"
else:
    state = "unchanged"
d.refresh_from_db()
print("RESULT", state if d.oidc_autojoin else "FAILED")
EOS
)
mode=read; [ "$DRY" = yes ] || mode=write
out=$(occ -n "$SUITE_NS" exec deploy/messages-backend -- env LSN_DOMAIN="$domain" LSN_MODE="$mode" python manage.py shell -c "$PY" 2>&1) || die "the Django shell failed: $(printf '%s' "$out" | tail -3)"
res=$(printf '%s\n' "$out" | sed -n 's/^RESULT //p' | tail -1)
case $mode/$res in
  read/absent)       ok "[dry-run] the MailDomain $domain does not exist yet: it would be created with autojoin" ;;
  read/no-autojoin)  ok "[dry-run] the MailDomain $domain exists without autojoin: autojoin would be turned on" ;;
  read/autojoin)     ok "[dry-run] the MailDomain $domain exists with autojoin: nothing to do" ;;
  write/created)     ok "the MailDomain $domain created, with autojoin (read back)" ;;
  write/autojoin-on) ok "autojoin turned on for the MailDomain $domain (read back)" ;;
  write/unchanged)   ok "the MailDomain $domain already has autojoin (read back)" ;;
  *) die "unexpected answer from Messages ('$res'): $(printf '%s' "$out" | tail -3) (keep this output out of every record: a database error can name internal hosts)" ;;
esac
