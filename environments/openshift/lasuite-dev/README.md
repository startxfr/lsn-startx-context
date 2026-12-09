# The dev platform of the SNO (ADR-0021)

The SNO keeps one platform, `dev`, and one namespace per app ([ADR-0021](../../../docs/adr/ADR-0021-dev-environment-naming.md)). lsn-operator creates the `SuitePlatform` `dev` and one `Suite` per app
namespace; these folders hold what is installed **by hand** around it, until the operator takes each app over (Docs now, Drive in v0.6, Messages in v0.8).

| Namespace | Content | Folder |
|---|---|---|
| `lasuite-operator` | lsn-operator | |
| `lasuite-dev` | the `SuitePlatform` `dev`; the RHBK operator, the Keycloak `keycloak` on its own CNPG cluster, three realms `docs`, `drive`, `messages` (host `auth-dev`) | [keycloak/](keycloak/README.md) |
| `lasuite-dev-docs` | a `Suite`: the operator deploys Docs (host `docs-dev`) | [docs/](docs/README.md) |
| `lasuite-dev-drive` | a `Suite`: the operator provides PostgreSQL, Valkey and the S3 Secret; the STARTX Drive chart is installed by hand (host `drive-dev`) | [drive/](drive/README.md) |
| `lasuite-dev-messages` | a `Suite`, same as Drive, plus a dedicated OpenSearch, rspamd and an NLB for inbound mail (host `messages-dev`) | [messages/](messages/README.md) |

Hosts are under `apps.lsnsno.startx.fr`. S3: the three lab buckets and the IAM user `lsnsno-s3` of [../s3/](../s3/README.md), the Secret `lasuite-s3` copied by the user into the three app namespaces.
`retired-test-beds/` is the record of the old lab (`lsn-docs-test`, `lsn-drive-test`, `lsn-messages-test`, `lsn-kc-test`, `lsn-kc-pg`, `lasuite-prod`): the scripts there name namespaces that no longer exist.
`KUBECONFIG=~/.kube/lsnsno.kubeconfig` for the shell of the work only, never `~/.kube/config`.

## State (2026-12-09, night)

| Done | Waiting |
|---|---|
| namespaces; RHBK `rhbk-operator.v26.6.9-opr.2` in `lasuite-dev`; Keycloak Ready at https://auth-dev.apps.lsnsno.startx.fr; realms `docs`, `drive`, `messages`; Secrets `<app>-oidc` in the three namespaces; `lasuite-s3` copied by the user; Secrets `messages-secrets`, `opensearch-admin`, `messages-opensearch`, `drive-secrets`; the OpenSearch cluster and the Issuer applied in `lasuite-dev-messages` | the SCC grant of the OpenSearch ServiceAccount (user, below); the policy of `lsnsno-s3` (user, below); the Suites of lsn-operator (v0.4.0-rc.1 on the SNO, then `dev` and the Suites); then the installs of Drive and Messages on the Suite Secrets; the deletion of `lasuite-prod` (after the operator has deleted `SuitePlatform` `prod`) and of the `lsn-*-test` namespaces (after the dev apps are proven) |

## Morning checklist for the person with AWS and cluster-admin access

1. **AWS, once** (the profile that created the buckets): give `lsnsno-s3` the right to read the CORS of the buckets, which lsn-operator checks. Today `s3:GetBucketCORS` is denied on the three buckets:

   ```bash
   export AWS_PROFILE=PROFILE AWS_REGION=eu-north-1
   cd environments/openshift/s3
   for APP in docs drive messages; do
     B="startx-lsnsno-$APP"
     aws iam put-user-policy --user-name lsnsno-s3 --policy-name "$B-access" --policy-document "$(sed "s/__BUCKET__/$B/g" iam-policy.json)"
   done
   ```

2. **OpenShift, once**: let the OpenSearch ServiceAccount of the Messages namespace use the dedicated SCC `lsn-opensearch` (ADR-0020). A grant of a SCC is not something the assistant's session may apply:

   ```bash
   export KUBECONFIG=~/.kube/lsnsno.kubeconfig
   cd environments/openshift
   sed 's/__NAMESPACE__/lasuite-dev-messages/g' opensearch/rbac-per-namespace.yaml | oc apply -f -
   oc auth can-i use securitycontextconstraints/lsn-opensearch -n lasuite-dev-messages --as=system:serviceaccount:lasuite-dev-messages:opensearch   # yes
   ```

   The OpenSearch cluster is already applied: its pods start as soon as the ServiceAccount exists.

3. **DNS for inbound mail (only if the lab domain must receive mail from the Internet)**: nothing is published today (the DKIM and relay records were deleted on 2026-12-09), and the NLB of the new Messages
   Service has a new host name. When the Service exists, read it with `oc -n lasuite-dev-messages get svc messages-pymta -o jsonpath='{.status.loadBalancer.ingress[0].hostname}'`, then in Route53
   (zone `lsnsno.startx.fr`, the zone id from `aws route53 list-hosted-zones-by-name --dns-name lsnsno.startx.fr`), a CNAME for the MX host and an MX record:

   ```bash
   ZONE=...; NLB=<the host name read above>
   aws route53 change-resource-record-sets --hosted-zone-id "$ZONE" --change-batch "{\"Changes\":[
     {\"Action\":\"UPSERT\",\"ResourceRecordSet\":{\"Name\":\"mx.mail.lsnsno.startx.fr\",\"Type\":\"CNAME\",\"TTL\":300,\"ResourceRecords\":[{\"Value\":\"$NLB\"}]}},
     {\"Action\":\"UPSERT\",\"ResourceRecordSet\":{\"Name\":\"mail.lsnsno.startx.fr\",\"Type\":\"MX\",\"TTL\":300,\"ResourceRecords\":[{\"Value\":\"10 mx.mail.lsnsno.startx.fr\"}]}}]}"
   ```

   The Service listens on port 8025 for the test (outbound 25 is filtered on the workstation's network): real mail from the Internet needs port 25 on the NLB, which is a separate decision.
