#!/usr/bin/env bash
# Check that this workstation can run the kind environment, and print the exact fix for each problem.
# Read-only: it changes nothing.
#
# Usage: doctor.sh [--bare]
#   --bare   requirements of `make up-bare` only (no ingress, no TLS, no ports 80/443)
# Exit status: 0 when no error (warnings allowed), 1 otherwise.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

bare=0; [[ "${1:-}" == "--bare" ]] && bare=1
errors=0; warnings=0
fail() { printf '  FAIL  %s\n        fix: %s\n' "$1" "$2"; errors=$((errors + 1)); }
warning() { printf '  WARN  %s\n        hint: %s\n' "$1" "$2"; warnings=$((warnings + 1)); }
pass() { printf '  ok    %s\n' "$1"; }

echo "== tools"
tools=(kind kubectl yq jq curl)
((bare)) || tools+=(helm helmfile mkcert openssl)
for c in "${tools[@]}"; do
  if command -v "$c" >/dev/null 2>&1; then pass "$c"
  else
    case "$c" in
      mkcert) fail "mkcert is missing" "install mkcert $(v .mkcert.version) (https://github.com/FiloSottile/mkcert/releases), then 'mkcert -install' once" ;;
      *) fail "$c is missing" "install $c" ;;
    esac
  fi
done
if command -v "$CTR" >/dev/null 2>&1 || command -v podman >/dev/null 2>&1; then pass "container runtime: $CTR"
else fail "no container runtime" "install docker or podman"; fi

if command -v kind >/dev/null 2>&1; then
  have="$(kind version | awk '{print $2}')"; want="$(v .kind.version)"
  if [[ "$(printf '%s\n%s\n' "$want" "$have" | sort -V | head -1)" == "$want" ]]; then pass "kind $have (>= $want)"
  else fail "kind $have is older than $want" "upgrade kind to $want or later"; fi
fi

echo "== runtime"
rootless=0
if [[ "$CTR" == podman || "$(command -v "$CTR" 2>/dev/null && "$CTR" --version 2>&1 | grep -ci podman || true)" != 0 ]]; then
  if command -v podman >/dev/null 2>&1; then
    [[ "$(podman info --format '{{.Host.Security.Rootless}}' 2>/dev/null)" == true ]] && rootless=1
  fi
fi
((rootless)) && info "podman is rootless" || info "container runtime runs as root, or is docker"

if ((rootless)); then
  # controllers delegated to the user manager, and those available in the cgroup of this very shell
  # (a shell started from a desktop application, app.slice, often only has memory and pids)
  has() { local c; for c in cpu cpuset io memory pids; do [[ " $1 " == *" $c "* ]] || printf '%s ' "$c"; done; }
  ctrl_user="$(cat "/sys/fs/cgroup/user.slice/user-$(id -u).slice/user@$(id -u).service/cgroup.controllers" 2>/dev/null || true)"
  ctrl_here="$(cat "/sys/fs/cgroup$(cut -d: -f3 /proc/self/cgroup)/cgroup.controllers" 2>/dev/null || true)"
  miss_user="$(has "$ctrl_user")"; miss_here="$(has "$ctrl_here")"
  if [[ -z "$miss_user" && -z "$miss_here" ]]; then pass "cgroup v2 controllers available to this shell"
  elif [[ -z "$miss_user" ]]; then
    warning "this shell lacks the cgroup controllers [${miss_here% }] that the user manager delegates (have: ${ctrl_here:-none})" \
      "cluster.sh creates the cluster in a delegated systemd scope; or run from a terminal outside the desktop application"
  else
    fail "rootless kind needs the cgroup controllers [${miss_user% }] delegated (have: ${ctrl_user:-none})" \
      "as root: mkdir -p /etc/systemd/system/user@.service.d && printf '[Service]\nDelegate=cpu cpuset io memory pids\n' > /etc/systemd/system/user@.service.d/delegate.conf && systemctl daemon-reload, then log out and in (or reboot: a lingering session keeps the old user manager)"
  fi
fi

