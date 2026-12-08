# Drive chart tests on the SNO (WP-0005)

Throwaway namespace `lsn-drive-test`: a CNPG cluster `pg`, one Valkey, the Drive release, OIDC through the RHBK lab realm of `lsn-kc-test`
(client `drive` of the realm `lsn-docs-test-lab`, see `../identity-test`), and **the real S3 bucket `startx-lsnsno-drive`** (AWS eu-north-1, CORS PUT).
Random Secrets through pipes, nothing printed. `KUBECONFIG=~/.kube/lsnsno.kubeconfig` for the shell of the test only.

| File | What |
|---|---|
| `00-namespace.yaml` | the namespace, the CNPG cluster, Valkey |
| `secrets.sh` | the random Secrets `drive-secrets` and `drive-oidc` (the client secret of Keycloak is set to the same value by `oidc-client-secret.yaml`) |
| `oidc-client-secret.yaml` | a `kcadm` Job in `lsn-kc-test` setting the secret of the client `drive` |
| `drive-overlay.yaml` | the overlay of the chart: `openshift: true`, the real bucket, the lab realm; installs the chart published on Quay or the local path |

**The S3 credentials are the user's:** the Secret `lasuite-s3` of `lasuite-prod` is neither copied nor read. The user creates the one of this namespace from their local
files (the IAM user `lsnsno-s3`), in their own shell:

```bash
read -rsp 'AWS_ACCESS_KEY_ID: ' AK; echo; read -rsp 'AWS_SECRET_ACCESS_KEY: ' SK; echo      # pasted from the local secret file, not echoed
oc create secret generic lasuite-s3 -n lsn-drive-test --from-env-file=<(printf 'AWS_ACCESS_KEY_ID=%s\nAWS_SECRET_ACCESS_KEY=%s\n' "$AK" "$SK")
unset AK SK
```

Install the **published** chart by digest (anonymous pull; `1.2.0-startx.1`, digest `sha256:aea9232e8c1047d2c44ed311dc26e789a1145fc9fed774991b1156d7a4258596`), or `<path>/lsn-drive/src/helm/drive` while developing it:

```bash
helm upgrade --install drive oci://quay.io/startx_lsn/charts/drive@sha256:aea9232e8c1047d2c44ed311dc26e789a1145fc9fed774991b1156d7a4258596 -n lsn-drive-test -f drive-overlay.yaml
```

Remove everything with `oc delete namespace lsn-drive-test`.
