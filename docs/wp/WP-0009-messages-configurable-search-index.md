# WP-0009: Messages, configurable OpenSearch index name

- Status: done (2026-12-09; code `7d49b314`, proven on the SNO with the STARTX image; the upstream pull request waits for WP-0011, after `v1.0.0`)
- Owner: Christophe Larue
- Created: 2026-12-07 · Updated: 2026-12-09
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

- In: a setting `OPENSEARCH_INDEX_PREFIX` that defaults to
  today's behaviour; every use of `MESSAGE_INDEX`; the pytest-xdist suffix; tests;
  documentation in `docs/env.md` and `docs/search-indexation.md`.
- Out: index aliases and migrating existing indices.

## Decision (2026-12-09, with lsn-operator and lsn-main)

- Setting: `OPENSEARCH_INDEX_PREFIX`, empty by default, read by the backend **and** the workers.
- The index is `<prefix>messages`: the prefix is concatenated **as it is**, Messages adds no separator, and an empty prefix gives `messages`, so the upstream behaviour does not change.
  The pytest-xdist suffix stays last (`<prefix>messages_gw3`).
- Why no separator in Messages: lsn-operator builds the prefix from the Suite namespace and name. With dashes, `<namespace>-<name>` collides (Suite `a-b` in `x` and Suite `b` in `x-a` both give
  `x-a-b`, and the pattern `x-a-*` of Suite `a` would match the index of Suite `a-b`). The operator uses **`<namespace>_<name>_`**, which cannot be confused because Kubernetes names have no underscore,
  and the role pattern is `<namespace>_<name>_*`. The docs say that the prefix is used as is and recommend ending it with a separator.
- Other indices: none. The only index of the backend is the message index (`indices.create` appears once, in `core/services/search/index.py`), so nothing else takes the prefix.
- Changing the prefix of a running instance points to a new empty index: reindex afterwards (`make search-index`).

## Tasks

- [x] Work directly on `devel` (ADR-0019): the change is small and backward compatible, no feature branch.
- [x] Read the index name from the setting, with an empty default, and keep the xdist suffix: `get_message_index()` in `core/services/search/mapping.py`, read at call time (the constant
      `MESSAGE_INDEX` is gone, its 20 uses and the tests follow).
- [x] Check that `search_index_create`, the reindex tasks and the queries all use it: every use (`index.py`, `tasks.py`, `search.py`) goes through `get_message_index()`.
- [x] Add a unit test with a custom prefix (`core/tests/search/test_index_name.py`, 9 tests) and an end-to-end test on a real OpenSearch (two prefixes, the second sees nothing), then run the search suite:
      **205 passed** (podman stack: PostgreSQL 16, Redis 5, OpenSearch 2.19.2, RustFS, the `runtime-dev` image built from the fork, `DJANGO_CONFIGURATION=Test`).
      Whole backend suite (2 xdist workers): 4592 passed, 6 skipped. The 9 failures left (5 admin export, 2 admin site configuration, 2 outbound end-to-end) are **known failures of the local stack, not caused by this change**: they fail the same way on the untouched upstream commit `b8602af0` (the admin pages need the collected static manifest, the outbound tests need a mail catcher), and none touches search.
- [x] Document the variable (`docs/env.md`, `docs/search-indexation.md`, `CHANGELOG.md`).
- [x] Commit on `devel`: `7d49b314` (local, not pushed).
- [x] Expose it in the chart (WP-0006: `opensearch.indexPrefix`) and prove two instances on the real OpenSearch of the SNO: done 2026-12-09 ([WP-0006](WP-0006-messages-helm-chart.md#progress-2026-12-09)), two prefixes, each index only holds its own data.
- [x] A STARTX image of the backend built from `lsn-messages` `devel`: `quay.io/startx_lsn/messages-backend:0.10.0-startx.1`, published by CI after the push.

## Done criteria

Two Messages instances with different prefixes index and search on the same OpenSearch
cluster without seeing each other's data. Proven by the end-to-end test (2026-12-09); to repeat on the SNO
with the chart and the image of WP-0006.

## Upstream contribution

Target: `suiteterritoriale/messages`. This is a small, backward-compatible change that is
useful to any multi-instance host. **Decision (2026-12-09, the user, relayed by lsn-main): it is not an early pull request.** It goes with the other
chart work in [WP-0011](WP-0011-upstream-contributions.md), after `v1.0.0` (2027-03-26), where it is a candidate of its own. Until then it lives on `devel` of `lsn-messages`
(`7d49b314`, `6894a54d`) and is published in the STARTX backend image. The PR follows upstream `CONTRIBUTING.md`: gitmoji,
`--signoff`, signed commits, changelog and tests (the change already has them); a person opens it by hand from `main` after `lsn-promote`.
