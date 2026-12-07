# WP-0009: Messages, configurable OpenSearch index name

- Status: draft
- Owner: Christophe Larue
- Created: 2026-12-07 · Updated: 2026-12-07
- Related: [WP-0006](WP-0006-messages-helm-chart.md), [messages.md](../analysis/openshift-readiness/messages.md),
  lsn-operator ADR-0005 (OpenSearch shared per platform), fork `lsn-messages`

## Objective

Several Messages instances can share one OpenSearch cluster. Each instance reads its index
name from a setting.

## Context

`lsn-operator` shares one OpenSearch cluster per platform. Each tenant gets its own index
prefix and its own OpenSearch user and role.

Messages hard-codes its index name, in `src/backend/core/services/search/mapping.py` L11:
`MESSAGE_INDEX = "messages"`. The only exception is a per-worker suffix under pytest-xdist.
The name is used in about 20 places in the backend. Without this change, two tenants on the
same OpenSearch would write to the same index.

Planning: this WP is on the wave 1 critical path only if wave 1 shares OpenSearch between
tenants. Until it is merged, the operator falls back to `opensearch.dedicated: true` (one
OpenSearch cluster per Suite), so wave 1 is not blocked.

## Scope

- In: a setting `OPENSEARCH_INDEX_PREFIX` (or `OPENSEARCH_MESSAGE_INDEX`) that defaults to
  today's behaviour; every use of `MESSAGE_INDEX`; the pytest-xdist suffix; tests;
  documentation in `docs/env.md` and `docs/search-indexation.md`.
- Out: index aliases and migrating existing indices.

## Tasks

- [ ] Start a feature branch in `lsn-messages` from `devel` (`lsn-branch`).
- [ ] Read the index name from settings, falling back to `"messages"`, and keep the xdist suffix.
- [ ] Check that `search_index_create`, the reindex tasks and the queries all use the setting.
- [ ] Add a unit test with a custom prefix, then run the backend test suite.
- [ ] Document the variable.
- [ ] Merge into `devel` (`lsn-merge`), then expose it in the chart (WP-0006).

## Done criteria

Two Messages instances with different prefixes index and search on the same OpenSearch
cluster without seeing each other's data.

## Upstream contribution

Target: `suiteterritoriale/messages`. This is a small, backward-compatible change that is
useful to any multi-instance host. Decision: to be recorded here before promotion
(`lsn-promote`) and the manual PR. The PR follows upstream `CONTRIBUTING.md`: gitmoji,
`--signoff`, signed commits, changelog and tests.
