# The dev platform of the SNO (ADR-0021)

The SNO keeps one platform, `dev` ([ADR-0021](../../../docs/adr/ADR-0021-dev-environment-naming.md)). lsn-operator creates the `SuitePlatform` `dev`; **`allinone` is the only test `Suite` of the platform**: since the user decision of
2026-12-10 the per-app `Suite`s `docs`, `drive` and `messages` (`lasuite-dev-docs`, `-drive`, `-messages`, hosts `*-dev`, one realm each) are retired, with everything they deployed. The `Suite` deploys Docs, Drive and Messages itself
since the **v0.7 gate** ([v0.7-gate.md](v0.7-gate.md), run on 2026-12-10) and nothing is installed by hand: the folder is one `00-suite.yaml` and its README.

| Namespace | Content | Folder |
|---|---|---|
| `lasuite-operator` | lsn-operator | |
| `lasuite-dev` | the `SuitePlatform` `dev`; the RHBK operator by hand; the Keycloak `dev-keycloak`, its CNPG cluster `dev-keycloak-db` and the realm `allinone` (host `auth-dev`) are run by lsn-operator since the v0.5 gate (the realms `docs`, `drive`, `messages` went with their `Suite`s); the shared OpenSearch `dev-opensearch` | [keycloak/](keycloak/README.md) |
| `lasuite-dev-allinone` | the all-in-one `Suite` `allinone`: Docs, Drive and Messages in one realm (hosts `*-aio`), for the single sign-on and the global logout | [allinone/](allinone/README.md) |

Hosts are under `apps.lsnsno.startx.fr`. S3: the three lab buckets and the IAM user `<lab-app-iam-user>` of [../s3/](../s3/README.md), the Secret `lasuite-s3` copied by the user into the app namespace (`lasuite-dev-allinone` uses the buckets of the set `aio`, [../s3/s3-sets.md](../s3/s3-sets.md)).
`retired-test-beds/` is the record of the old lab (`lsn-docs-test`, `lsn-drive-test`, `lsn-messages-test`, `lsn-kc-test`, `lsn-kc-pg`, `lasuite-prod`): the scripts there name namespaces that no longer exist.
`KUBECONFIG=~/.kube/lsnsno.kubeconfig` for the shell of the work only, never `~/.kube/config`.

[scripts/trace.sh](scripts/trace.sh): read-only BEFORE/AFTER trace of the pods (UIDs, restarts), Keycloak, operator, Suites and images, and `trace.sh compare BEFORE AFTER` to list what rolled; `--wait` for the operator to reconcile first.

## State (2026-12-09, evening, after the v0.5.0 release)

*Historical: the table below is the proof of the per-app dev `Suite`s `docs`, `drive` and `messages`, retired on 2026-12-10 (see above); the facts hold for the apps, whoever deploys them.*

lsn-operator v0.5.0 runs on the SNO (OLM upgrade from `v0.5.0-rc.1`, InstallPlan `install-gt7qd`; the morning proofs below were made with v0.4.0): `SuitePlatform` `dev`, and the `Suite`s `docs`, `drive` and `messages` are all `Available` (no `Degraded` condition) since the IAM policies were fixed. The old `SuitePlatform` `prod` and the
old lab namespaces are deleted: the SNO holds `lasuite-operator`, `lasuite-dev` and `lasuite-dev-{docs,drive,messages}`.

