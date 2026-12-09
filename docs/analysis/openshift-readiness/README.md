# La Suite numérique on OpenShift: readiness analysis

- Snapshot: 2026-12-07.
- Repositories audited: the six `lsn-*` fork clones (`main` = upstream). The other repositories were surveyed through the GitHub API, shallow clones and web research.
- Nothing was run on a cluster. Each "to verify" item is listed in the per-product file.
- Target platforms: OCP/OKD 4.22, as SNO, compact 3-node, or production with infra nodes ([ADR-0009](../../adr/ADR-0009-openshift-target-platforms.md)).

| File | Content |
|---|---|
| [docs.md](docs.md), [drive.md](drive.md), [messages.md](messages.md) | MVP products (wave 1) |
| [meet.md](meet.md), [people.md](people.md), [conversations.md](conversations.md) | Other forked products |
| [other-repos.md](other-repos.md) | Activity and Helm maturity of the 19 other repositories |
| [platform-building-blocks.md](platform-building-blocks.md) | OpenShift operators for each infrastructure need; OLM constraints |
| [identity-federation.md](identity-federation.md) | ProConnect, Keycloak, and the needs of each app |

## Scoring grid

**Helm maturity:**

| Score | Meaning |
|:-:|---|
| 1 | No chart |
| 2 | Chart in source only, dev-only, or a published skeleton |
| 3 | Published and versioned, but thin: `latest` tags, little hardening, no guide |
| 4 | Published, documented, hardened and used in production |
| 5 | Score 4, plus tests and validation on OpenShift |

**OpenShift readiness:**

| Rating | Meaning |
|---|---|
| Green | Runs under `restricted-v2` with values only |
| Amber | Needs chart template changes, but no image or architecture change |
| Red | Needs an image change, an SCC exception or an architectural decision |

## Results

| Product | Deployment today | Helm | OpenShift | Main blockers | Wave |
|---|---|:-:|---|---|:-:|
| **docs** | chart `docs` 6.1.1 | **4** | Amber | Media `auth-url` ingress; yhub UID 1000 (values) | **1** |
| **drive** | chart `drive` 1.2.0 | **3** | Amber (Red with WOPI) | Media + preview `auth-url` ingress; S3 must be reachable from browsers | **1** |
| **messages** | **no chart** (Compose, Ansible, Scalingo) | **1** (deployment 2/5) | Amber | Chart to write; SMTP 25 needs a LoadBalancer; outbound mail strategy | **1** |
| file-scanner | OCI chart 0.6.0 | **4** | Green after UID nulling | Pinned UIDs (values) | **1** |
| people (desk) | chart `desk` 0.0.8 | 2 | Green chart / Amber product | dimail (Open-Xchange) external; claim `proconnect:roles` hard-coded | 2 |
| find | chart 0.0.4 | 3 | Amber | OpenSearch sysctl; needs menshen | 2 |
| menshen | chart 0.2.0 | 3 | Green | – | 2 |
| meet | chart `meet` 0.0.29 + LiveKit | 3 | Amber chart / **Red solution** | LiveKit host network and host ports, UDP; Egress image; media `auth-url` | 2 |
| conversations | chart 0.0.12 | 3 | Amber | Media `auth-url`; SSE timeouts; LLM endpoint | 3 |
| dictaphone | chart 0.8.2 | 4 | Amber | UID 10000 (values); media `auth-url`; needs Meet's summary service and WhisperX | 3 |
| meet-whisperx | no chart | 1 | Amber | GPU; models PVC | 3 |
| transfers, projects, contacts | no chart | 1 | Green images (distroless, nonroot) | Charts to write | 3 |
| calendars | no chart | 1 | **Red** | SabreDAV image runs as root on :80 | 3 |
| Collabora / OnlyOffice (WOPI) | third-party | – | **Red** | Custom SCC | 3 |
| hub, accounts, calc, livekit-sip, roomkit-visio, kyutai | – | 1–3 | – | Experimental, dormant, or not Kubernetes-friendly | 4 (watch) |

**No repository deploys the whole suite on Kubernetes, and none targets OpenShift.**

- Upstream, ANCT deploys with Ansible and rootless Podman, plus Scalingo.
- Third-party projects exist, but none on OpenShift: MijnBureau (NL), openDesk (DE), ownsuite, la-suite-helm.

## Cross-cutting findings

1. **The images are already OpenShift-friendly.**
   - The Django backends run as `1001:127`, do `chmod g=u /etc/passwd`, and their entrypoint adds the running UID.
   - The frontends use nginx-unprivileged on 8080. The newer services are distroless nonroot.
   - No image change is needed for wave 1.
2. **The media access pattern is the main blocker.**
   - Docs, Drive, Meet, Conversations and Dictaphone protect `/media/` with ingress-nginx annotations: `auth-url`, `configuration-snippet`, `upstream-vhost`, regex paths, and ExternalName backends.
   - The OpenShift router ignores all of them.
   - ingress-nginx itself was retired by the Kubernetes project in March 2026.
   - Decision: [ADR-0013](../../adr/ADR-0013-media-auth-proxy.md), an in-chart media auth proxy.
3. **No chart ships a Route.**
   - Ingress-to-Route translation works for simple paths when the Ingress has no class (or `openshift-default`) and carries the `route.openshift.io/termination` annotation.
   - WebSockets (yhub) and SSE (Conversations) need `haproxy.router.openshift.io/timeout(-tunnel)`.
