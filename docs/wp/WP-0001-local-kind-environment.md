# WP-0001: Local kind environment: infrastructure + Docs

- Status: done (2026-12-08: `make up` end to end with rootless podman, browser check by the user, `make down` verified)
- Owner: lsn-assist (Claude session, coordinated by lsn-main)
- Created: 2026-12-07 · Updated: 2026-12-09
- Related: [ADR-0006](../adr/ADR-0006-local-kind-test-environment.md),
  [repository map](../analysis/la-suite-numerique-map.md#installing-the-suite-on-kubernetes),
  upstream guide [docs/documentation/installation/kubernetes.md](https://github.com/suitenumerique/docs/blob/main/documentation/installation/kubernetes.md)
- Lab naming: since 2026-12-09 the kind namespaces follow [ADR-0021](../adr/ADR-0021-dev-environment-naming.md): `dev-backend` is `lasuite-dev`, and `docs`, `drive` and
  `messages` are `lasuite-dev-<app>`; the `nip.io` URLs are unchanged. The notes below keep the names of their date.

## Objective

Any team member can create, from `environments/kind/`, a local kind cluster
running the shared infrastructure and Docs, log in, and edit a document, with one
command and pinned versions.

## Scope

- In: kind cluster, ingress-nginx, mkcert TLS on `*.127.0.0.1.nip.io`,
  `dev-backend` releases (PostgreSQL, Redis, MinIO, Keycloak), the `docs` chart
  (backend, celery worker, frontend, yhub, y-provider), teardown.
- Out: AI features, search (find), antivirus, other products (follow-up WPs),
  images built from our forks, production hardening.

## Tasks

- [x] Check prerequisites on a workstation: docker or podman, kind, kubectl, helm, mkcert
      (`make doctor`, also cgroups, ports, inotify).
- [x] Reproduce the upstream guide by hand with `lsn-docs/bin/start-kind.sh` and
      note every deviation. Compared with the script, not run (accepted by the user on 2026-12-08): it would clash with the running
      cluster (registry `kind-registry`, host ports 80/443); see the Notes.
- [x] Choose the tooling in `environments/kind/` (Makefile + helmfile proposed) and
      pin the versions of kind node image, ingress-nginx, dev-backend and docs charts.
- [x] Write the kind cluster config and the CoreDNS rewrite so `*.127.0.0.1.nip.io`
      resolves to the ingress inside the cluster.
- [x] Write values files for keycloak, postgresql, redis, minio and docs, starting
      from `lsn-docs/documentation/examples/helm/`.
- [x] Targets: `make up`, `make status`, `make down`.
- [x] Document the run, login (Keycloak user) and troubleshooting in
      `environments/kind/README.md`.
- [x] Rootless podman: run end to end on 2026-12-08 (RHEL 9, podman, kind v0.29.0). Prerequisites are
      checked by `make doctor`; `make up-bare` needs no ports and no ingress.
- [x] Browser check of the done criteria: Keycloak login, a document edited by two sessions
      (done by the user on 2026-12-08, everything works).

## Done criteria

- `make up` on a clean workstation ends with all pods ready.
- https://docs.127.0.0.1.nip.io opens, login through Keycloak works, a document
  can be created and edited by two browser sessions at the same time.
- `make down` removes everything.
- Versions are pinned in the repository.

## Upstream contribution

None planned. If the upstream guide is wrong or outdated, open a WP to decide on
a fix in `lsn-docs` before any PR.

## Notes

- The Docs chart needs two databases (backend and `yhub`) and a durable Redis
  for yhub (`yhub.envVars.REDIS`), plus `jwtKeys.enabled: true`.
- First run, 2026-12-08 (lsn-main, rootless podman on RHEL 9): all pods ready, Docs and Keycloak
  answer 200 over HTTPS with the mkcert certificate, Docs jobs complete, registry reachable. Fixes
  it needed: executable scripts; kind created in a delegated systemd scope when the shell lacks cgroup
  controllers; ingress-nginx on NodePorts 30080/30443 instead of `hostPort` (the `hostPort` 443 rule
  captured pod traffic to `10.96.0.1:443`); longer ingress-nginx probe timeouts;
  `fs.inotify.max_user_instances` raised to 512 on the host. Doctor checks were added for the last two
  host settings.
- Node image: the upstream script (`create_cluster.sh`, fetched by `lsn-docs/bin/start-kind.sh`) does not
  pin one and takes the default of the installed kind; we pin `kindest/node:v1.33.1` by digest, and it works.
- Checks on 2026-12-08 (lsn-assist): `https://docs.127.0.0.1.nip.io/api/v1.0/authenticate/` answers 302 to
  the Keycloak realm `docs`; the Docs backend reaches Keycloak over HTTPS with `requests` and the mkcert CA
  (`certifi` ConfigMap), so no certificate check is disabled. A browser login is still to be done.
- Deviations from the upstream script, from a line-by-line comparison (script not run):
  - ingress-nginx: Helm chart pinned in `versions.yaml`, on NodePorts 30080/30443, instead of the `main`
    static manifest of the kind provider with `hostPort`; no `nginx-errors` custom default backend and no
    `custom-http-errors`, so error pages are the controller defaults.
  - Registry `registry:3.1.3` pinned instead of `registry:2`; same `localhost:5001` alias and
    `local-registry-hosting` ConfigMap.
  - Certificates in `environments/kind/.tls/` (git-ignored), not `/tmp`; `mkcert -install` is a manual step
    checked by `make doctor`, not run by the script. No `mkcert` Secret in the application namespace and no
    `certifi` Secret: only the ConfigMap that the Docs dev values mount.
  - `certifi` bundle taken from the pinned tag in `versions.yaml`, not from `master`.
  - CoreDNS: the Corefile rewrite escapes the dots and keeps two replicas; the script scales to one.
  - Release order and readiness through helmfile `needs` and `wait`, not a polling loop over all pods.
  - Cluster `lsn` and namespaces `dev-backend` and `docs`, not `suite` and the application name; the
    kubectl current namespace is not changed.
  - Root cause of the `hostPort` change: the 443 rule caught pod traffic to `10.96.0.1:443`.