# inotify limits (kind known issues): too low, pods such as ingress-nginx crash with "too many open files"
echo "== inotify"
# the fix writes only the settings that are below their target, at the target value: never lowers one
inotify_conf=""
for kv in max_user_instances:512 max_user_watches:524288; do
  k="${kv%%:*}"; want="${kv##*:}"
  (($(sysctl -n "fs.inotify.$k" 2>/dev/null || echo 0) >= want)) || inotify_conf+="fs.inotify.$k = $want\\n"
done
for kv in max_user_instances:512 max_user_watches:524288; do
  k="${kv%%:*}"; want="${kv##*:}"
  have="$(sysctl -n "fs.inotify.$k" 2>/dev/null || echo 0)"
  if ((have >= want)); then pass "fs.inotify.$k=$have (>= $want)"
  else fail "fs.inotify.$k=$have is below $want (pods crash with 'too many open files')" \
    "as root: printf '$inotify_conf' > /etc/sysctl.d/99-inotify.conf && sysctl --system"; fi
done

if ! ((bare)); then
  echo "== ports 80 and 443"
  first="$(sysctl -n net.ipv4.ip_unprivileged_port_start 2>/dev/null || echo 1024)"
  if ((rootless || EUID != 0)) && ((first > 80)); then
    if ((rootless)); then
      fail "rootless podman cannot bind host ports 80 and 443 (net.ipv4.ip_unprivileged_port_start=$first)" \
        "as root: echo 'net.ipv4.ip_unprivileged_port_start=80' > /etc/sysctl.d/99-unprivileged-ports.conf && sysctl --system"
    fi
  else pass "host ports 80 and 443 can be bound"; fi
  for p in 80 443; do
    if ss -ltn "( sport = :$p )" 2>/dev/null | grep -q LISTEN; then
      owner="$("$CTR" ps --format '{{.Names}}' --filter "publish=$p" 2>/dev/null | head -1 || true)"
      if [[ -z "$owner" ]] && "$CTR" ps --format '{{.Names}}' 2>/dev/null | grep -qx "${CLUSTER}-control-plane"; then owner="${CLUSTER}-control-plane"; fi
      if [[ "$owner" == "${CLUSTER}-control-plane" ]]; then pass "port $p is used by this environment (cluster $CLUSTER)"
      else fail "host port $p is already in use${owner:+ by container $owner}" "stop what listens on port $p (ss -ltnp 'sport = :$p')"; fi
    fi
  done
fi

echo "== resources"
avail_mb="$(awk '/MemAvailable/ {printf "%d", $2/1024}' /proc/meminfo)"
need_mb=$((bare ? 2000 : 10000))
if ((avail_mb >= need_mb)); then pass "memory available: ${avail_mb} MB (>= ${need_mb} MB)"
else warning "only ${avail_mb} MB of memory available, ${need_mb} MB recommended" "close applications; the full stack (dev-backend, Docs, Drive, Messages with its OpenSearch) needs about 9 GB for the kind node (measured 2026-12-09), so a machine with 16 GB of RAM; Docs alone needs about 6 GB"; fi
swap_total="$(awk '/SwapTotal/ {print $2}' /proc/meminfo)"; swap_free="$(awk '/SwapFree/ {print $2}' /proc/meminfo)"
if ((swap_total > 0 && swap_free * 10 < swap_total)); then warning "swap is almost full" "free memory before starting, or the machine may freeze"; fi
free_gb="$(df -BG --output=avail "${HOME}" | tail -1 | tr -dc 0-9)"
if ((free_gb >= 10)); then pass "disk available in \$HOME: ${free_gb} GB"
else warning "only ${free_gb} GB free on the disk of \$HOME" "images need about 8 GB; run '$CTR system prune' if needed"; fi

echo "== state"
if command -v kind >/dev/null 2>&1; then
  if kind get clusters 2>/dev/null | grep -qx "$CLUSTER"; then info "cluster '$CLUSTER' exists (context $CONTEXT)"; else info "cluster '$CLUSTER' does not exist yet"; fi
fi

echo
if ((errors)); then echo "doctor: $errors error(s), $warnings warning(s): fix the errors above."; exit 1; fi
echo "doctor: no error, $warnings warning(s)."
