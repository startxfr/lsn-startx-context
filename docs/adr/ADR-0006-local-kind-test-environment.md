# ADR-0006: Local kind test environment

- Status: accepted
- Date: 2026-12-07
- Deciders: STARTX La Suite numérique team
- Related: [WP-0001](../wp/WP-0001-local-kind-environment.md), [repository map](../analysis/la-suite-numerique-map.md#installing-the-suite-on-kubernetes)

## Context and problem

Our first objective is to run the suite locally on Kubernetes, to learn how the
products are deployed before writing an operator. Upstream offers no
"whole suite" installation: each product has its own chart and guide, and the
Docs and Drive repositories ship a `bin/start-kind.sh` script.

## Considered options

1. Assets in `lsn-startx-context/environments/kind/`, upstream released images.
2. Same location, images built from our forks from the start.
3. A dedicated `lsn-kind` repository.

## Decision

Chosen option 1.

- Location: `environments/kind/` in this repository.
- Cluster: kind with ingress-nginx and mkcert certificates on
  `*.127.0.0.1.nip.io`, following upstream `bin/start-kind.sh`.
- Test backends: `dev-backend` chart from
  [helm-dev-backend](https://github.com/suitenumerique/helm-dev-backend)
  (PostgreSQL, Redis, MinIO, Keycloak). Not for production.
- Images and charts: released upstream versions, pinned.
- Scope: shared infrastructure and Docs first; Drive, People, Meet (+LiveKit),
  Conversations, Messages are added by follow-up WPs.
- Building images from our forks is a later WP.

## Consequences

- Good: quick start on the best documented product; versions are pinned so
  results are reproducible.
- Good: becomes the test bed for `lsn-operator`, which should eventually replace
  these scripts.
- Bad: our fork changes cannot be tested in kind until the image-build WP.
