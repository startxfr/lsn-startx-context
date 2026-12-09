# Identity tests on the SNO (WP-0007)

Throwaway namespaces `lsn-kc-test` (RHBK, CNPG mode 1, Keycloak, realm) and `lsn-kc-pg` (an existing CNPG cluster, mode 2). They are
not the platform of lsn-operator (`lasuite-prod` belongs to it). Random Secrets only, created through pipes, never printed or stored.
`KUBECONFIG=~/.kube/lsnsno.kubeconfig` for the shell of the test only.

| File | What |
|---|---|
| `00-rhbk.yaml` | namespace, OwnNamespace OperatorGroup, Subscription `stable-v26.6` pinned to `rhbk-operator.v26.6.9-opr.2`, Manual approval |
| `10-cnpg-mode1.yaml` | database mode 1: a CNPG cluster `keycloak-db` in the platform namespace |
| `20-keycloak.yaml` | the `Keycloak` resource on it and a Route (the operator will make its own) |
| `30-cnpg-mode2-existing.yaml`, `mode2.sh` | database mode 2: an existing cluster `shared-pg` in `lsn-kc-pg`, the role appended by JSON Patch guarded by `resourceVersion`, a CNPG `Database`, the credentials copied |
| `realm/` | the realm template (`realm-template.yaml.tpl`), the lab users, `render.sh` (Secrets, render, apply) |
| `50-kcadm-probe.yaml`, `60-kcadm-verify.yaml` | Jobs with `kcadm`: what the import created, the service account and the `lsn-operator` client of master (admin credentials by `secretKeyRef`, never printed) |
| `35-psql-check.yaml` | connects with the copied credentials and prints the role attributes |

Approve the InstallPlan only when its `clusterServiceVersionNames` is the pinned CSV:
`oc -n lsn-kc-test patch installplan <name> --type merge -p '{"spec":{"approved":true}}'`.
Remove everything: `oc delete namespace lsn-kc-test lsn-kc-pg`.

Browser test of the lab realm (user): Docs at https://docs-test.apps.lsnsno.startx.fr, users `docs1` and `docs2`, the password is the key `lab-password` of
the Secret `lsn-kc-clients` in `lsn-kc-test`: `oc -n lsn-kc-test get secret lsn-kc-clients -o jsonpath='{.data.lab-password}' | base64 -d`.
