# Keycloak of the dev platform (namespace `lasuite-dev`)

Red Hat build of Keycloak, as in the WP-0007 lab: the RHBK operator (Subscription `rhbk-operator`, channel `stable-v26.6`, pinned CSV `rhbk-operator.v26.6.9-opr.2`, Manual approval, OwnNamespace OperatorGroup;
the manifest is [../../subscriptions/rhbk.yaml](../../subscriptions/rhbk.yaml)), a Keycloak on its own CNPG cluster, three realms. lsn-operator declares it **external** (`realmManagement: None`, url
https://auth-dev.apps.lsnsno.startx.fr) until operator v0.5, so the realms and their clients are ours.

| File | What |
|---|---|
| `00-keycloak-db.yaml` | CNPG cluster `keycloak-db` (database mode 1 of lsn-operator ADR-0014, by hand) |
| `10-keycloak.yaml` | the `Keycloak` CR `keycloak` and its Route `auth-dev.apps.lsnsno.startx.fr` (edge TLS) |
| `realms.sh` | `secrets` creates the random Secrets once (`lsn-kc-clients` here, `<app>-oidc` in each app namespace, never printed), `apply` imports the three realms, `print` renders them |
| `realm/` | the realm template of WP-0007 and the two lab users; `realms.sh` keeps one client per realm (the realm `messages` also keeps `serviceaccount-messages`, for `identity_sync`) |

- The admin credentials are the Secret `keycloak-initial-admin` (keys `username`, `password`), created by the RHBK operator and never read by hand.
- RHBK serves plain HTTP on its Service: server-side calls use `http://keycloak-service.lasuite-dev.svc:8080/realms/<app>` (the `internalIssuer` key of `<app>-oidc`), the browser the public name, whose
  router certificate is self-signed.
- Each realm has the lab users `docs1` and `docs2`; their password is the key `lab-password` of `lsn-kc-clients` (read it yourself, `oc -n lasuite-dev get secret lsn-kc-clients -o jsonpath='{.data.lab-password}' | base64 -d`).
- Apply order: `oc apply -f 00-keycloak-db.yaml`, then `10-keycloak.yaml`, then `./realms.sh secrets` and `./realms.sh apply`. `KUBECONFIG=~/.kube/lsnsno.kubeconfig` for the shell only.
- **The key `messages-sa` of `lsn-kc-clients` is stale (2026-12-09).** The secret of the client `serviceaccount-messages` was reset in the realm `messages` to test `identity_sync`
  (T1 of the v0.5 plan, [findings](../../../../docs/analysis/openshift-readiness/keycloak-v0.5-lab-findings.md)); the new value was never stored. The running Messages deployment does not use the client
  (no `IDENTITY_PROVIDER` in its overlay), so nothing breaks; do not trust that key. The realms are recreated by the operator at the v0.5 gate (T14).
