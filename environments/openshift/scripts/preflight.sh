#!/usr/bin/env bash
# Read-only checks of an OpenShift cluster before the platform baseline (WP-0003). Changes nothing.
#
# Usage: KUBECONFIG=<path> preflight.sh [--expect 4.22] [--arch-size 16:55]     (KUBECONFIG is required, never the personal ~/.kube/config)
#   --expect X.Y     expected OpenShift minor (default 4.22)
#   --arch-size C:G  minimum allocatable vCPU and GiB of memory of the node (default 15:55, see WP-0003 sizing)
#
# Safety:
#   - Only `get`, `describe`, `api-resources`, `version`, `whoami` and `auth can-i` are ever run: every
#     call goes through ro(), which refuses anything else, any call naming Secrets, and `--raw`.
#   - The kubeconfig is read from $KUBECONFIG, which must be set: the personal ~/.kube/config (customer clusters) is refused, and the server is printed first.
#     It must stay outside every Git
#     repository; its path is never printed or written. Credentials are never printed.
#   - It refuses a cluster that is not OpenShift (for example the kind cluster).
#   - What needs a write is listed at the end as "not tested".
set -uo pipefail

EXPECT=4.22; MIN_CPU=15; MIN_MEM=55
while (($#)); do
  case "$1" in
    --expect) EXPECT="${2:?}"; shift ;;
    --arch-size) MIN_CPU="${2%%:*}"; MIN_MEM="${2##*:}"; shift ;;
    -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
  shift
done

die()  { printf '[preflight] error: %s\n' "$*" >&2; exit 1; }
CLI="${OC:-$(command -v oc || command -v kubectl || true)}"
[[ -n "$CLI" ]] || die "neither oc nor kubectl found"
command -v jq >/dev/null || die "jq is required"

# the kubeconfig must stay outside every Git repository
[[ -n "${KUBECONFIG:-}" ]] || die "KUBECONFIG is not set: set KUBECONFIG=<path> for this command only (the personal ~/.kube/config is never used)"
personal="$(readlink -f "$HOME/.kube/config" 2>/dev/null || echo "$HOME/.kube/config")"
IFS=: read -ra kcs <<<"$KUBECONFIG"
for p in "${kcs[@]}"; do
  [[ "$(readlink -f "$p" 2>/dev/null || echo "$p")" != "$personal" ]] || die "KUBECONFIG is, or includes, the personal ~/.kube/config (customer clusters): refused, use the kubeconfig of the cluster to check"
done
kcfg="${KUBECONFIG%%:*}"
[[ -f "$kcfg" ]] || die "no kubeconfig file: set KUBECONFIG=<path> for this command only"
kdir="$(cd "$(dirname "$kcfg")" && pwd)"
if git -C "$kdir" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  die "the kubeconfig is inside a Git repository: move it out first (it must never be committed)"
fi

# which cluster is about to be read, before anything else (the output of this script is pasted between sessions)
if [[ "$(basename "$CLI")" == oc ]]; then server="$("$CLI" whoami --show-server 2>/dev/null || true)"; else server="$("$CLI" config view --minify -o jsonpath='{.clusters[0].cluster.server}' 2>/dev/null || true)"; fi
printf '[preflight] cluster: %s\n' "${server:-unknown (no answer)}"

# Secrets are never read, even read-only: refuse any get/describe that names them (secret, secrets,
# secret.v1, secrets/name, a comma list containing them) and every --raw call.
refuse_secrets() {
  local a x
  for a in "$@"; do
    [[ "$a" == --raw* ]] && die "refused (raw API access): $*"
    [[ "$a" == -* ]] && continue
    for x in ${a//,/ }; do
      x="${x%%/*}"; x="${x%%.*}"
      [[ "${x,,}" == secret || "${x,,}" == secrets ]] && die "refused (Secrets are never read): $*"
    done
  done
}
ro() {
  case "$1" in
    get|describe) refuse_secrets "$@"; "$CLI" "$@" ;;
    api-resources|api-versions|version|whoami) "$CLI" "$@" ;;
    auth) [[ "${2:-}" == can-i ]] || die "refused (not read-only): $*"; "$CLI" "$@" ;;
    *) die "refused (not read-only): $*" ;;
  esac
}
# j <get args...>: JSON of a resource, {} when it does not exist or is not readable
j() { ro get "$@" -o json 2>/dev/null || echo '{}'; }

