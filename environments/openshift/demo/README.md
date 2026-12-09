# The demo: La Suite numérique on an OpenShift 4.22 cluster (WP-0013 L2)

`make demo-deploy` puts **a platform `demo` with its own managed Keycloak and one Suite with Docs, Drive and Messages in one realm** on an OpenShift 4.22 cluster, so that the single sign-on (silent login) and
the global logout (OIDC back-channel logout) of [ADR-0022](../../../docs/adr/ADR-0022-single-sign-on-and-global-logout.md) can be shown. `make demo-destroy` removes it. Both are idempotent: run them again
after a failure. The guide for a person starting from an empty cluster is `docs/guides/demo-on-openshift.md` (L3, lsn-documentaliste), written from this folder.

| What | Name |
|---|---|
| platform (cluster-scoped `SuitePlatform`) | `demo`, namespace **`lasuite-demo`**: the RHBK operator (an `OperatorGroup` and a `Subscription`, Manual approval, pinned CSV), the managed Keycloak `demo-keycloak` and its database |
| Suite | `demo`, namespace **`lasuite-demo-suite`**: Docs (the operator deploys it), Drive and Messages (their charts, by hand until operator `v0.7`), a dedicated OpenSearch, the realm **`demo`** |
| hosts | `auth-demo`, `docs-demo`, `drive-demo`, `messages-demo` under the router wildcard domain of the cluster (read from `ingresses.config/cluster`, or `DOMAIN`) |
| S3 | the three buckets `startx-lsnsno-demo-docs`, `-drive`, `-messages` (`PREFIX`, `REGION`), created once by the person with AWS access ([../s3/s3-sets.md](../s3/s3-sets.md), set `demo`); their Secret `lasuite-s3` is in `lasuite-demo-suite` |
| lab user | `demo` (`demo@example.com`) in the realm, with a password generated into `~/.config/lsn/secrets/lsn-demo.env` (mode 600, key `DEMO_USER_PASSWORD`) on first use, and a Messages mailbox |

## Before the first run

1. **The cluster**: OpenShift 4.22, `cluster-admin`, a default `StorageClass`, the router wildcard domain; `KUBECONFIG` pointing at it (the script refuses to guess and refuses `~/.kube/config`).
2. **The operators and the SCC, once**: lsn-operator (its `CatalogSource` and `Subscription`), CloudNativePG, cert-manager, the OpenSearch operator, and the SCC `lsn-opensearch` of ADR-0020 ([../opensearch/](../opensearch/README.md)). The RHBK operator is
   installed by the demo itself, in `lasuite-demo`.
3. **The S3 buckets and their Secret**, by the person with AWS access: `AWS_PROFILE=... ../s3/create-s3-set.sh demo` (buckets, CORS, IAM user and policy; it creates the Secret `lasuite-s3` in `lasuite-demo-suite` if that namespace
   exists, else run `NAMESPACE=lasuite-demo-suite ../s3/create-s3-set.sh demo --secret-only` after the first `make demo-deploy` has created the namespace, then run `make demo-deploy` again).
4. **The charts of Drive and Messages and their STARTX images** are published and pinned by digest (Drive chart `1.2.0-startx.4` with the image `drive-backend:1.2.0-startx.1`, Messages chart `0.1.0-startx.9` with the image
   `messages-backend:0.10.0-startx.3`, both with the single sign-on settings of WP-0013). `DRIVE_CHART` and `MESSAGES_CHART` (an `oci://...@sha256:...` reference each) override the chart; a value of `PIN` skips that chart
   and the script says so (Docs and the identity work without them).

```bash
export KUBECONFIG=~/.kube/lsnsno.kubeconfig        # the demo cluster
make demo-preflight                                # read only: the prerequisites above
make DRY_RUN=yes demo-deploy                       # print and validate, change nothing
make demo-deploy                                   # asks for confirmation; CONFIRM=yes to skip
make demo-status
make demo-destroy                                  # asks for confirmation; CONFIRM=yes to skip
```

## What `make demo-deploy` does, in order

1. Creates the two namespaces, the `OperatorGroup` and the `Subscription` of the RHBK operator in `lasuite-demo`, **approves the one InstallPlan of the pinned CSV** (any other plan is left for you) and waits for the CSV.
2. Checks that the Secret `lasuite-s3` is in `lasuite-demo-suite`, and stops with the command to run if not.
3. Applies the `SuitePlatform` `demo` and waits for `IdentityReady` (the database, then Keycloak, then the `lsn-operator` client).
4. Applies the `Suite` and the Docs resource, the RBAC of the OpenSearch ServiceAccount (**before** the OpenSearch cluster, ADR-0020), the random Secrets (`drive-secrets`, `messages-secrets`, `opensearch-admin`, `messages-opensearch`,
   through pipes), and the OpenSearch cluster; waits for the realm and its clients, for Docs and for OpenSearch.
5. Installs the Drive and Messages charts with the overlays, when pinned.
6. Creates the user `demo` in the realm with `kcadm.sh` inside the Keycloak pod (the password goes through the standard input, never to a file of the repository) and the Messages mailbox of the user.

## Safety

- **It touches only** the two namespaces (with the RHBK `Subscription`, `CSV` and `OperatorGroup` of the first) and the cluster-scoped `SuitePlatform` `demo`. `make demo-destroy` deletes the Suite (its `deletionPolicy: Delete` removes the
  realm), the two releases, the `SuitePlatform`, the Subscription, CSV and OperatorGroup, then the namespaces. It refuses names that look like another environment, and a platform namespace owned by another platform.
- **It never deletes an S3 bucket.** The objects of the three buckets are removed only with `EMPTY_BUCKETS=yes` (`aws s3 rm --recursive`, with your AWS profile). The IAM user, the policy and the Secret are not touched.
- **No secret** is printed or written into the repository. The generated lab password is the only secret kept, in `~/.config/lsn/secrets/lsn-demo.env`; `make demo-destroy` leaves it.
- **The demo needs `cluster-admin`**: it creates an OLM subscription and namespaces and approves an InstallPlan. Read `scripts/demo.sh` first; `--dry-run` shows every command.

## Not tested yet

Nothing here has been applied: the script was checked with `--dry-run` on the SNO (the preflight, the plan, and server-side validation of the manifests where the namespaces exist). The real run waits for the `v0.6` release
candidate of lsn-operator (O1 to O4: the owner tag, the back-channel logout URL, `extraClients`, the Docs values) and for the published charts and images. Known gaps to check on the first run: the approval of the InstallPlan in a fresh
namespace, the name of the OpenSearch CA Secret (`opensearch-ca`) created by the OpenSearch operator, and the Keycloak pod name `demo-keycloak-0`.
