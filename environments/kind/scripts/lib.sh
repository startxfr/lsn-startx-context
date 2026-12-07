#!/usr/bin/env bash
# Shared helpers of environments/kind. Source it, do not run it.
set -euo pipefail

KIND_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSIONS="$KIND_DIR/versions.yaml"
TLS_DIR="${TLS_DIR:-$KIND_DIR/.tls}"   # generated certificates, git-ignored, never committed

# v <yq path> : value from versions.yaml
v() { yq -r "$1" "$VERSIONS"; }

CLUSTER="${KIND_CLUSTER:-$(v .cluster.name)}"
CONTEXT="kind-$CLUSTER"
DOMAIN="$(v .domain)"
REG_NAME="$(v .registry.name)"
REG_PORT="$(v .registry.hostPort)"

# docker, or podman when docker is absent. kind finds the provider by itself;
# set KIND_EXPERIMENTAL_PROVIDER=podman to force podman.
CTR="${CONTAINER:-$(command -v docker >/dev/null 2>&1 && echo docker || echo podman)}"

info() { printf '[kind-env] %s\n' "$*"; }
ok()   { printf '[kind-env] ok: %s\n' "$*"; }
warn() { printf '[kind-env] warning: %s\n' "$*" >&2; }
die()  { printf '[kind-env] error: %s\n' "$*" >&2; exit 1; }

need() { local c; for c in "$@"; do command -v "$c" >/dev/null 2>&1 || die "missing command: $c (run: make doctor)"; done; }

kc() { kubectl --context "$CONTEXT" "$@"; }