warns=0; fails=0
sec()  { printf '\n== %s\n' "$*"; }
ok()   { printf '  ok    %s\n' "$*"; }
info() { printf '  info  %s\n' "$*"; }
warn() { printf '  WARN  %s\n' "$*"; warns=$((warns + 1)); }
bad()  { printf '  FAIL  %s\n' "$*"; fails=$((fails + 1)); }
mask() { sed -E 's#//[^@/ ]+@#//***@#g'; }

cv="$(j clusterversion.config.openshift.io version)"
[[ "$(jq -r '.metadata.name // empty' <<<"$cv")" == version ]] || die "this does not look like an OpenShift cluster (no ClusterVersion): wrong KUBECONFIG?"

# 1. version
sec "cluster version"
ver="$(jq -r '.status.desired.version // "?"' <<<"$cv")"
chan="$(jq -r '.spec.channel // "(none)"' <<<"$cv")"
if [[ "$ver" == "$EXPECT".* ]]; then ok "OpenShift $ver (expected $EXPECT)"; else bad "OpenShift $ver, expected $EXPECT"; fi
info "channel: $chan"
for c in Available Progressing Failing; do
  st="$(jq -r --arg c "$c" '.status.conditions[]? | select(.type==$c) | .status' <<<"$cv")"
  case "$c:$st" in
    Available:True|Progressing:False|Failing:False) ok "ClusterVersion $c=$st" ;;
    *) warn "ClusterVersion $c=${st:-?}" ;;
  esac
done
created="$(jq -r '.metadata.creationTimestamp // empty' <<<"$cv")"
if [[ -n "$created" ]]; then
  age_h=$(( ($(date -u +%s) - $(date -u -d "$created" +%s)) / 3600 ))
  if ((age_h < 26)); then warn "cluster is ${age_h} h old: keep it running during the first 24 h (first certificate rotation)"; else info "cluster age: $((age_h / 24)) days"; fi
fi
info "operators not Available or Degraded:"
ro get clusteroperators.config.openshift.io --no-headers 2>/dev/null | awk '$3 != "True" || $5 == "True" {print "        " $1 " available=" $3 " degraded=" $5}' | head -10
who="$(ro whoami 2>/dev/null || echo '?')"
if [[ "$(ro auth can-i '*' '*' 2>/dev/null)" == yes ]]; then ok "user $who can do everything (cluster-admin)"; else warn "user $who is not cluster-admin"; fi

