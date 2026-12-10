# Drive on the dev platform (namespace `lasuite-dev-drive`)

Since operator **v0.7** the `Suite` `drive` creates and owns the Drive resource and deploys the STARTX Drive chart itself, on the Secrets it writes (names fixed by lsn-operator:
`<suite>-<app>-<connection>`), host `drive-dev.apps.lsnsno.startx.fr`, realm `drive`. Nothing is installed by hand.

| File | What |
|---|---|
| [00-suite.yaml](00-suite.yaml) | the `Suite` `drive`: the app with its host and one replica, the realm `drive`, the bucket `startx-lsnsno-drive`, suite release `2027.1.0-alpha.5` |

Retired at the v0.7 gate ([../v0.7-gate.md](../v0.7-gate.md); they stay in the git history, `git log --diff-filter=D -- environments/openshift/lasuite-dev/drive/`): `drive-overlay.yaml` (the Helm overlay: hosts, the
database and cache connections, the CA of the CNPG cluster, the media proxy, the STARTX backend image, the Django settings; the operator and the suite release give them all now) and `secrets.sh` (`drive-secrets`: the
operator generates `drive-generated`, and Drive has no superuser Job on the operator).

Secrets: `drive-drive-oidc`, `drive-drive-database` (`host`, `port`, `dbname`, `username`, `password`, `sslmode`, `ca.crt`), `drive-drive-cache` and `drive-drive-durable-cache` (`url`, Valkey without and with the
append-only file), `drive-drive-object-storage` (`endpoint`, `region`, `bucket`, the two AWS keys), all written by the `Suite`; `lasuite-s3` is copied by the user and **never deleted: never delete this namespace**.
PostgreSQL is reached with `PGSSLMODE=verify-full` and `PGSSLROOTCERT` on the mounted `ca.crt`, as for Docs.

`oc apply -f 00-suite.yaml` after the cleanup of [../v0.7-gate.md](../v0.7-gate.md) (step 3). The checks: sign-in through the realm `drive`; the media proxy (`/media/` 200 with a session, 403 without); a **file upload
from the browser** to the lab bucket (the upload policy signs the ACL `private`, which the AWS bucket with ACLs disabled accepted at the v0.5 gate, [WP-0005](../../../docs/wp/WP-0005-drive-chart-openshift.md); if it refuses,
`backend.envVars.AWS_S3_UPLOAD_ACL: default` goes in `spec.apps.drive.values` of the Suite). The old chart-work lab is in [../retired-test-beds/drive-test/](../retired-test-beds/drive-test/README.md).