4. **Some UIDs are pinned in values:** docs yhub and jwt-keys (1000), file-scanner (65532/100), dictaphone (10000). drive-migrator pins one in a template. These are fixes through values or a helper.
5. **Release hygiene:**
   - `appVersion: latest` and `latest` image tags everywhere.
   - Release workflows publish from any branch (Docs, Drive, Conversations).
   - Jobs are plain Jobs annotated for Argo CD, not Helm hooks. This suits OpenShift GitOps.
   - No `values.schema.json`, no chart tests.
6. **Identity is pure configuration** in Docs, Drive, Meet and Conversations (django-lasuite `OIDC_*`, AUTO userinfo format).
   - People and Messages need specific Keycloak modelling.
   - Details: [identity-federation.md](identity-federation.md).
7. **Non-HTTP traffic needs a LoadBalancer:** SMTP 25 (Messages), UDP media (LiveKit). MetalLB is the Red Hat-supported answer on bare metal, compact and SNO.

## Can one feature flag switch a chart between Kubernetes and OpenShift?

**Yes**, for every audited chart except the third-party LiveKit and Egress charts.

The proposed values, decided in [ADR-0012](../../adr/ADR-0012-openshift-support-in-upstream-charts.md):

```yaml
openshift: auto        # auto | true | false
                       # auto = .Capabilities.APIVersions.Has "route.openshift.io/v1"
route:                 # rendered instead of Ingress when OpenShift is on
  tls: {termination: edge, insecureEdgeTerminationPolicy: Redirect}
mediaProxy:            # in-chart nginx auth_request proxy (ADR-0013), on for both platforms
  enabled: true
```

When on, the flag:

1. strips `runAsUser`, `runAsGroup` and `fsGroup` and keeps the rest of the restricted context;
2. renders Routes with the right timeouts instead of Ingresses;
3. drops features that have no router equivalent (nginx redirects, PostHog ExternalName proxies).

Off, the chart renders exactly what it renders today. The media proxy is the only change visible on
Kubernetes, and it is also what lets the charts run on any ingress controller now that ingress-nginx is gone.

The explicit `true|false` override matters because `helm template` and GitOps renderers cannot see the cluster.

## Can one flag switch a chart between ProConnect and Keycloak?

**Partly, and we do not need it.** Under [ADR-0011](../../adr/ADR-0011-identity-federation-keycloak-broker.md), the apps always talk to Keycloak.
The public-sector mode (ProConnect) versus the private mode is decided in the Keycloak realm (brokered ProConnect plus mappers), not in each app.

- An `oidc.preset: keycloak|proconnect` value is still worth adding to each chart, because it removes about 10 endpoint and claim variables per app.
- Upstream would value the `proconnect` preset.
- Variable names differ between products, so each chart carries its own preset.
- **People cannot be fully preset**: its claim name `proconnect:roles` is hard-coded.

## Deployment waves

Classified by popularity, product maturity, Helm maturity and OpenShift effort ([ADR-0014](../../adr/ADR-0014-deployment-waves-and-mvp.md)).

| Wave | Content | Gate |
|---|---|---|
| **W0, platform** | CNPG, Valkey, RHBK, S3 (ODF OBC or external), OpenSearch, cert-manager, MetalLB, user workload monitoring | Platform baseline on SNO ([WP-0003](../../wp/WP-0003-openshift-platform-baseline.md)), compact and OKD ([WP-0012](../../wp/WP-0012-openshift-baseline-compact-okd.md)) |
| **W1, MVP** | **docs, drive (no WOPI), messages (relay out, MetalLB in, rspamd without antivirus), file-scanner** | Charts patched in forks; Messages chart written |
| W2 | people, menshen + find, meet + LiveKit | LiveKit exposure ADR; People claims |
| W3 | conversations, dictaphone, meet-whisperx (GPU), transfers, projects, calendars, contacts, Collabora, ClamAV for Messages | LLM/GPU platform; charts to write; SCC exceptions |
| W4 | watch only: hub, accounts, calc, livekit-sip, roomkit-visio, meet-kyutai-moshi-stt | Upstream maturity |
| on demand | drive-migrator | Migration projects |

## Upstream contribution candidates

Each candidate needs its WP decision before any PR (rule R6).

| Repository | Candidate |
|---|---|
| docs, drive, meet, conversations, dictaphone | Media auth proxy replacing the ingress-nginx annotations |
| all charts | Optional `openshift` flag with Routes; `oidc.preset` |
| docs | Release-scoped name for the theme ConfigMap |
| drive | `envFrom`, `serviceAccountName`, fixed example env names, `Recreate` beat |
| all charts | Publish charts from `main` only |
| messages | Helm chart; SSL-redirect setting (#630); EHLO hostname setting; non-root backend image |
| people | Configurable `OIDC_DOMAIN_CREATION_CLAIMS`; desk chart fixes (selector collision, probes, admin/admin default) |
| livekit-helm (third party) | `hostPort` only when `podHostNetwork` is set |

## Open questions

- Answered on 2026-12-07:
  - ProConnect `sub` is pairwise per client.
  - RHBK uses the standard Red Hat image ([ADR-0011](../../adr/ADR-0011-identity-federation-keycloak-broker.md)).
- Does the generic Keycloak OIDC broker handle ProConnect's signed userinfo and strict parameters? To test in WP-0007.
- OLM v1 namespace install modes in 4.22. Input for lsn-operator.
- Router behaviour with ExternalName Services and ingress-to-route without a TLS secret on 4.22.
