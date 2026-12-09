# Messages chart tests on the SNO (WP-0006)

Throwaway namespace `lsn-messages-test`: a CNPG cluster `pg`, one Valkey, a dedicated single-node OpenSearch (TLS, the SCC `lsn-opensearch` of ADR-0020), the Messages release,
OIDC through the RHBK lab realm of `lsn-kc-test` (client `messages` of the realm `lsn-docs-test-lab`, see `../identity-test`), and **the real S3 bucket
`startx-lsnsno-messages`** (AWS eu-north-1, CORS PUT). Random Secrets through pipes, nothing printed. `KUBECONFIG=~/.kube/lsnsno.kubeconfig` for the shell of the test only.

| File | What |
|---|---|
| `00-namespace.yaml` | the namespace, the CNPG cluster, Valkey |
| `10-opensearch.yaml` | the OpenSearch cluster and the NetworkPolicy that limits it to its namespace and the operator |
| `secrets.sh` | the random Secrets `messages-secrets`, `opensearch-admin`, `messages-opensearch` (URL with the credentials) and `messages-oidc` (the Keycloak client secret is set to the same value by `oidc-client-secret.yaml`) |
| `oidc-client-secret.yaml` | a `kcadm` Job in `lsn-kc-test` setting the secret of the client `messages` |
| `messages-overlay.yaml` | the overlay of the chart: `openshift: true`, the upstream `main` images by digest, the real bucket, the lab realm |

## Order

```bash
export KUBECONFIG=~/.kube/lsnsno.kubeconfig        # this shell only
oc apply -f 00-namespace.yaml
```

**1. By the user: the SCC for the OpenSearch ServiceAccount** (granting a SCC is not something the assistant's session may apply; same as for `lasuite-prod` in WP-0003). Narrow: a ServiceAccount
`opensearch`, a Role with `use` on the SCC `lsn-opensearch` only, and a RoleBinding to that ServiceAccount only, in this namespace:

```bash
sed 's/__NAMESPACE__/lsn-messages-test/g' ../opensearch/rbac-per-namespace.yaml | oc apply -f -
oc auth can-i use scc/lsn-opensearch --as=system:serviceaccount:lsn-messages-test:opensearch      # yes
oc auth can-i use scc/lsn-opensearch --as=system:serviceaccount:lsn-messages-test:default         # no
```

**2. The Secrets**, then the OpenSearch cluster and the client secret of Keycloak:

```bash
./secrets.sh
oc apply -f oidc-client-secret.yaml
oc apply -f 10-opensearch.yaml
```

**3. By the user: the S3 Secret**, from their local files (the IAM user `lsnsno-s3`; the Secret of `lasuite-prod` is neither copied nor read):

```bash
read -rsp 'AWS_ACCESS_KEY_ID: ' AK; echo; read -rsp 'AWS_SECRET_ACCESS_KEY: ' SK; echo      # pasted from the local secret file, not echoed
oc create secret generic lasuite-s3 -n lsn-messages-test --from-env-file=<(printf 'AWS_ACCESS_KEY_ID=%s\nAWS_SECRET_ACCESS_KEY=%s\n' "$AK" "$SK")
unset AK SK
```

**4. The chart** (the local path while it is developed; the published one by digest afterwards). The source range of the NLB is the workstation's public address, never committed:

```bash
MYIP="$(curl -s https://checkip.amazonaws.com)/32"
helm upgrade --install messages <path>/lsn-messages/src/helm/messages -n lsn-messages-test -f messages-overlay.yaml \
  --set-json "pymta.service.loadBalancerSourceRanges=[\"$MYIP\"]"
```

Remove everything with `oc delete namespace lsn-messages-test`.