| App | Proven on the dev platform (2026-12-09) |
|---|---|
| Keycloak | **managed by lsn-operator v0.5.0** (gate of 2026-12-09, run on `v0.5.0-rc.1`, [v0.5-gate.md](v0.5-gate.md)): `dev-keycloak` Ready at https://auth-dev.apps.lsnsno.startx.fr on `dev-keycloak-db` (`verify-full`, CA through `spec.truststores`, Secret with `ca.crt` only); realms `docs`, `drive`, `messages` and their clients created by the operator, equal to the reference except the two authenticator configurations, which are now set; a setting changed by hand is set back in about 3 minutes; a deleted client comes back with a new secret within one reconcile (10 minutes) and Docs rolls by itself; `ProviderMissing` without the RHBK Subscription. Lab user `docs1` recreated by hand in each realm (password in `lab-users`). Browser sign-ins as `docs1` on the three apps: **done (step 9)**; Messages needed a lab mailbox, created by lsn-assist |
| Docs (operator) | sign-in; `/` and `/api/v1.0/config/` 200; attachment through the media proxy 200 with a session, 403 without, one `nosniff`; the collaboration WebSocket answers 101 |
| Drive (chart by hand) | chart `1.2.0-startx.5` (moved on 2026-12-10 with the STARTX backend `1.2.0-startx.1`: `SESSION_ENGINE=cached_db`, `OIDC_OP_URL`, back-channel logout 204); sign-in; PostgreSQL verified (`PGSSLMODE=verify-full`) and migrated; media 200 with a session, 403 without, on the real bucket; upload 200; Suite `Available` |
| Messages (chart by hand) | chart `0.1.0-startx.10` and STARTX backend `0.10.0-startx.4` (moved on 2026-12-10: `OIDC_OP_URL`, back-channel logout 204); sign-in; PostgreSQL verified; the Suite Secrets; inbound mail through the NLB on port 8025 delivered; a GTUBE mail stored as spam and a clean one not (rspamd, Valkey and unbound under `restricted-v2`); import `PUT` and multipart (AWS upload id with a dot) on the real bucket, CORS preflight from `messages-dev`; **search**: the `search-index` Job created the index `messages` on the dedicated OpenSearch (TLS, CA from the Secret), a mail delivered through the NLB is found by the API search within 30 s (periodic reindex) and an unknown word finds nothing; Suite `Available` |