# 2. topology, node, capacity
sec "topology, node, capacity"
infra="$(j infrastructure.config.openshift.io cluster)"
plat="$(jq -r '.status.platformStatus.type // "?"' <<<"$infra")"
region="$(jq -r '.status.platformStatus.aws.region // .status.platformStatus.type // "?"' <<<"$infra")"
cp_topo="$(jq -r '.status.controlPlaneTopology // "?"' <<<"$infra")"
inf_topo="$(jq -r '.status.infrastructureTopology // "?"' <<<"$infra")"
info "platform: $plat, region: $region, controlPlaneTopology=$cp_topo, infrastructureTopology=$inf_topo"
nodes="$(j nodes)"
n="$(jq '.items | length' <<<"$nodes")"
if [[ "$cp_topo" == SingleReplica && "$n" == 1 ]]; then ok "single-node topology, 1 node"; else info "$n node(s); SingleReplica expected on SNO (controlPlaneTopology=$cp_topo)"; fi
jq -r '.items[] | "  info  node \(.metadata.name | split(".")[0]): roles=\([.metadata.labels | keys[] | select(startswith("node-role.kubernetes.io/")) | sub("node-role.kubernetes.io/";"")] | join(",")) type=\(.metadata.labels["node.kubernetes.io/instance-type"] // "?") zone=\(.metadata.labels["topology.kubernetes.io/zone"] // "?") kubelet=\(.status.nodeInfo.kubeletVersion) os=\(.status.nodeInfo.osImage)"' <<<"$nodes"
notready="$(jq -r '[.items[] | select(([.status.conditions[]? | select(.type=="Ready")][0].status) != "True")] | length' <<<"$nodes")"
if [[ "$notready" == 0 ]]; then ok "all nodes Ready"; else bad "$notready node(s) not Ready"; fi
cpu="$(jq -r '[.items[].status.allocatable.cpu | if endswith("m") then (rtrimstr("m")|tonumber/1000) else tonumber end] | add // 0' <<<"$nodes")"
memki="$(jq -r '[.items[].status.allocatable.memory | rtrimstr("Ki") | tonumber] | add // 0' <<<"$nodes")"
memgi=$(( ${memki%.*} / 1048576 ))
info "allocatable: ${cpu} vCPU, ${memgi} GiB memory"
if awk -v a="$cpu" -v m="$MIN_CPU" 'BEGIN{exit !(a>=m)}'; then ok "vCPU >= $MIN_CPU"; else warn "only $cpu vCPU allocatable, WP-0003 sizing needs about $MIN_CPU or more"; fi
if ((memgi >= MIN_MEM)); then ok "memory >= $MIN_MEM GiB"; else warn "only $memgi GiB allocatable, WP-0003 sizing needs about $MIN_MEM GiB or more"; fi
mach="$(j machines.machine.openshift.io -n openshift-machine-api)"
jq -r '.items[]? | .spec.providerSpec.value.blockDevices[]?.ebs | "  info  root volume: \(.volumeSize) GiB \(.volumeType) iops=\(.iops // "default")"' <<<"$mach" 2>/dev/null | head -3

# 3. storage
sec "storage"
sc="$(j storageclasses.storage.k8s.io)"
ndef="$(jq '[.items[] | select(.metadata.annotations["storageclass.kubernetes.io/is-default-class"]=="true")] | length' <<<"$sc")"
jq -r '.items[] | "  info  StorageClass \(.metadata.name)\(if .metadata.annotations["storageclass.kubernetes.io/is-default-class"]=="true" then " (default)" else "" end): provisioner=\(.provisioner) expansion=\(.allowVolumeExpansion // false) binding=\(.volumeBindingMode)"' <<<"$sc"
case "$ndef" in 1) ok "one default StorageClass" ;; 0) bad "no default StorageClass" ;; *) warn "$ndef default StorageClasses" ;; esac
jq -e '.items[] | select(.metadata.annotations["storageclass.kubernetes.io/is-default-class"]=="true" and .allowVolumeExpansion==true)' <<<"$sc" >/dev/null 2>&1 || warn "the default StorageClass does not allow volume expansion"

# 4. catalogs and packages
sec "OperatorHub catalogs"
oh="$(j operatorhubs.config.openshift.io cluster)"
[[ "$(jq -r '.spec.disableAllDefaultSources // false' <<<"$oh")" == true ]] && warn "all default sources are disabled in OperatorHub" || ok "default sources enabled"
cs="$(j catalogsources.operators.coreos.com -n openshift-marketplace)"
jq -r '.items[] | "\(.metadata.name)\t\(.status.connectionState.lastObservedState // "?")\t\(.spec.sourceType // "?")"' <<<"$cs" | while IFS=$'\t' read -r name state kind; do
  if [[ "$state" == READY ]]; then ok "catalog $name READY ($kind)"; else warn "catalog $name is $state"; fi
done
for want in redhat-operators community-operators certified-operators; do
  jq -e --arg w "$want" '.items[] | select(.metadata.name==$w)' <<<"$cs" >/dev/null 2>&1 || warn "catalog $want is missing"
