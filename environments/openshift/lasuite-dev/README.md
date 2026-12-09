# The dev platform of the SNO (ADR-0021)

The SNO keeps one platform, `dev`, and one namespace per app ([ADR-0021](../../../docs/adr/ADR-0021-dev-environment-naming.md)). lsn-operator creates the `SuitePlatform` `dev` and one `Suite` per app
namespace; these folders hold what is installed **by hand** around it, until the operator takes each app over (Docs now, Drive and Messages in v0.7).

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

lsn-operator v0.4.0-rc.1 runs on the SNO: `SuitePlatform` `dev`, and the `Suite`s `docs`, `drive` and `messages` have written their Secrets. The old `SuitePlatform` `prod` is deleted.

| App | Proven on the dev platform (night of 2026-12-09) | Not proven |
|---|---|---|
| Keycloak | Ready at https://auth-dev.apps.lsnsno.startx.fr; realms `docs`, `drive`, `messages`; the three apps redirect to their realm | a real sign-in (needs the lab user's password, a step for the user) |
| Docs (operator) | `/` and `/api/v1.0/config/` 200; attachment through the media proxy 200 with a session, 403 without, one `nosniff`; the collaboration WebSocket answers 101 | sign-in |
| Drive (chart by hand) | chart `1.2.0-startx.3`; PostgreSQL verified (`PGSSLMODE=verify-full`) and migrated; media 200 with a session, 403 without, on the real bucket; upload 200 | sign-in; the Suite stays `Degraded` until the S3 policy is fixed |
| Messages (chart by hand) | chart `0.1.0-startx.5`, STARTX backend image; PostgreSQL verified; the Suite Secrets; inbound mail through the NLB on port 8025 delivered; a GTUBE mail stored as spam and a clean one not (rspamd, Valkey and unbound under `restricted-v2`); import `PUT` and multipart (AWS upload id with a dot) on the real bucket, CORS preflight from `messages-dev` | search (OpenSearch waits for the SCC grant), sign-in, the `search-index` Job |

Waiting: the two steps for the user below; then re-run the `search-index` Job and the search proof for Messages. The namespaces `lasuite-prod`, `lsn-docs-test`, `lsn-drive-test`, `lsn-messages-test`, `lsn-kc-test` and `lsn-kc-pg`
still exist: the permission check of the assistant's session refused to delete them (destructive), so the user does it (step 3).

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

3. **Delete the retired namespaces** (the assistant's session may not; everything in them is a throwaway lab, and the dev apps above replace it). `lasuite-prod` holds only the unused RHBK operator and the first copy of `lasuite-s3` (the three dev namespaces have their own):

   ```bash
   export KUBECONFIG=~/.kube/lsnsno.kubeconfig
   oc delete namespace lasuite-prod lsn-docs-test lsn-drive-test lsn-messages-test lsn-kc-test lsn-kc-pg
   ```

4. **A real sign-in on the three apps** (the lab user `docs1` exists in each realm; its password is the key `lab-password` of `lsn-kc-clients`, which no session reads):

   ```bash
   oc -n lasuite-dev get secret lsn-kc-clients -o jsonpath='{.data.lab-password}' | base64 -d; echo
   ```

   then sign in as `docs1` at https://docs-dev.apps.lsnsno.startx.fr, https://drive-dev.apps.lsnsno.startx.fr and https://messages-dev.apps.lsnsno.startx.fr (each realm is separate).

5. **DNS for inbound mail (only if the lab domain must receive mail from the Internet)**: nothing is published today (the DKIM and relay records were deleted on 2026-12-09), and the NLB of the new Messages
   Service has a new host name. When the Service exists, read it with `oc -n lasuite-dev-messages get svc messages-pymta -o jsonpath='{.status.loadBalancer.ingress[0].hostname}'`, then in Route53
   (zone `lsnsno.startx.fr`, the zone id from `aws route53 list-hosted-zones-by-name --dns-name lsnsno.startx.fr`), a CNAME for the MX host and an MX record:

   ```bash
   ZONE=...; NLB=<the host name read above>
   aws route53 change-resource-record-sets --hosted-zone-id "$ZONE" --change-batch "{\"Changes\":[
     {\"Action\":\"UPSERT\",\"ResourceRecordSet\":{\"Name\":\"mx.mail.lsnsno.startx.fr\",\"Type\":\"CNAME\",\"TTL\":300,\"ResourceRecords\":[{\"Value\":\"$NLB\"}]}},
     {\"Action\":\"UPSERT\",\"ResourceRecordSet\":{\"Name\":\"mail.lsnsno.startx.fr\",\"Type\":\"MX\",\"TTL\":300,\"ResourceRecords\":[{\"Value\":\"10 mx.mail.lsnsno.startx.fr\"}]}}]}"
   ```

   The Service listens on port 8025 for the test (outbound 25 is filtered on the workstation's network): real mail from the Internet needs port 25 on the NLB, which is a separate decision.
