# Try La Suite numérique on OpenShift: the demo

This guide takes you from a bare OpenShift 4.22 cluster to Docs, Drive and Messages running under
lsn-operator, with **one sign-in for the three apps** and **one sign-out that closes them all**. The
whole thing goes up with `make demo-deploy` and comes down with `make demo-destroy`.

The guide is written for a person with `cluster-admin` on an OpenShift 4.22 cluster who has not used
lsn-operator before. Names such as `apps.example.com` are placeholders: replace them with your own.

> **Status.** The guide follows the scripts of [environments/openshift/demo](../../environments/openshift/demo/README.md)
> ([WP-0013](../wp/WP-0013-single-sign-on-and-global-logout.md), L2). **The text below describes the demo for lsn-operator
> `v0.7`, where the `Suite` creates Docs, Drive and Messages itself; that version has run once on the STARTX lab on 2026-12-10, in place over a demo made with `v0.6` (operator `v0.7.0-rc.1`: the `Suite` on `2027.1.0-alpha.5` with every condition `True`, `AppsReady` included, the three apps answering 200), and a clean install of it has not run yet**. The runs reported next were made with the previous version of the folder, for operator
> `v0.6`, where Drive and Messages were installed with Helm. A demo made with `v0.6` is moved by the steps of
> [Upgrade a demo made with operator v0.6](../../environments/openshift/demo/README.md#upgrade-a-demo-made-with-operator-v06). **A clean install has been run end to end on
> the STARTX lab cluster on 2026-12-10** (lsn-operator `v0.6.0`, suite release `2027.1.0-alpha.4`): `make demo-destroy`
> (exit 0: both namespaces and the RHBK operator removed, the buckets kept), `make demo-deploy` (it stops at the S3
> Secret, as designed), `create-s3-set.sh demo --secret-only`, then `make demo-deploy` again (exit 0). The `Suite` is
> on `2027.1.0-alpha.4` with every condition `True` (`SearchReady` included), all pods are ready, the three apps
> answer 200 and `auth-demo` answers 302. The user then signed in to Messages as the demo user and got *No access*, as
> expected, with the single sign-on with Docs still holding; `make demo-mailbox` created the mailbox ("ok: the Messages
> mailbox of the demo user is there").
> Before that, an earlier version of the demo (suite release `2027.1.0-alpha.2`, its own OpenSearch) was updated in
> place twice the same day (`alpha.3`, then `alpha.4` with the charts Drive `1.2.0-startx.5` and Messages
> `0.1.0-startx.10`); the three backends run `SESSION_ENGINE=cached_db` and the `OIDC_OP_URL` of the realm `demo`.
> The global logout of the three apps has been proven on the all-in-one `Suite` of the lab and traced on the demo
> itself on that in-place install (a logout started at Docs: back-channel `204` from the three apps, then `401` for
> both sessions), and the user checked Docs, Drive and Messages in a browser on it. The tested operator version is
> `v0.6.0`: the demo ran on `v0.6.0-rc.2`, and after the lab moved to `v0.6.0` its hosts still answered 200.
> Screenshots of the demo and of the console are in [docs/assets/v0.6/](../assets/v0.6/README.md). Treat a step that
> does not match what you see as a bug in the guide, and report it.

## What you get

| What | Where |
|---|---|
| A platform `demo` (a cluster-scoped `SuitePlatform`) with its own managed Keycloak and its database | namespace `lasuite-demo` |
| One `Suite` `demo` with the three apps in **one Keycloak realm** `demo` | namespace `lasuite-demo-suite` |
| Docs, Drive and Messages, created and run by the `Suite` (lsn-operator `v0.7`) | `https://docs-demo.<domain>`, `https://drive-demo.<domain>`, `https://messages-demo.<domain>` |
| Keycloak | `https://auth-demo.<domain>` |
| PostgreSQL and Valkey for the three apps | in `lasuite-demo-suite`, run by the operator |
| One OpenSearch, `demo-opensearch`, for the search of Messages (the `Suite` gets its own user and its own index prefix) | in `lasuite-demo`, run by the operator |
| A lab user `demo` (`demo@example.com`) and, in Messages, its mailbox | the realm `demo` |

`<domain>` is the wildcard domain of your router, for example `apps.example.com`. The script reads it
from the cluster.

Single sign-on and global logout hold between the apps of **one** `Suite`, which is why the demo puts
the three apps in one `Suite` and one realm. Two `Suite`s never share a session: this is deliberate
(tenant isolation). The decisions are in [ADR-0022](../adr/ADR-0022-single-sign-on-and-global-logout.md).

## Before you start

Get the files and point your shell at the demo cluster. The scripts refuse to guess a cluster and refuse
your default kubeconfig:

```bash
git clone https://github.com/startxfr/lsn-startx-context.git
cd lsn-startx-context/environments/openshift/demo
export KUBECONFIG=~/.kube/demo.kubeconfig          # any file except ~/.kube/config
oc whoami --show-server                            # check that this is the cluster you mean
```

You need `oc`, `git`, `make`, `openssl` and `curl` on your workstation, and `helm` for the OpenSearch operator.
The person who creates the S3 buckets also needs the AWS CLI (see [S3](#s3-buckets-and-a-key)).

### The prerequisites, and how to check each

| Prerequisite | Why | How to check it |
|---|---|---|
| OpenShift 4.22, `cluster-admin` | The demo creates namespaces and an OLM subscription, and approves one InstallPlan | `oc auth can-i '*' '*' --all-namespaces` prints `yes` |
| A default `StorageClass` | PostgreSQL, Valkey and OpenSearch use volumes | `oc get sc`: one class is marked `(default)` |
| The router wildcard domain | The four hosts are created under it | `oc get ingresses.config/cluster -o jsonpath='{.spec.domain}'` prints your domain |
| The `redhat-operators` catalog | The script installs the Red Hat build of Keycloak (RHBK) from it | `oc -n openshift-marketplace get packagemanifest rhbk-operator` |
| CloudNativePG | The operator creates the PostgreSQL clusters with it | `oc get crd clusters.postgresql.cnpg.io` |
| cert-manager | The OpenSearch operator and the inbound mail of Messages need certificates | `oc get crd certificates.cert-manager.io` |
| The OpenSearch operator and the SCC `lsn-opensearch` | The OpenSearch that lsn-operator runs for the search of Messages | `oc get crd opensearchclusters.opensearch.org` and `oc get scc lsn-opensearch` |
| lsn-operator, **`v0.7` or later** (no earlier release works) | It runs the platform, the Keycloak, the realm, the OpenSearch, and creates Docs, Drive and Messages | `oc get crd suiteplatforms.lasuite.startx.fr`, and `make demo-preflight` reads the version of the installed CSV |
| An S3 endpoint with three buckets, their CORS and an access key | Each app stores its files there | See [S3](#s3-buckets-and-a-key) |

`make demo-preflight` runs these checks for you, read only, once the operators are installed. You do not
install the RHBK operator: the script creates its `OperatorGroup` and its `Subscription` in `lasuite-demo`.

The next sections install what is missing. Skip those that your cluster already has.

#### CloudNativePG

From the OperatorHub of the console, install **CloudNativePG** (the certified build, channel `stable-v1`;
the demo is tested with `1.30.2`) for all namespaces. Or apply
[subscriptions/cloudnative-pg.yaml](../../environments/openshift/subscriptions/cloudnative-pg.yaml), which
pins that version, and approve its InstallPlan:

```bash
oc apply -f ../subscriptions/cloudnative-pg.yaml
oc -n openshift-operators get installplan        # the plan that lists cloudnative-pg.v1.30.2
oc -n openshift-operators patch installplan <name> --type merge -p '{"spec":{"approved":true}}'
```

The subscription uses manual approval, and in `openshift-operators` that makes every subscription of the
namespace manual. Use the console route if that is a problem.

#### cert-manager

Install the **cert-manager Operator for Red Hat OpenShift** from OperatorHub (channel `stable-v1`), or apply
[subscriptions/cert-manager.yaml](../../environments/openshift/subscriptions/cert-manager.yaml) the same way.

#### The OpenSearch operator and its SCC

OpenSearch has no OLM package: its operator is installed with Helm, and OpenShift needs three extra things
for it (a node setting, `SKIP_INIT_CONTAINER`, and an SCC, [ADR-0020](../adr/ADR-0020-opensearch-dedicated-scc.md)).
The details and the reasons are in [environments/openshift/opensearch](../../environments/openshift/opensearch/README.md).
In short, from `environments/openshift/opensearch`:

```bash
oc label node <node> lsn.startx.fr/opensearch=""   # every node that may run OpenSearch
oc apply -f tuned.yaml                              # vm.max_map_count, without a reboot
oc apply -f scc.yaml                                # the SCC lsn-opensearch, cluster-scoped, once
helm upgrade --install opensearch-operator opensearch-operator \
  --repo https://opensearch-project.github.io/opensearch-k8s-operator/ --version 3.0.14 \
  --namespace opensearch-operator --create-namespace -f operator-values.yaml --wait --timeout 5m
```

Check that the profile is applied (`oc get profile`) and that the CRD exists. The per-namespace RBAC of
the OpenSearch ServiceAccount `opensearch` and its binding to the SCC are applied by `make demo-deploy` itself in the
platform namespace `lasuite-demo`, before the platform asks for the cluster: lsn-operator creates neither of them,
and creates no OpenSearch cluster until it finds them (the platform then reports `ProviderMissing`). If you do not
use the script, apply them once with
`sed 's/__NAMESPACE__/lasuite-demo/g' rbac-per-namespace.yaml | oc apply -f -`, from the same folder.

#### lsn-operator

Install lsn-operator from the STARTX catalog. The full explanation is in
[Getting started](https://github.com/startxfr/lsn-operator/blob/main/docs/user-guide/getting-started.md#1-install-the-operator)
of lsn-operator. The short form (on OpenShift the catalog namespace is `openshift-marketplace`):

```yaml
apiVersion: v1
kind: Namespace
metadata: {name: lasuite-operator}
---
apiVersion: operators.coreos.com/v1alpha1
kind: CatalogSource
metadata:
  name: lsn-operator
  namespace: openshift-marketplace
spec:
  sourceType: grpc
  image: quay.io/startx_lsn/lsn-operator-catalog:<release>     # v0.7.0 or later
  displayName: La Suite numérique (STARTX)
---
apiVersion: operators.coreos.com/v1
kind: OperatorGroup
metadata: {name: lasuite-operator, namespace: lasuite-operator}
spec: {}                                  # no targetNamespaces: AllNamespaces
---
apiVersion: operators.coreos.com/v1alpha1
kind: Subscription
metadata: {name: lsn-operator, namespace: lasuite-operator}
spec:
  name: lsn-operator
  channel: candidate-v0
  source: lsn-operator
  sourceNamespace: openshift-marketplace
  installPlanApproval: Manual             # you approve each version
```

Approve the InstallPlan, then check `oc get csv -n lasuite-operator` (phase `Succeeded`) and the CRD of the
table above. The demo needs `v0.7`: the `Suite` creates Docs, Drive and Messages itself from that release, and
single sign-on and global logout depend on what `v0.6` added (the owner tag of the realm, the back-channel logout URL
of each client, the extra clients and the Docs values).

#### S3 buckets and a key

Each app keeps its files in its own bucket. The demo wants three buckets named `<PREFIX>-docs`,
`<PREFIX>-drive` and `<PREFIX>-messages`, one access key that can use them, and a Secret `lasuite-s3` in
`lasuite-demo-suite` with the key. Drive and Messages upload from the browser, so their buckets need a CORS
rule that allows `PUT` from `https://drive-demo.<domain>` and `https://messages-demo.<domain>` and exposes
`ETag`. The bucket of Docs needs no CORS.

On AWS, the script [s3/create-s3-set.sh](../../environments/openshift/s3/create-s3-set.sh) does all of it
(buckets with their settings and CORS, an IAM user, a managed policy and the Secret), and
[s3/s3-sets.md](../../environments/openshift/s3/s3-sets.md) gives the same steps for the AWS console.
Run it **yourself**, with an AWS profile that may create buckets and IAM users:

```bash
cd ../s3
export AWS_PROFILE=<a profile that may create buckets and IAM users>
export PREFIX=<your own prefix>     # S3 bucket names are global to AWS: take a name nobody else uses
export REGION=<your region>         # for example eu-west-3
export DOMAIN=<your router domain>  # for the CORS origins, for example apps.example.com
export KUBECONFIG=~/.kube/demo.kubeconfig   # the cluster that receives the Secret
./create-s3-set.sh demo --dry-run   # prints what it would do
./create-s3-set.sh demo             # prints the plan and asks for 'yes'; then buckets, CORS, IAM user and policy, and the Secret if the namespace exists
./create-s3-set.sh demo --check     # read only report
```

For the set `demo`, the script **requires** `PREFIX`, `DOMAIN` and `KUBECONFIG` and stops with an example if one is
missing. The STARTX lab values (the prefix `<lab-demo-prefix>`, its domain and kubeconfig) are used only when
`KUBECONFIG` points at the STARTX lab cluster; on any other cluster nothing is taken by default. Before it creates
anything, the script prints the buckets, the CORS origins, the IAM user and the cluster that receives the Secret, and
asks you to type `yes` (`CONFIRM=yes` skips the question).

Use the **same `PREFIX` and `REGION`** when you run `make demo-deploy` below: it builds the bucket names
from them, and `S3_ENDPOINT` names the S3 service (default `https://s3.<REGION>.amazonaws.com`; set it for another
S3-compatible service). If the namespace `lasuite-demo-suite` does not exist yet, the script stops after the buckets
and tells you so; the first `make demo-deploy` creates the namespace, and then you run
`NAMESPACE=lasuite-demo-suite ./create-s3-set.sh demo --secret-only` (see [Deploy](#deploy)). The key goes from
`aws` into `oc` through a pipe: it is never printed or written to a file.
Run `oc whoami` first: with an expired login the script stops (see [Known limits](#known-limits)).

For an S3 service other than AWS, the buckets, CORS and key are the same: create them yourself (the script uses the
AWS CLI, see [Known limits](#known-limits)), make the Secret `lasuite-s3` with the keys `AWS_ACCESS_KEY_ID` and
`AWS_SECRET_ACCESS_KEY`, and export `S3_ENDPOINT` for `make demo-deploy`.

#### The charts of Drive and Messages

There is nothing to pin or to install by hand. The suite release `2027.1.0-alpha.5` (the default of `SUITE_VERSION`)
carries the charts and the STARTX images of Docs, Drive and Messages, and the operator renders them. The size of the
demo (one replica of every component) is in `spec.apps.<app>.values` of
[manifests/20-suite.yaml](../../environments/openshift/demo/manifests/20-suite.yaml); connections, OIDC clients, secrets,
the OpenSearch Secret and the link from Messages to Drive are written by the operator.

## Deploy

All commands run in `environments/openshift/demo` (`cd` back there if you came from the S3 section), with
`KUBECONFIG` set, and with the same `PREFIX` and `REGION` exported (and `S3_ENDPOINT` if you do not
use AWS S3). The `make` targets are `demo-preflight`, `demo-deploy`, `demo-users`, `demo-status`, `demo-mailbox` and
`demo-destroy`; `make help` lists them.

**1. Check the prerequisites.** Read only; it lists what is missing:

```bash
make demo-preflight
```

**2. Rehearse.** Prints every command and validates the manifests, changes nothing:

```bash
make DRY_RUN=yes demo-deploy
```

**3. Deploy.** It prints the cluster, the domain and the plan, then asks you to type `yes`
(`CONFIRM=yes` skips the question). It is **idempotent**: run it again after a failure or a timeout.

```bash
make demo-deploy
```

In order, it:

1. creates the namespaces `lasuite-demo` and `lasuite-demo-suite`, the `OperatorGroup` and the `Subscription`
   of the RHBK operator in `lasuite-demo`, **approves the one InstallPlan of the pinned RHBK version** (any
   other plan is left for you) and waits for the operator;
2. checks that the Secret `lasuite-s3` is in `lasuite-demo-suite`, and **stops with the command to run if
   not**: run `NAMESPACE=lasuite-demo-suite ../s3/create-s3-set.sh demo --secret-only`, then `make demo-deploy`
   again;
3. applies the RBAC of the OpenSearch ServiceAccount in `lasuite-demo`, then the `SuitePlatform` `demo` (its
   Keycloak and its `opensearch` component) and waits for `IdentityReady`: the Keycloak database first, then
   Keycloak, then the operator's own client;
4. applies the `Suite`, which creates `Docs`, `Drive` and `Messages` itself with their Secrets, then waits for the
   realm and its clients, for the search (`SearchReady`: the cluster `demo-opensearch` runs, the `Suite` has its
   user and role, and the Secret `demo-messages-search` is written) and for the apps (`AppsReady`, then
   `Available`);
5. creates the user `demo` in the realm. The Messages mailbox of that user cannot exist yet (see below): the
   script ends with a **NEXT** block that tells you the one step left by hand.

Each wait lasts up to 15 minutes (`TIMEOUT`, in seconds). A first run pulls images and creates volumes, so
expect several minutes.

**4. Make the users of the realm.** `make demo-deploy` does not make them: since lsn-operator `v0.11` the operator
disables the initial admin of Keycloak as soon as its own client works. Run, yourself:

```bash
make demo-users
```

It makes, in the realm `demo` only, the user `admin` and the user `demo`, and reads back their roles. `admin` manages the
users and groups of that realm and sees its settings (the roles manage-users, view-users, query-users, query-groups and view-realm of `realm-management`; its console is
`https://auth-demo.<domain>/admin/demo/console/`); the clients, the identity providers and the settings stay with the
operator, and nothing is made in the master realm. It logs in with the client of the operator, inside the Keycloak pod:
run it yourself, at a terminal (it refuses to run without one, and asks you to type the name of the realm). It is
idempotent, and refuses a user `admin` or `demo` that it did not make.

**5. Check.**

```bash
make demo-status
```

It shows the platform, the `Suite` and its app resources, the pods, and the HTTP status of the four hosts. All pods
should be `Running` or `Completed`, and each host should answer with an HTTP status (not `000` or
`unreachable`).

**The passwords of the two users.** `make demo-users` generates them on its first run and keeps them in
`~/.config/lsn/secrets/lsn-demo.env` (mode 600, keys `DEMO_ADMIN_PASSWORD` and `DEMO_USER_PASSWORD`). They are never
printed and never written inside the repository. To read the one of `demo`:

```bash
sed -n 's/^DEMO_USER_PASSWORD=//p' ~/.config/lsn/secrets/lsn-demo.env
```

The file is kept by `make demo-destroy`: delete it by hand when you no longer need it.

## Walk through single sign-on and global logout

> Needs **lsn-operator `v0.6` or later** for the logout (the demo itself needs `v0.7`). With an earlier release the apps start, but the silent login and
> the back-channel logout are not configured, and this walk-through does not work.

Use one browser profile, and open the apps in separate tabs.

1. **Sign in once.** Open `https://docs-demo.<domain>`. Docs sends you to Keycloak (`auth-demo`): sign in
   as `demo` with the password above. You land in Docs.
2. **Open the other apps: no prompt.** In new tabs, open `https://drive-demo.<domain>` and
   `https://messages-demo.<domain>`. Each opens signed in, with no password and no click on a sign-in button:
   the apps ask Keycloak silently, and Keycloak already knows your session (this is the silent login).
3. **The mailbox in Messages comes by itself.** `make demo-deploy` makes the mail domain of the Suite
   (`mail-demo.<domain>`) with *autojoin*, and `make demo-users` gives the user `demo` the address
   `demo@mail-demo.<domain>`, so Messages makes its mailbox at the sign-in of step 2. If it is missing (a Suite
   deployed before 2026-12-22, or the user signed in before its e-mail changed), sign in again; `make demo-mailbox`
   repairs it by hand. With autojoin, the e-mail in Keycloak decides who gets a mailbox of that domain: whoever can
   set the e-mail of a user in the realm can take any mailbox of the domain at a sign-in. That is fine for a demo;
   a production platform decides it per domain, and never autojoins its technical domain (Messages sends system mail
   as `noreply@` of it): it gives the users a mail domain of their own.
4. **Sign out of one app.** In Drive, sign out.
5. **The others ask again.** Within seconds, switch to the Docs and Messages tabs and act (reload, or
   open a document): both send you back to the sign-in page. Keycloak told each app, one by one, that the session
   ended (this is the OIDC back-channel logout), so the sign-out of one app is a sign-out of all.
6. **Sign in again**, in any app, to see that the three open again together.

What to know about the logout: in `v0.6` and `v0.7`, signing out closes **all** the sessions of the user in each app, so a
user who is signed in on two devices is signed out of both. This is a known limit
([ADR-0022](../adr/ADR-0022-single-sign-on-and-global-logout.md), the `sid` point). To see the logout in
Keycloak, sign in to `https://auth-demo.<domain>` as the Keycloak administrator (its credentials are in the Secret
`demo-keycloak-initial-admin` of `lasuite-demo`; read it in the console, not on a shared screen) and open the
realm `demo`, *Events*.

## Clean up

```bash
make demo-destroy
```

It prints what it deletes and asks you to type `yes` (`CONFIRM=yes` skips the question). `make DRY_RUN=yes
demo-destroy` shows the commands without running them.

**It removes**, and only this:

- the `Suite` `demo` (its `deletionPolicy: Delete` removes the realm; its apps, `Docs`, `Drive` and `Messages`, go
  with it);
- the `SuitePlatform` `demo`, which is cluster-scoped, with its Keycloak and database;
- the RHBK `Subscription`, its CSV and its `OperatorGroup`;
- the namespaces `lasuite-demo-suite` and `lasuite-demo`, with their volumes, databases and Secrets.

**It keeps:**

- **the S3 buckets and the objects in them.** It never deletes a bucket. To empty the three buckets (the objects
  only, with your AWS profile), add `EMPTY_BUCKETS=yes`. Delete the buckets yourself afterwards if you want
  them gone ([s3-sets.md](../../environments/openshift/s3/s3-sets.md), "Clean-up of a set");
- **the IAM user, its policy and its key**, which belong to your AWS account. The Secret `lasuite-s3` is not kept: it lives in `lasuite-demo-suite` and goes with the namespace, so run `create-s3-set.sh demo --secret-only` again before the next `make demo-deploy`;
- **the operators you installed** (lsn-operator, CloudNativePG, cert-manager, the OpenSearch operator) and the
  SCC `lsn-opensearch`;
- the password file `~/.config/lsn/secrets/lsn-demo.env`.

The script refuses names that look like another environment, and a platform namespace that belongs to another
platform. Run `make demo-destroy` again if it is interrupted: it is idempotent. When it ends, the cluster is
as it was, apart from the buckets, the IAM user and the operators.

## Known limits

From the README of the demo, "What was tested", and from the scripts:

- **Tested on one cluster, with the version for operator `v0.6`.** A clean install, `make demo-destroy` then
  `make demo-deploy`, ran on the STARTX lab on 2026-12-10 (see the status at the top). The version for `v0.7` needs
  lsn-operator `v0.7` or later; it ran once, in place over a demo made with `v0.6`, and not yet as a clean install; a demo made with `v0.6` is moved by the README of the demo
  ([Upgrade a demo made with operator v0.6](../../environments/openshift/demo/README.md#upgrade-a-demo-made-with-operator-v06)).
  To move a demo deployed by the version before `v0.6` (its own OpenSearch in `lasuite-demo-suite`) without a destroy, run
  `make demo-deploy` again (done on the STARTX lab on 2026-12-10, exit 0). The script does not remove the old
  OpenSearch, so delete it by hand in `lasuite-demo-suite`: the `OpenSearchCluster` `opensearch`, the
  `NetworkPolicy` `opensearch-in-cluster-only`, its volume claim, the Secrets `opensearch-admin`, `messages-opensearch`
  and `opensearch-ca`, and the ServiceAccount `opensearch`, the Role `use-scc-lsn-opensearch` and the RoleBinding
  `use-scc-lsn-opensearch` that the old RBAC left in that namespace (the new ones are in `lasuite-demo`).
- **Check `oc whoami` before you run `create-s3-set.sh` again.** The token of `kube:admin` lasts 24 hours. With an
  expired token the script used to report the namespace as missing; since `f5c0fc8` it stops on an unreadable cluster.
  Run `oc login` first. The script also **rotates the IAM key** of the demo user: the oldest of its two keys is deleted.
- **Checked on the clean install:** the Keycloak pod is `demo-keycloak-0` (Running, in `lasuite-demo`), the name that
  the script uses to create the user; the Secret `demo-messages-search` carries the keys `ca.crt`, `indexPrefix` and
  `url`; and the first sign-in to Messages shows *No access* until `make demo-mailbox` creates the mailbox, as step 3
  of the walk-through says.
- **OpenShift only, not OKD.** The RHBK operator comes from the Red Hat catalog. OKD has no equivalent in the
  demo.
- **The S3 helper is for AWS.** `create-s3-set.sh` uses the AWS CLI. The demo itself takes any S3-compatible
  endpoint through `S3_ENDPOINT`, but for another service you create the buckets, their CORS, the key and the
  Secret `lasuite-s3` yourself.
- **Drive and Messages are installed by the script**, from charts you pin, until lsn-operator `v0.7`. Without
  the pins they are skipped.
- **Messages has no inbound mail** in the demo, and none from the operator until `v0.9`: the SMTP server and the
  spam filter are off, so there is no public port and nothing to filter. Search works through the OpenSearch of the
  platform. For inbound mail by hand see [Install Messages on OpenShift](messages-on-openshift.md).
- **Drive uploads: `AWS_S3_UPLOAD_ACL` is to be confirmed.** Whether the default of the application works on the demo
  bucket is checked by a Drive upload at the `v0.7` gate of the lab ([v0.7-gate.md](../../environments/openshift/lasuite-dev/v0.7-gate.md)); it is not shown on the demo yet. An upload that fails with an ACL error is
  a finding to report.
- **One replica of every component**, and no backups or NetworkPolicies: it is a demo, not a platform.
- **No single sign-on between two `Suite`s**, by design, and the `sid` limit of the walk-through.
- **Keep the refresh of the access token off.** The global logout depends on the ID token that the apps keep in
  the session. django-lasuite's `RefreshOIDCAccessToken` overwrites it with nothing after a refresh, which turns
  the next logout into a local-only one (WP-0013 C6). The STARTX charts do not enable it and `OIDC_STORE_REFRESH_TOKEN`
  stays `false`: do not turn it on in the demo, or the walk-through above stops working for that app. See
  [the values contract](startx-charts-values-contract.md#single-sign-on-and-global-logout).
- **A logout started at ProConnect** does not reach Keycloak: ProConnect is not part of the demo
  (`v0.11`, [WP-0007](../wp/WP-0007-identity-keycloak-realm.md)).

## Where to go next

- [The demo folder](../../environments/openshift/demo/README.md): the scripts and manifests this guide uses.
- [lsn-operator getting started](https://github.com/startxfr/lsn-operator/blob/main/docs/user-guide/getting-started.md):
  the operator without the demo scripts, one app at a time.
- [Install Messages on OpenShift](messages-on-openshift.md): Messages in detail, including inbound mail.
- [Values contract of the STARTX charts](startx-charts-values-contract.md): the values shared by the three charts.
