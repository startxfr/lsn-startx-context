# Conversations on OpenShift

- Upstream: [suitenumerique/conversations](https://github.com/suitenumerique/conversations), fork `lsn-conversations`
- Audited: `lsn-conversations` @ `a6cb9b82`, chart `src/helm/conversations` (0.0.12 on `main`)
- Date: 2026-12-07. Read-only audit.

| Helm maturity | OpenShift readiness |
|---|---|
| **3/5** | **Amber**: the attachment media ingress needs a template change, and SSE streams need a timeout set in values |

## Architecture

- **Frontend:** Vite SPA served by nginx-unprivileged on port 8080.
- **Backend:** Django on uvicorn ASGI (4 workers). Answers are streamed to the browser as server-sent events (SSE).
- **Celery:** worker and beat. Beat keeps its schedule in `/tmp`.
- **Data stores:** PostgreSQL, Redis and S3. Uploads use presigned URLs by default, so S3 must be public with CORS; the alternative is `backend_to_s3`.
- **LLMs:** configured in a JSON file mounted from a ConfigMap. Albert is used for RAG and OCR.
- **Optional integrations:** web search, MCP connectors, Docs, malware scanning, Sentry, Langfuse, PostHog and Prometheus.

## Publication and lifecycle

- The chart is published on GitHub Pages, but **the release workflow runs on pushes to any branch**. The published 0.0.13 was built from a feature branch.
- 13 versions since 2025-08. CI runs `helmfile lint`; there are no tests and no `values.schema.json`.
- `docs/installation.md` is a kind and ingress-nginx tutorial and is partly stale.
- The chart deploys 4 Deployments, 2 Jobs (30 s TTL), 2 PDBs and an opt-in ServiceMonitor/PodMonitor.

## OpenShift

- **Images:** they run as `1001:127`, use the passwd entrypoint and nginx-unprivileged. They are OK.
- **Blocker:** the attachment `/media` ingress relies on nginx `auth-url` and a regex path (`values.yaml` L79-106).
  - Effect: attachment previews break.
  - Fix: **template change** (media auth proxy, [ADR-0013](../../adr/ADR-0013-media-auth-proxy.md)).
- **SSE streams:** the router's default 30 s server timeout cuts silent phases.
  - Fix: `haproxy.router.openshift.io/timeout: 300s` (**values**).
- **Egress:** the pods must reach the LLM, Albert, search and MCP endpoints.

## Identity

- Switching identity provider is pure configuration.
- `DOCS_BASE_URL` must point to a Docs instance that trusts the same IdP, because Conversations forwards the stored access token to it.

## Wave

**Wave 3.** It needs an LLM endpoint: Albert, or vLLM on OpenShift AI. It also depends on Docs.
