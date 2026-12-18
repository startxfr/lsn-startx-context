# Messages chart tests on the SNO (WP-0006)

Throwaway namespace `lsn-messages-test`: a CNPG cluster `pg`, one Valkey, a dedicated single-node OpenSearch (TLS, the SCC `lsn-opensearch` of ADR-0020), the Messages release,
OIDC through the RHBK lab realm of `lsn-kc-test` (client `messages` of the realm `lsn-docs-test-lab`, see `../identity-test`), and **the real S3 bucket
`<lab-dev-messages-bucket>`** (in the lab region, CORS PUT). Random Secrets through pipes, nothing printed. `KUBECONFIG=~/.kube/lsnsno.kubeconfig` for the shell of the test only.

| File | What |
|---|---|
| `00-namespace.yaml` | the namespace, the CNPG cluster, Valkey |
| `10-opensearch.yaml` | the OpenSearch cluster and the NetworkPolicy that limits it to its namespace and the operator |
| `secrets.sh` | the random Secrets `messages-secrets`, `opensearch-admin`, `messages-opensearch` (URL with the credentials) and `messages-oidc` (the Keycloak client secret is set to the same value by `oidc-client-secret.yaml`) |
| `oidc-client-secret.yaml` | a `kcadm` Job in `lsn-kc-test` setting the secret of the client `messages` |
| `20-issuer.yaml` | a self-signed cert-manager Issuer for the STARTTLS certificate of pymta (test only) |
| `messages-relay.yaml` | the outbound relay (not applied since 2026-12-09, see step 5): an authenticated SMTP relay on 587 with STARTTLS, read from the Secret `messages-smtp-relay` (keys `host`, `username`, `password`) |
| `messages-overlay.yaml` | the overlay of the chart: `openshift: true`, the upstream `main` images by digest, the real bucket, the lab realm, the spam filter (stock rspamd, Valkey and unbound by digest) |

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

**3. By the user: the S3 Secret**, from their local files (the IAM user `<lab-app-iam-user>`; the Secret of `lasuite-prod` is neither copied nor read):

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

**5. Outbound mail (optional; removed from this test bed on 2026-12-09).** The relay was used once for the DKIM proof and its Secret, its sender identity and the DKIM TXT record were deleted afterwards: the release runs **without `messages-relay.yaml`**, so `MTA_OUT_MODE` is the application default (`direct`, no relay variable is set) and the mail domain `mail.lsnsno.startx.fr` of the test mailbox has **no DKIM record published any more** (its key is still in the database). To send again, publish the record, create the Secret as below and add `-f messages-relay.yaml`. The user creates the relay settings as one Secret, from their local files, with the same prompt method (the host is in the Secret too, so that nothing in this
repository names the relay):

```bash
read -rp 'relay host:port (587, STARTTLS): ' RH; read -rp 'username: ' RU; read -rsp 'password: ' RP; echo
oc create secret generic messages-smtp-relay -n lsn-messages-test --from-env-file=<(printf 'host=%s\nusername=%s\npassword=%s\n' "$RH" "$RU" "$RP")
unset RH RU RP
```

then `-f messages-relay.yaml` on the `helm upgrade` of step 4. The mail domain of the test mailbox needs its DKIM record published (`stmessages._domainkey.<domain>`, the value is printed by
`MailDomain.get_expected_dns_records()` in a Django shell) and the sender domain verified on the relay side.

Remove everything with `oc delete namespace lsn-messages-test`.
