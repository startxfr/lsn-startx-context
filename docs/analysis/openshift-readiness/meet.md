# Meet on OpenShift

- Upstream: [suitenumerique/meet](https://github.com/suitenumerique/meet). Fork: `lsn-meet`.
- Audited commit: `lsn-meet` @ `98b44dc0`. Charts audited: `src/helm/meet` 0.0.29,
  [livekit-helm](https://github.com/livekit/livekit-helm) `livekit-server` 1.11.0 and `egress` 1.14.1.
- Date: 2026-12-07. Read-only audit; `helm template` was run locally.

| Chart | Helm maturity | OpenShift readiness |
|---|---|---|
| meet | **3/5** | **Amber** for the chart, **Red** for the whole solution until the LiveKit setup is decided |
| livekit-server | 3/5 | **Red** under restricted-v2. Amber with the `hostnetwork-v2` SCC, or with a fork that removes the host ports |
| egress | 2/5 | **Red**: the image home directory is not writable by an arbitrary UID |
| meet-whisperx | no chart | Amber: needs a new chart and the NVIDIA GPU Operator |

## Architecture

| Piece | Role |
|---|---|
| frontend | React SPA on nginx-unprivileged, port `:8080` |
| backend | Django/gunicorn on `:8000`. Handles OIDC, rooms, LiveKit JWTs, recordings and LiveKit webhooks |
| LiveKit SFU | Signaling over WebSocket (443 → 7880). Media on UDP 7882 (or the 50000–60000 range) with TCP 7881 as fallback. TURN on UDP 443 or TLS 5349. State kept in Redis |
| Egress (optional) | Records rooms to S3. Runs Chrome and PulseAudio |
| SIP (optional) | Port 5060/UDP plus RTP on 10000–20000/UDP |
| Agents | Subtitles (Deepgram-compatible, or Kyutai/Voxtral on a GPU) and a metadata collector |
| Summary | FastAPI service plus three Celery queues. Calls WhisperX (GPU) and an OpenAI-compatible LLM, and can push the result to Docs |
| Data | PostgreSQL, Redis, S3 (Garage in the upstream examples). Menshen is optional |

## Publication and lifecycle

- **Publishing**: the chart is published on GitHub Pages by the shared `suitenumerique/ci`
  workflow, which runs `helm lint` first.
- **Versioning**: `Chart.yaml` has **no `appVersion`**, and image tags default to `latest`.
  31 chart versions were published between 2025-01 and 2026-10. The latest app release is
  v1.38.0 (2026-11-26).
- **Documentation**: the self-hosting docs are good: Kubernetes prerequisites, a Helm guide,
  example values, helmfile and SOPS.
- **What the default values render**:
  - 9 Deployments: backend, frontend, summary, 4 Celery deployments and 2 agents.
  - 2 Jobs (plain Jobs with Argo CD annotations).
  - CronJobs, rendered as `kind: CronJobList` (an oddity).
  - 3 PDBs and 7 Ingresses.
- **Missing**:
  - Probes on the frontend, the Celery workers and the agents.
  - HPA, ServiceMonitor, NetworkPolicy and ServiceAccount.
  - `resources` is empty.
- **Secrets**: `envFrom` and `secretKeyRef` are supported.

## OpenShift findings

**Images.** `meet-backend`, `meet-summary` and `meet-agents` run as `1001:127`; the backend
also uses the passwd entrypoint. The frontend is nginx-unprivileged. All of them work with an
arbitrary UID. The agents need `HOME=/tmp`.

| # | Finding | Fix class |
|---|---|---|
| M1 | The `ingressMedia` and `ingressMediaFiles` Ingresses rely on nginx `auth-url`, regex paths, `upstream-vhost` and `configuration-snippet` (`values.yaml` L105-185). Recordings and backgrounds depend on them. | **template**: media auth proxy, reusing `docs/examples/meet/nginx-routing.conf` L50-71 |
| M2 | The documented "restricted" example sets `runAsUser`/`fsGroup` to 1000 (`docs/examples/kubernetes/values.yaml` L18-29). The chart defaults are `null`. | **values + docs** |
| M3 | TLS secret named `<name>-tls`. | **values**: cert-manager, or edge termination with the router certificate |
| M4 | PostHog uses ExternalName backends. | **values**: disable |
| M5 | `latest` tags, no `appVersion`. | **values**: pin the tags |

### LiveKit server

- `podHostNetwork: true` by default (`values.yaml` L107).
- **`hostPort` is set unconditionally** on every media port, even with host networking off
  (`templates/deployment.yaml` L67-97). restricted-v2 cannot admit it.
- The binary is static and listens on high ports, so it runs under any UID.

**Exposure options:**

| Option | How | Pros | Cons |
|---|---|---|---|
| A | Built-in `hostnetwork-v2` SCC bound to a dedicated ServiceAccount, on dedicated media nodes with public IPs | No chart fork | Needs a security exception. No TURN on 443/UDP |
| **B** | Fork or post-render the chart to drop the host ports. Single UDP port 7882 behind a **MetalLB** LoadBalancer (`externalTrafficPolicy: Local`), with `rtc.node_ip` set to the LB IP | Stays within restricted-v2. Reuses the MetalLB setup decided for SMTP | One LB IP per replica |
| C | Same fork, exposed through a NodePort | No load balancer | Non-standard ports are often blocked by client networks |
| D | LiveKit, Egress and SIP outside OpenShift | No exception in the cluster | Two operating models |

Signaling goes through an edge Route: WebSockets work, and the default tunnel timeout is 1 h.

To decide in wave 2 (proposed ADR): **B by default, A as an option on bare-metal production**.
Upstream PR candidate on livekit-helm: make `hostPort` conditional on `podHostNetwork`.

### Egress

- The image runs as the named user `egress`, and `/home/egress` has mode 755.
- PulseAudio needs a writable home directory.
- `enable_chrome_sandbox` must be `false` (the sandbox needs user namespaces).

Possible fixes: the `anyuid` SCC, a fork with emptyDirs plus `HOME`/`XDG_RUNTIME_DIR`, or an
image with `chgrp 0` and `chmod g=u`. It also needs a memory-backed `/dev/shm`.

### meet-whisperx

- No chart. The image `lasuite/whisper-api` is built on CUDA 12.8 (driver ≥ 570) and runs as UID 1000.
- `HF_HOME=/data/models` needs a PVC.
- `HF_TOKEN` is required for the gated pyannote models. Without it, provide internet access or a pre-seeded PVC.
- Cluster requirements: NVIDIA GPU Operator with NFD, `nvidia.com/gpu: 1`, and tolerations.
- OpenShift AI is not required.

## Identity

- Configured through django-lasuite's `OIDC_OP_*` settings, without discovery.
- `OIDC_OP_USER_ENDPOINT_FORMAT=AUTO`, so the userinfo response can be JSON or a signed JWT.
- **Switching to ProConnect is pure configuration**: set `acr_values` and the scopes, turn silent login
  off, and enable the ProConnect button.
- The external API uses `OIDC_RS_*`, plus Menshen if enabled.

## Feature flags

- **`openshift`**:
  - Routes with per-route timeouts.
  - A restricted securityContext without UIDs, and a `/tmp` emptyDir.
  - The media auth proxy.
  - NetworkPolicies.
- **LiveKit, Egress and WhisperX are separate releases.** The operator or an umbrella chart carries
  their SCC RoleBindings and forks.
- **`oidc.preset`**: feasible, no code change needed.
