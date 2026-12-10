# Local kind environment

Local Kubernetes test environment for La Suite numérique, built in
[WP-0001](../../docs/wp/WP-0001-local-kind-environment.md) following
[ADR-0006](../../docs/adr/ADR-0006-local-kind-test-environment.md).
`lsn-operator` uses the same pinned node image (`versions.yaml`, `.cluster.nodeImage`), but its e2e tests
run on their own cluster `lsn-operator-e2e`, which they delete: they never touch the `lsn` cluster.
Images are loaded through the local registry, because `kind load docker-image` fails with rootless
podman (fuse-overlayfs snapshotter).

**Development only.** Every credential in this directory is a well-known throwaway value.
Never reuse them elsewhere, never expose this cluster.

> Status: `make up` runs end to end with rootless podman on RHEL 9 (2026-12-08); login and collaborative
> editing were checked in a browser ([WP-0001](../../docs/wp/WP-0001-local-kind-environment.md), done).

## Quick start

```bash
cd environments/kind
make doctor      # read-only: tells you what is missing and the exact fix
make up          # cluster, registry, ingress-nginx, mkcert TLS, dev-backend, Docs, Drive, Messages
make urls        # addresses and logins
make down        # delete everything
```

| Target | What it does |
|---|---|
| `make doctor` | Checks tools, resources, ports and cgroups. Changes nothing. `DOCTOR_ARGS=--bare` for `up-bare` |
| `make up` | Full environment: Docs, Drive and Messages. The kind node takes about **9 GB** of RAM (measured 2026-12-09: 6.3 GB with Docs and Drive, 8.9 GB with Messages and its OpenSearch); keep **16 GB** of RAM on the machine, `make doctor` warns below 10 GB available |
| `make up-bare` | Cluster and local registry only: no ingress, no TLS, no ports 80/443, about 2 GB. For operator e2e tests |
| `make tls` | Re-create the mkcert certificate, its Secret and the `certifi` ConfigMap |
| `make status` | Nodes and pods that are not completed |
| `make urls` | Addresses and logins |
| `make down` | Delete the cluster and the registry |
| `make versions` | Show the pinned versions |

`KIND_CLUSTER` (default `lsn`) changes the cluster name; the kubectl context is `kind-<name>`.

## Start from scratch

```bash
cd environments/kind
make down          # delete the cluster and the registry
make doctor        # read-only: memory, ports, cgroups
make up            # or make up-bare
```

`make down` removes:

- the kind cluster `KIND_CLUSTER` (default `lsn`): its node container `lsn-control-plane`, with every
  pod, volume and Secret in it, and the kubectl context `kind-lsn` from `~/.kube/config` (kind does it);
- the container `kind-registry`, so **the images pushed to `localhost:5001` are gone**: the next `make up`
  pulls the chart images again, and an image you built and pushed there must be pushed again. The anonymous
  volume of the registry stays behind, usually empty (`podman volume ls`; remove it by name, and do not run
  `podman volume prune` when other stacks keep data in volumes).

It keeps, on purpose or by limit:

- `.tls/`, the mkcert certificate (git-ignored): delete the folder to get a new one;
- the mkcert root CA in your trust stores, the Helm repositories of your user configuration, and the images
  that podman still holds, which make the next start faster (an image that was pruned is pulled again,
  `kindest/node` is about 1 GB);
- everything that is not this environment: the cluster `lsn-operator-e2e` (the operator's e2e tests create
  and delete it themselves), the containers of other stacks, and the kubeconfigs of other clusters.

Check the result:

```bash
kind get clusters                                  # no lsn
podman ps -a --format '{{.Names}}\t{{.Status}}'    # no lsn-control-plane, no kind-registry
kubectl config get-contexts -o name | grep kind-lsn   # nothing
free -h                                            # memory released
```

## What you get

| Service | Address | Login |
|---|---|---|
| Docs | https://docs.127.0.0.1.nip.io | `docs` / `docs` (Keycloak realm `docs`) |
| Drive | https://drive.127.0.0.1.nip.io | `docs` / `docs` (the same realm, client `drive`) |
| Messages | https://messages.127.0.0.1.nip.io | `docs` / `docs` (the same realm, client `messages`); inbound mail by port-forward, see below |
| Keycloak admin | https://docs-keycloak.127.0.0.1.nip.io | `admin` / `pass` |
| Local registry | `localhost:5001` from the host, `kind-registry:5000` in the cluster | none, plain HTTP |

Backends in namespace `lasuite-dev` (the platform namespace of the dev layout, [ADR-0021](../../docs/adr/ADR-0021-dev-environment-naming.md); the apps are in `lasuite-dev-docs`, `lasuite-dev-drive` and `lasuite-dev-messages`) (connection details also in the ConfigMap
`lsn-kind-connections`, [manifests/connections.yaml](manifests/connections.yaml)):

