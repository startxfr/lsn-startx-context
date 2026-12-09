# Minimal OpenSearch role for one Messages Suite, proven on the lab (2026-12-09)

For the shared OpenSearch of lsn-operator (v0.6, one user and role per `Suite`, index prefix `<ns>_<name>_`). The question: which permissions does Messages need, so that the operator
does not hand the application the `admin` user that the lab used until now. Source of the list: the code of `lsn-messages` (`core/services/search`), then proven on the SNO lab, `lasuite-dev-messages`
(OpenSearch 2.19.2, the OpenSearch operator CRDs `OpensearchUser`, `OpensearchRole`, `OpensearchUserRoleBinding`). No secret was printed; the scratch objects are deleted.

## What Messages calls

Only the index `<OPENSEARCH_INDEX_PREFIX>messages`: `indices.exists` and `indices.create` (with a mapping that has a `join` field), `indices.delete` (the recreate path),
`index` of single documents (with `routing`), `helpers.bulk` with index and delete actions, and `search`. Not used by the application code: `msearch`, `scroll`, `delete_by_query`, the `_reindex` API
(the "reindex" is a Celery task doing bulk), aliases, index templates, `cat`, cluster and node APIs. `indices.refresh()` is only called by the search e2e tests.

## The proof

A scratch user `proof-role-user`, bound to a scratch role on the pattern `proof_role_*`, and a one-off Job built from the pod template of the running `messages-backend`
(same image, environment and CA, with `OPENSEARCH_URL` replaced by the scratch user and `OPENSEARCH_INDEX_PREFIX=proof_role_`). The Job ran the real command
`manage.py search_index_create`, then the calls above through the application's own client, then tried what must be refused. The running Messages deployment and its index `messages` were not changed.

| Role (`allowedActions` on `proof_role_*`; cluster permissions) | Result |
|---|---|
| `crud`, `create_index`, `indices:admin/get`, `indices:admin/delete`, `indices:admin/refresh*`; cluster `indices:data/write/bulk` | The index is created; `exists`, `index` (thread and message with routing), `bulk` (index and delete), `search`, own index delete: all ok. Refused with 403: a write to the lab index `messages`, a read of `messages`, `cat indices`, a delete of another index. |
| the same **without** `indices:admin/refresh*` | the same result |
| the same **without** the cluster permission (`clusterPermissions: []`, read back from OpenSearch to be sure it was applied) | **the same result**: `bulk` works with index-level permissions only |
| `crud` and `create_index` only | **fails**: `search_index_create` gets 403, because `indices.exists` is `indices:admin/get` |

## The minimal role

```yaml
clusterPermissions: []
indexPermissions:
- indexPatterns: ["<ns>_<name>_*"]          # the index prefix, which ends with a separator, plus *
  allowedActions: ["crud", "create_index", "indices:admin/get", "indices:admin/delete"]
```

`indices:admin/delete` is only for `delete_index` of `core/services/search/index.py` (the recreate path and the tests; it was also needed by this proof to clean up); drop it if the operator should forbid deleting the index (then a recreate is an operator action
with its own credentials). `crud` is the built-in group of read, write, delete and `indices:admin/mapping/put` on the pattern, and it is what makes `bulk` work without a cluster permission.
The user needs the role mapping (`OpensearchUserRoleBinding` with `users`), nothing else. The mapping and its isolation between two Suites follow from the pattern: a user of `<ns1>_<name1>_*` gets 403 on another prefix (shown here with the lab's `messages` index).

## Not covered

Two Suites at the same time (the isolation is shown against another index, not between two scratch users), `OpensearchTenant` (Dashboards), the delete of the user with its index when a Suite is deleted, and the
`search_index` path of the reindex task on a large index (bulk size).
