# Docs chart tests on the SNO (WP-0004)

Throwaway namespace `lsn-docs-test` with the infrastructure that the Docs chart needs, deployed by hand. It is not
the platform of lsn-operator (`lasuite-prod` belongs to it) and nothing here is a production setting.

| File | What |
|---|---|
| `00-namespace.yaml` | the namespace |
| `secrets.sh` | random Secrets (MinIO root, Keycloak admin, realm, Docs keys), nothing printed or stored; CNPG creates `pg-app` itself |
| `10-postgres.yaml` | CNPG cluster `pg`, databases `dinum` and `yhub` |
| `20-valkey.yaml` | `valkey-backend` and durable `valkey-yhub` (AOF, noeviction), no password |
| `30-minio.yaml` | MinIO build (`pgsty/silo`) and the bucket `docs-media-storage` |
| `40-keycloak.yaml`, `realm.json.tpl` | Keycloak 26 in dev mode, realm `docs`, client `docs`, users `docs1` and `docs2` (not the RHBK operator, whose OperatorGroup only watches `lasuite-prod`) |
| `docs-overlay.yaml` | values-only overlay of the chart (task 1 of the WP) |

```bash
export KUBECONFIG=~/.kube/lsnsno.kubeconfig        # for the shell of the test only
oc apply -f 00-namespace.yaml && ./secrets.sh
oc apply -f 10-postgres.yaml -f 20-valkey.yaml -f 30-minio.yaml -f 40-keycloak.yaml
# the published STARTX chart, by the digest pinned in environments/kind/versions.yaml (anonymous pull); a path to lsn-docs/src/helm/impress also works
helm upgrade --install docs oci://quay.io/startx_lsn/charts/docs@sha256:aeb5941c9f4a1a4b3635328f9dcd81c5f72b368b748e4f1178675eb322413fb9 \
  -n lsn-docs-test -f docs-overlay.yaml
```

Docs: <https://docs-test.apps.lsnsno.startx.fr>, Keycloak: <https://docs-kc-test.apps.lsnsno.startx.fr>. The password of
`docs1` and `docs2` is in the Secret `keycloak-users` (read it yourself: `oc -n lsn-docs-test get secret keycloak-users
-o jsonpath='{.data.password}' | base64 -d`). Remove everything with `oc delete namespace lsn-docs-test`.
