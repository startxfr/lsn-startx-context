# Drive on the dev platform (namespace `lasuite-dev-drive`)

The STARTX Drive chart, installed by hand until operator v0.7, on the Secrets the `Suite` `drive` writes (names fixed by lsn-operator: `<suite>-<app>-<connection>`), host
`drive-dev.apps.lsnsno.startx.fr`.

| File | What |
|---|---|
| `secrets.sh` | the random Secret `drive-secrets` (Django secret key, server-to-server token) |
| `drive-overlay.yaml` | the overlay: `openshift: true`, the realm `drive`, the Secrets of the Suite, the real bucket `startx-lsnsno-drive`; the install command with the chart digest is at the top |

Secrets: `drive-drive-oidc` (written by the Suite), `lasuite-s3` (copied by the user), and from the Suite, once it exists: `drive-drive-database` (`host`, `port`, `dbname`, `username`, `password`, `sslmode`, `ca.crt`),
`drive-drive-cache` and `drive-drive-durable-cache` (`url`, Valkey without and with the append-only file), `drive-drive-object-storage` (`endpoint`, `region`, `bucket`, the two AWS keys).
PostgreSQL is reached with `PGSSLMODE=verify-full` and `PGSSLROOTCERT` on the mounted `ca.crt`, as for Docs. The CORS check of the operator needs the policy fix of the morning checklist in [../README.md](../README.md).
The old chart-work lab is in [../retired-test-beds/drive-test/](../retired-test-beds/drive-test/README.md).

**Before a hand `helm upgrade`, delete the finished Jobs of the release** (`oc -n lasuite-dev-drive delete job -l app.kubernetes.io/instance=drive --field-selector status.successful=1`): the Jobs of the chart (`migrate`,
`configure-wopi`, `createsuperuser`) have a fixed name and `ttlSecondsAfterFinished: 30`, and an upgrade that changes their pod template within the TTL is refused (`spec.template: field is immutable`).
Completed Jobs only, never a running one. Valid until v0.7 removes the hand installs; see the pitfall in [../messages/README.md](../messages/README.md#pitfalls-found-on-the-dev-platform).