done
sec "packages of ADR-0010 in the catalogs (channels and current versions, to pin the Subscriptions)"
pm="$(j packagemanifests.packages.operators.coreos.com -n openshift-marketplace)"
# the packages of ADR-0010, by exact name (a regex also matched dozens of unrelated channels, e.g. redis-enterprise)
re='^(cloudnative-pg|rhbk-operator|openshift-cert-manager-operator|metallb-operator|openshift-external-secrets-operator|lvms-operator|odf-operator)$'
re_hint='keycloak|cert-manager|cloudnative|cnpg|opensearch|valkey|redis|metallb|external-secrets'
jq -r --arg re "$re" '.items[] | select(.metadata.name|test($re)) | "  \(.metadata.name)  [\(.status.catalogSource)]  default=\(.status.defaultChannel // "?")\n" + ([.status.channels[]? | "        channel \(.name): \(.currentCSV)"] | join("\n"))' <<<"$pm"
info "other packages with a related name (not pinned): $(jq -r --arg re "$re_hint" --arg x "$re" '[.items[] | select((.metadata.name|test($re)) and (.metadata.name|test($x)|not)) | "\(.metadata.name)[\(.status.catalogSource)]"] | join(" ")' <<<"$pm")"
[[ "$(jq '[.items[] | select(.metadata.name|test($re))] | length' --arg re "$re" <<<"$pm" 2>/dev/null)" == 0 ]] && warn "none of the expected packages is in the catalogs (disconnected? still syncing?)"

sec "install modes of the packages (which OperatorGroup each channel allows)"
jq -r --arg re "$re" '.items[] | select(.metadata.name|test($re)) | .metadata.name as $n | .status.channels[]? | "  \($n) channel \(.name): \([.currentCSVDesc.installModes[]? | select(.supported==true) | .type] | join(",") | if .=="" then "(not reported)" else . end)"' <<<"$pm"
# RHBK: AllNamespaces in openshift-operators is preferred; otherwise one Subscription per platform namespace (OwnNamespace)
rhbk_ch="$(sed -n 's/^ *channel: *\([^ #]*\).*/\1/p' "$(dirname "${BASH_SOURCE[0]}")/../subscriptions/rhbk.yaml" 2>/dev/null | head -1)"
modes="$(jq -r --arg ch "${rhbk_ch:-}" '.items[]? | select(.metadata.name=="rhbk-operator") | (.status.channels[]? | select(.name==$ch or ($ch=="" and .name==.name))) | [.currentCSVDesc.installModes[]? | select(.supported==true) | .type] | join(",")' <<<"$pm" | head -1)"
if [[ -z "$modes" ]]; then info "rhbk-operator${rhbk_ch:+ channel $rhbk_ch}: install modes not found (package or channel missing)"
elif [[ ",$modes," == *,AllNamespaces,* ]]; then ok "rhbk-operator channel ${rhbk_ch:-?} supports AllNamespaces: install it once in openshift-operators (preferred); modes: $modes"
else info "rhbk-operator channel ${rhbk_ch:-?} does not support AllNamespaces (modes: $modes): one Subscription per platform namespace, OwnNamespace (lasuite-dev on the SNO)"; fi

# 5. router and ingress
sec "router and ingress domain"
ing="$(j ingresses.config.openshift.io cluster)"
dom="$(jq -r '.spec.domain // empty' <<<"$ing")"
[[ -n "$dom" ]] && ok "apps domain: $dom" || bad "no ingress domain"
ic="$(j ingresscontrollers.operator.openshift.io default -n openshift-ingress-operator)"
jq -r '"  info  default IngressController: replicas=\(.status.availableReplicas // 0) publishing=\(.status.endpointPublishingStrategy.type // "?") scope=\(.status.endpointPublishingStrategy.loadBalancer.scope // "-") awsLB=\(.status.endpointPublishingStrategy.loadBalancer.providerParameters.aws.type // "-") defaultCertificate=\(.spec.defaultCertificate.name // "(router-ca generated)")"' <<<"$ic"
[[ "$(jq -r '[.status.conditions[]? | select(.type=="Available")][0].status // "?"' <<<"$ic")" == True ]] && ok "IngressController Available" || warn "IngressController not Available"
svc="$(j service router-default -n openshift-ingress)"
jq -r '"  info  router-default Service: type=\(.spec.type // "?") externalTrafficPolicy=\(.spec.externalTrafficPolicy // "-") lb-type-annotation=\(.metadata.annotations["service.beta.kubernetes.io/aws-load-balancer-type"] // "-") hostname=\(if (.status.loadBalancer.ingress[0].hostname // "") == "" then "none" else "set" end)"' <<<"$svc"
if [[ -n "$dom" ]]; then
  if getent hosts "preflight-probe.$dom" >/dev/null 2>&1; then ok "wildcard DNS resolves from this workstation (*.$dom)"; else warn "*.$dom does not resolve from this workstation yet (DNS propagation?)"; fi