Still open: DNS for inbound mail from the Internet (step 5, only if the lab domain must receive real mail), and two points found on the morning of 2026-12-09, see
[allinone/README.md](allinone/README.md#lessons-of-the-hand-install-v05-to-v06-kept-for-the-record): the OpenSearch operator never creates its bootstrap pod when the ServiceAccount is missing at the first reconcile, and the Celery beat dies silently when it starts before the `migrate` Job.

The `v0.5` gate is closed ([v0.5-gate.md](v0.5-gate.md), steps 1 to 10): the three browser sign-ins as `docs1` on the realms of the operator were done, so the Drive and Messages sign-in rows above hold on the managed Keycloak.

State on 2026-12-10 (evening): lsn-operator **v0.7.0** runs on the SNO (OLM upgrade from `v0.7.0-rc.1`, InstallPlan `install-mrfrh`); the `v0.7` gate is closed ([v0.7-gate.md](v0.7-gate.md), steps 1 to 6). The `Suite`s `allinone` and `demo` deploy their apps themselves on suite release `2027.1.0-alpha.5` (nothing is installed by hand any more); the per-app test `Suite`s `docs`, `drive` and `messages` were retired after the gate, by the user's decision. Before that, on the same day: lsn-operator **v0.6.0** ran on the SNO (OLM upgrade from `v0.6.0-rc.2`, InstallPlan `install-jpgwc`); the `v0.6` gate is closed ([v0.6-gate.md](v0.6-gate.md), steps 1 to 8). Next: `v0.8` ([WP-0010](../../../docs/wp/WP-0010-release-roadmap.md)).

State on 2026-12-10 (late, UTC): lsn-operator **v0.8.0** runs on the SNO (OLM upgrade from `v0.8.0-rc.1`, InstallPlan `install-7h42f`, CSV `lsn-operator.v0.8.0` `Succeeded` at 22:39:31Z); the `v0.8` gate is closed ([v0.8-gate.md](v0.8-gate.md)). The `Suite` `allinone` runs suite release `2027.1.0-alpha.8` with the file scanner (`allinone/00-suite.yaml`), and so does the demo. The Drive SDK values of the Messages attach are set by the operator since `v0.8.1`; the live patch of the workaround was removed on 2026-12-10 (about 23:46Z), so the note about re-applying `00-suite.yaml` no longer applies.

State on 2026-12-11 (UTC, about 01:03): both `Suite`s of the SNO run suite release **`2027.1.0-alpha.9`** on operator **`v0.8.1`** (no operator change), with the file scanner in both. `allinone` was applied from the committed file at 01:01:24Z, after an `oc diff` that showed only the version; the demo through `make demo-deploy` from 01:02:40Z to 01:03:22Z. Docs rolled once on each `Suite` (`docs-backend` `6.1.1-startx.3`, the patch that keeps a file without a verdict, [ADR-0025](../../../docs/adr/ADR-0025-docs-keeps-a-file-on-unknown-verdict.md)); nothing else rolled, the Keycloak UIDs are unchanged, and both `Suite`s are `Available` and `AppsReady`. `rescan_unknown_attachments --dry-run` on `allinone` reports 0 attachments to analyse again, 0 too large to scan and 1 skipped. Next: `v0.9` ([WP-0010](../../../docs/wp/WP-0010-release-roadmap.md)).

State on 2026-12-22 (UTC, late): after the incident of the morning (the teardown of an e2e test run deleted every `Suite` and `SuitePlatform` of the lab), the lab was rebuilt from lsn-operator **`v0.11.2`**, see [v0.11.2-rebuild.md](v0.11.2-rebuild.md). The operator runs through OLM (InstallPlan `install-p2brn`, channel `candidate-v0`); the platforms `dev` and `demo` are `httpsOnly`; the `Suite`s `allinone` and `demo` run suite release `2027.1.0-alpha.15` on new buckets and IAM users. The realm users come from [scripts/realm-users.sh](../scripts/realm-users.sh), run by a person (an admin with user-management roles only, and the test user), and the Messages mailboxes from [scripts/messages-autojoin.sh](../scripts/messages-autojoin.sh). The probe after the rebuild passed (2192 requests, all 200). The lab keeps `kubeadmin` as its cluster access (a demo lab, user decision). Open: the old access keys and the old buckets (the user), and the B9 items E9, B4 and E3.

State on 2026-12-23 (UTC, about 00:48): the lab runs lsn-operator **`v0.11.3`** (OLM upgrade from `v0.11.2`, InstallPlan `install-d794d`, CSV `Succeeded` at 00:41:40Z), see [2026-12-23-operator-v0.11.3.md](2026-12-23-operator-v0.11.3.md). F19 is closed on the lab: the leader-election ClusterRole that OLM promotes can read or change only the operator's own Lease; it can still create Leases and Events in any namespace (create cannot be limited by name), and read namespaces. No app rolled, and the probe across the upgrade passed (2184 requests, all 200).

State on 2026-12-28 (UTC): the lab runs lsn-operator **`v0.11.4`** (OLM upgrade from `v0.11.3`, InstallPlan `install-4t7wb`, CSV `Succeeded` at 23:43:54Z on 2026-12-27), see [2026-12-28-operator-v0.11.4.md](2026-12-28-operator-v0.11.4.md). `v0.11.4` is the patch of the `NamespaceConflict` bug (a platform acting in a namespace that another platform owns), cut from `release/0.11`. No Running pod changed, and the probe across the upgrade passed (2168 requests, all 200).

## Known behaviour: API outages during certificate rotation

On a single-node cluster, every new revision of the `kube-apiserver` static pod stops the API for 40 s to a few minutes, so the controllers lose their leader lease and restart
(`kube-controller-manager`, CloudNativePG, cert-manager, OpenShift GitOps, the OpenSearch operator, lsn-operator). It is expected, not a fault. They recover by themselves.
On 2026-12-09, about 24 h after install, the first-day rotation of the install-time certificates rolled out revisions 14 to 18:
- revision 14: 03:58 UTC;
- revisions 15 and 16: 05:05 and 05:07 UTC;
- revision 17: 08:29 UTC;
- revision 18: 09:52 UTC.

The cause was found by lsn-assist, read-only. etcd, the io1 volume and memory are healthy: no leader change, fsync p99 about 11 ms, no OOM.
The next rotations are expected around early January 2027: avoid long proof or e2e runs across them, or retry on `connection refused`.
The user decided on 2026-12-09 to leave the leader-election timings of lsn-operator at their defaults.

## Known behaviour: the ReplicaSet quota of Argo CD (`openshift-gitops`)

The namespace `openshift-gitops` has a ResourceQuota `count/replicasets.apps` of 40. The 7 Deployments of Argo CD each keep up to 10 old ReplicaSets (`revisionHistoryLimit` 10),
so after enough updates they can use more than the 40 that the quota allows. When the quota is full, a new ReplicaSet cannot be created: the Deployments stop rolling out and the pods keep their old images.
Nothing alarms: look for a Deployment that is not `NewReplicaSetAvailable` and for events that mention the quota.

- It happened: from 2026-12-15 22:12 UTC to 2026-12-20 19:11 UTC the lab ran Argo CD images older than its GitOps operator declares. It was fixed on 2026-12-20, with the user's go, by deleting 33 old ReplicaSets. **It will fill again** with the next updates.
- To check, read only: `oc -n openshift-gitops describe resourcequota` (the line `count/replicasets.apps`), then the Deployments (check 0.7 of [v0.11-gate.md](v0.11-gate.md)): every one observed and `NewReplicaSetAvailable`.
- To clear it, with the user's go and the rule that only a ReplicaSet with **0 replicas** is ever deleted: list them first (`oc -n openshift-gitops get rs -o json | jq -r '.items[] | select(.spec.replicas == 0) | .metadata.name'`), and delete the oldest ones by name.
- A lasting fix is a decision of the user and is not made here: a larger quota, or a smaller `revisionHistoryLimit` on the Argo CD Deployments (the GitOps operator manages them, so a change made by hand on a Deployment is likely to be reverted: check where the operator takes the setting before choosing).
- Run the check before a gate, and after any `v0.x` upgrade of the lab that goes through Argo CD.

## Morning checklist for the person with AWS and cluster-admin access (steps 1 to 4 done on 2026-12-09, kept as the record of what was needed)

1. **AWS, once** (the profile that created the buckets): give `<lab-app-iam-user>` the right to read the CORS of the buckets, which lsn-operator checks. Today `s3:GetBucketCORS` is denied on the three buckets:

   ```bash
   export AWS_PROFILE=PROFILE AWS_REGION=eu-north-1
   cd environments/openshift/s3
   for APP in docs drive messages; do
     B="$DEV_PREFIX-$APP"   # DEV_PREFIX: the common prefix of the lab dev buckets, from the local file of the user
     aws iam put-user-policy --user-name <lab-app-iam-user> --policy-name "$B-access" --policy-document "$(sed "s/__BUCKET__/$B/g" iam-policy.json)"
   done
   ```

2. **OpenShift, once**: let the OpenSearch ServiceAccount of the Messages namespace use the dedicated SCC `lsn-opensearch` (ADR-0020). A grant of a SCC is not something the assistant's session may apply:

   ```bash
   export KUBECONFIG=~/.kube/lsnsno.kubeconfig
   cd environments/openshift
   sed 's/__NAMESPACE__/lasuite-dev-messages/g' opensearch/rbac-per-namespace.yaml | oc apply -f -
   oc auth can-i use securitycontextconstraints/lsn-opensearch -n lasuite-dev-messages --as=system:serviceaccount:lasuite-dev-messages:opensearch   # yes
   ```

   Apply this **before** the OpenSearch cluster: applied after, the cluster stays without its bootstrap pod and must be deleted and applied again (see [allinone/README.md](allinone/README.md#lessons-of-the-hand-install-v05-to-v06-kept-for-the-record)).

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