| Service | Host (in cluster) | Port | User / password | Notes |
|---|---|---|---|---|
| PostgreSQL | `postgresql-dev-backend-postgres.lasuite-dev.svc.cluster.local` | 5432 | `dinum` / `pass` | databases `dinum` (Docs), `yhub`, `drive` and `messages` |
| Redis | `redis-dev-backend-redis.lasuite-dev.svc.cluster.local` | 6379 | `user` / `pass` | db 1 Docs, db 2 yhub, db 3 Drive, db 4 Messages |
| MinIO (S3) | `http://minio-dev-backend-minio.lasuite-dev.svc.cluster.local:9000` | 9000 | `dinum` / `password` | buckets `docs-media-storage`, `drive-media-storage`, `messages-storage`; kind only, an embedded S3 is not allowed in production (ADR-0010) |
| Keycloak | `https://docs-keycloak.127.0.0.1.nip.io` | 443 | `admin` / `pass` | realm `docs`, client `docs` |

## How it works

- `versions.yaml` is the single source of every pin: kind, node image (tag and digest), registry,
  mkcert, chart versions, Docs image tag, domain. Change versions there only.
- `kind-config.yaml`: one control-plane node labelled `ingress-ready`, ports 80/443 published on
  127.0.0.1, containerd configured with `certs.d` so that the local registry works.
- `scripts/cluster.sh`: registry container, cluster, registry wiring (`local-registry-hosting`
  ConfigMap) and the CoreDNS rewrite that makes `*.127.0.0.1.nip.io` resolve to the ingress controller
  inside the cluster (otherwise `127.0.0.1` would be the pod itself).
- `scripts/tls.sh`: mkcert wildcard certificate in `.tls/` (git-ignored, never committed), the ingress
  default certificate Secret, and the `certifi` ConfigMap (Python CA bundle plus the mkcert root CA)
  that Docs mounts in `/cert/cacert.pem` so that no TLS verification is turned off.
- **Drive** (WP-0005): the STARTX chart of `lsn-drive` `devel`, published as OCI on `quay.io/startx_lsn/charts/drive`, pinned by version and digest in `versions.yaml` (`drive.startx`),
  `make up DRIVE_CHART=<absolute path of lsn-drive/src/helm/drive>` beats it for chart development. Its database `drive`, its bucket `drive-media-storage` and its Keycloak client `drive` (realm `docs`) are
  made by the three Jobs of [manifests/drive-prereqs.yaml](manifests/drive-prereqs.yaml), applied by the presync hooks of its release. The media proxy of the chart serves `/media/` and `/media/preview/`;
  the browser uploads to MinIO at its public name (`AWS_S3_DOMAIN_REPLACE`, the domain is part of the signature).
- **Messages** (WP-0006): the STARTX chart of `lsn-messages` `devel`, published as OCI on `quay.io/startx_lsn/charts/messages`, pinned by version and digest in `versions.yaml` (`messages.startx`), and its three
  images by digest (`messages.images`: the backend is the STARTX build `quay.io/startx_lsn/messages-backend`, the frontend and pymta the upstream `main` images). `make up MESSAGES_CHART=<absolute path of lsn-messages/src/helm/messages>`
  beats the published chart. Its database `messages`, its bucket `messages-storage` and its Keycloak client `messages` (realm `docs`) are made by the Jobs of [manifests/messages-prereqs.yaml](manifests/messages-prereqs.yaml), applied by the
  presync hooks of its release, which also starts a **small OpenSearch** in the namespace `lasuite-dev-messages` (one node, 512 MiB heap, no security plugin, only reachable in the cluster). To keep the workstation light: one worker pool plus
  the beat, no spam filter. There is no LoadBalancer on kind: the inbound SMTP server is reached with `kubectl --context kind-lsn -n lasuite-dev-messages port-forward svc/messages-pymta 2525:25`, then any SMTP client on `localhost:2525`
  (a mailbox must exist in the database: the domain `messages.127.0.0.1.nip.io`, created in a Django shell or by the admin).
  Memory (measured 2026-12-09 on the workstation, working sets): about **2.1 GiB** for the namespace `lasuite-dev-messages` (OpenSearch 0.9 GiB, backend 0.5, worker 0.36, beat 0.26, pymta 0.04, frontend 0.01),
  and the kind node container went from 6.3 to 8.9 GiB with Messages up. The finished Jobs of the release are deleted by a presync hook before each upgrade (their pod template cannot be patched); the Docs and Drive releases have the same hook, and a running Job is never deleted.
  The secrets are in the top-level `envVars` of `values/messages.yaml.gotmpl`, not under `backend`: the workers and the Jobs read the top-level ones, a pod reads only its own component's.
- **Docs chart source** (`docs.chartSource` in `versions.yaml`). `startx` (default): the chart of `lsn-docs` `devel`, published as OCI on
  `quay.io/startx_lsn/charts/docs` ([ADR-0015](../../docs/adr/ADR-0015-startx-artifact-registry.md), WP-0004), pinned by version
  (`docs.startx.version`) and pulled by digest (`docs.startx.digest`, accepted by helmfile), with the in-chart media proxy on (ADR-0013) and the
  ingress-nginx media annotations removed. The repository is public (anonymous `helm pull` checked). `upstream`: the released chart
  `docs.chart` from the upstream Pages repository, with the ingress-nginx annotation mode; set it in `versions.yaml`.
  The Docs **backend image** is set apart from the other three (`docs.images.backend` in `versions.yaml`, tag and digest in the tag, the chart has no digest field): the STARTX build `quay.io/startx_lsn/docs-backend`,
  upstream v6.1.1 plus the `SESSION_ENGINE` setting, so the values file sets `SESSION_ENGINE` (database sessions) and `OIDC_OP_URL` (the realm URL) by hand; frontend, y-provider and yhub stay on `docs.imageTag`.
  `make up DOCS_CHART=<absolute path of lsn-docs/src/helm/impress>` beats both, for chart development. To move to a new chart
  publication, copy the version and the digest from the summary of the "STARTX chart to Quay" run.