fi

# 6. proxy
sec "cluster-wide proxy"
px="$(j proxies.config.openshift.io cluster)"
for k in httpProxy httpsProxy noProxy; do
  val="$(jq -r --arg k "$k" '.spec[$k] // empty' <<<"$px" | mask)"
  [[ -n "$val" ]] && info "proxy $k: ${val:0:120}" || info "proxy $k: not set"
done
[[ -n "$(jq -r '.spec.trustedCA.name // empty' <<<"$px")" ]] && info "proxy trustedCA: configured" || ok "no cluster-wide proxy trust bundle"

# 7. network and LoadBalancer feasibility
sec "network, LoadBalancer and MetalLB feasibility"
net="$(j networks.config.openshift.io cluster)"
info "network: $(jq -r '.status.networkType // "?"' <<<"$net"), pods $(jq -r '[.status.clusterNetwork[]?.cidr] | join(",")' <<<"$net"), services $(jq -r '.status.serviceNetwork | join(",")' <<<"$net")"
info "node address(es): $(jq -r '[.items[].status.addresses[]? | select(.type=="InternalIP") | .address] | join(",")' <<<"$nodes")"
case "$plat" in
  AWS|Azure|GCP|IBMCloud|AlibabaCloud)
    info "platform $plat: MetalLB L2 is NOT possible here (a VPC does not forward ARP/NDP and gives no spare IPs in the node subnet); this is expected, not a failure"
    info "the LoadBalancer for port 25 on this platform is the cloud one: a Service of type LoadBalancer (AWS: NLB), see README, decision for lsn-main" ;;
  BareMetal|VSphere|OpenStack|None|Nutanix)
    ok "platform $plat: MetalLB L2 is possible if free IPs exist in the node subnet ($(jq -r '[.items[].status.addresses[]? | select(.type=="InternalIP") | .address] | join(",")' <<<"$nodes"))" ;;
  *) warn "platform $plat: unknown, check MetalLB feasibility by hand" ;;
esac
info "existing LoadBalancer Services: $(ro get services -A --no-headers 2>/dev/null | awk '$3=="LoadBalancer"{print $1"/"$2}' | tr '\n' ' ')"

# 8. monitoring, OLM, tuning
sec "monitoring, OLM, node tuning"
mon="$(j configmap cluster-monitoring-config -n openshift-monitoring)"
if [[ "$(jq -r '.data["config.yaml"] // ""' <<<"$mon")" == *"enableUserWorkload: true"* ]]; then ok "user workload monitoring enabled"; else info "user workload monitoring not enabled yet (WP-0003 task); an existing cluster-monitoring-config must be merged, never overwritten"; fi
[[ "$(jq -r '.data["config.yaml"] // ""' <<<"$mon")" != "" ]] && info "cluster-monitoring-config exists: $(jq -r '.data["config.yaml"]' <<<"$mon" | wc -l) line(s)"
subs="$(j subscriptions.operators.coreos.com -A)"
info "Subscriptions installed: $(jq -r '[.items[] | "\(.metadata.namespace)/\(.metadata.name)"] | join(" ")' <<<"$subs")"
ro api-resources --api-group=olm.operatorframework.io --no-headers 2>/dev/null | grep -q clusterextensions && info "OLM v1 API (ClusterExtension) is present" || info "OLM v1 API not served"
info "Tuned objects: $(ro get tuneds.tuned.openshift.io -n openshift-cluster-node-tuning-operator --no-headers 2>/dev/null | awk '{print $1}' | tr '\n' ' ')"

sec "not tested here (needs a write or a pod)"
cat <<'EOF'
  - the value of vm.max_map_count on the node (needs a debug pod)
  - outbound port 25 (EC2 blocks it by default) and inbound SMTP through a LoadBalancer Service
  - the external S3: bucket, CORS, reachability from a browser
  - the image registry state and the pull of a test image
EOF

printf '\npreflight: %d failure(s), %d warning(s). Nothing was changed on the cluster.\n' "$fails" "$warns"
((fails == 0))