- The node container gets no pids limit (`scripts/cluster.sh`): podman gives 2048, and an ingress-nginx reload then fails with
  `pthread_create() failed (11: Resource temporarily unavailable)` and the controller stays unready. On an existing cluster:
  `podman update --pids-limit -1 lsn-control-plane`.
- `helmfile.yaml.gotmpl` and `values/`: ingress-nginx, then the four dev-backend releases (namespace `lasuite-dev`), then the
  `docs` chart. Values come from `lsn-docs/documentation/examples/helm/`, with pinned image tags.

## Shared setup with lsn-operator

| Need | Answer |
|---|---|
| Cluster and context | `lsn` / `kind-lsn` (`KIND_CLUSTER` to change) |
| Registry | `localhost:5001` (host) and `kind-registry:5000` (cluster), plain HTTP |
| Lightweight cluster for e2e | `make up-bare` |
| Ingress | ingress-nginx, class annotation not required (`watchIngressWithoutClass`) |
| Node image | `kindest/node` tag and digest in `versions.yaml` (`cluster.nodeImage`) |
| Backend connection details | table above and `manifests/connections.yaml` |
| Rootful docker (GitHub Actions) | supported: the scripts use `docker` when present, `podman` otherwise (`CONTAINER=` to force) |

## Workstation requirements

`make doctor` checks all of this and prints the fix:

- Tools: `kind`, `kubectl`, `helm`, `helmfile`, `yq`, `jq`, `curl`, `mkcert` (full mode), docker or podman.
- Memory: about 6 GB available for `make up`, about 2 GB for `make up-bare`. Disk: about 10 GB.
- Ports 80 and 443 on the host: with rootless podman, `net.ipv4.ip_unprivileged_port_start` must be
  80 or lower (`sudo sysctl -w net.ipv4.ip_unprivileged_port_start=80`, persist in
  `/etc/sysctl.d/`). Not needed for `up-bare`.
- Rootless cgroups v2: kind needs the `cpu cpuset io memory pids` controllers delegated to your user
  (systemd drop-in `Delegate=cpu cpuset io memory pids` on `user@.service`, then log in again).
- inotify: `fs.inotify.max_user_instances` at least 512 (default 128 on RHEL); below it, pods such
  as ingress-nginx crash with `too many open files`. Persist it in `/etc/sysctl.d/99-inotify.conf`.
- mkcert: install it, then run `mkcert -install` once. That adds a local CA to your system and browser
  trust stores: do it knowingly.

## Troubleshooting

- `make doctor` first. Most failures are one of its checks.
- Pods `Pending` or killed: not enough memory; use `make up-bare`, or free RAM and swap.
- The browser warns about the certificate: `mkcert -install` was not run, or Firefox was started before.
- `docs.127.0.0.1.nip.io` does not resolve: your DNS blocks `nip.io` answers pointing to 127.0.0.1
  (DNS rebinding protection). Add the names to `/etc/hosts` or use a resolver that allows them.
- Login loop or `SSL: CERTIFICATE_VERIFY_FAILED` in the backend: the `certifi` ConfigMap is missing or
  stale: `make tls`, then restart the Docs pods.
- `kind create` fails with `requires setting systemd property "Delegate=yes"` although `make doctor`
  passes: the shell runs in a cgroup without the delegated controllers (a terminal of VS Code or another
  desktop application, in `app.slice`). `scripts/cluster.sh` then creates the cluster in a delegated
  `systemd-run --user --scope`; run from a plain terminal otherwise.
- ingress-nginx is reached through NodePorts 30080/30443 mapped to host ports 80/443, not through
  `hostPort` as in the upstream kind guide: with rootless podman, the `hostPort` rule for port 443 also
  caught pod traffic to the API server service (`10.96.0.1:443`), and the controller never started.
- Start again from scratch: [Start from scratch](#start-from-scratch).
- Helm repositories are added to your user Helm configuration by helmfile
  (`ingress-nginx`, `dev-backend`, `docs`).

## ingress-nginx

The Kubernetes project retired ingress-nginx in March 2026: it no longer receives fixes. It is kept
here because the upstream Docs examples, annotations and the whole suite documentation depend on it,
and the chart is pinned in `versions.yaml`. A move to another controller (Gateway API) will be
decided in its own ADR when the suite itself moves; nothing here prevents it.

## Not covered

AI features, search (find), antivirus, the other products (follow-up WPs), images built from our forks
(they come from the local registry, see `lsn-operator`), production hardening.
