# The all-in-one Suite of the dev platform (namespace `lasuite-dev-allinone`)

WP-0013 L1, [ADR-0022](../../../../docs/adr/ADR-0022-single-sign-on-and-global-logout.md): **one `Suite` that serves Docs, Drive and Messages in one realm** (`allinone`), hosts
`docs-aio`, `drive-aio` and `messages-aio` under `apps.lsnsno.startx.fr`. It shows the single sign-on (silent login) and the global logout (OIDC back-channel logout) that the three
separate dev `Suite`s cannot show: Keycloak keeps one session per realm, and a `Suite` has one realm. The dev `Suite`s and their namespaces are not changed.

**State: prepared, not applied** (2026-12-09). The namespace exists. Do not apply anything before the checklist below is true.

| File | What |
|---|---|
| [00-suite.yaml](00-suite.yaml) | the `Suite` `allinone`: the three apps, the realm `allinone`, the three buckets of the S3 set `aio` |
| [10-docs.yaml](10-docs.yaml) | the `Docs` resource: the operator deploys Docs on the Secrets the `Suite` writes (`allinone-docs-*`) |
| [secrets.sh](secrets.sh) | the random Secrets `drive-secrets` and `messages-secrets` (through pipes, nothing printed) |
| [opensearch-access.yaml](opensearch-access.yaml), [opensearch-access.sh](opensearch-access.sh) | the user `allinone-messages` and its minimal role on the OpenSearch of `lasuite-dev-messages`, limited to `allinone_*` ([proof](../../../../docs/analysis/openshift-readiness/opensearch-role-proof.md)); the URL and the CA-only copy go to this namespace |
| [drive-overlay.yaml](drive-overlay.yaml) | the Drive chart, by hand until `v0.7`, in this namespace |
| [messages-overlay.yaml](messages-overlay.yaml) | the Messages chart, by hand until `v0.7`: no inbound mail, no spam filter, the shared OpenSearch with its own prefix |

*The OpenSearch of this Messages is the one of `lasuite-dev-messages`, with its own user and role, for now. It moves to the shared OpenSearch of the platform once lsn-operator's `v0.6` work lands: the Messages of the all-in-one `Suite` will then read the operator's `<suite>-messages-search` Secret, and `opensearch-access.*` goes away.*

## Before applying (the checklist)

1. **The S3 set `aio`**, by the person with AWS access: `environments/openshift/s3/create-s3-set.sh aio` (the buckets `startx-lsnsno-aio-docs`, `-drive`, `-messages`, their CORS for the `*-aio` hosts,
   the managed policy on `lsnsno-s3`) and the Secret `lasuite-s3` in this namespace (the script copies it from `lasuite-dev-docs`; `--secret-only` once the namespace exists, which it does now).
2. **The new charts and images are published**, and pinned in the overlays (the `PIN` placeholders) and in the suite release:
   - Docs: the chart with `oidc.silentLogin`, `oidc.sessionEngine`, `backend.clearSessions` (lsn-docs `f43b5865`, `bc8c0a7d`, `9fd7c204`), through the suite release that lsn-operator renders (WP-0013 O4);
   - Drive: the STARTX backend image `quay.io/startx_lsn/drive-backend` (needs the Quay repository, created by the user) and the chart of lsn-drive `C2` and `C4`;
   - Messages: the STARTX backend image and the chart of lsn-messages `25ddcaea` and `1e026166`.
3. **lsn-operator `v0.6` rc with O1 to O4**: the owner tag, the back-channel logout URL on every client (`https://<host>/api/v1.0/backchannel-logout/`), and the Docs values rendered. Without O2 the clients have no
   back-channel URL and the global logout cannot work.
4. `KUBECONFIG=~/.kube/lsnsno.kubeconfig` for the shell only.

## Order

```bash
oc apply -f 00-suite.yaml                  # the realm allinone and its three clients, the PostgreSQL, the Valkey, the Secrets allinone-<app>-*
./secrets.sh                               # drive-secrets and messages-secrets
./opensearch-access.sh                     # the user and role on the OpenSearch of lasuite-dev-messages, the URL and the CA here
oc apply -f 10-docs.yaml                   # Docs, deployed by the operator
helm upgrade --install drive    oci://quay.io/startx_lsn/charts/drive@sha256:PIN    -n lasuite-dev-allinone -f drive-overlay.yaml
helm upgrade --install messages oci://quay.io/startx_lsn/charts/messages@sha256:PIN -n lasuite-dev-allinone -f messages-overlay.yaml   # no --set: no inbound NLB here
```

Then create the lab user in the realm `allinone` with `kcadm.sh` in `dev-keycloak-0` (the operator creates no user), with a generated password in a Secret that the user reads (as `lasuite-dev/lab-users`), and the
Messages mailbox of `docs1` ([messages/README.md](../messages/README.md), item 5).

## What it proves (L4, with the user's browser)

1. Sign in to Docs; open Drive and Messages: no prompt, no click (silent login).
2. Sign out of Drive; Docs and Messages ask for a sign-in at their next request, within seconds (back-channel logout). The Keycloak event log shows the logout reaching the three clients.
3. Two browsers: what `sid` does with Keycloak (C5): without the `sid` fix of django-lasuite, a logout from one device ends every session of the user.
4. A client created by hand in the console is left alone by the operator; an `extraClients` entry is managed.

Not here: the public inbound mail of Messages (it stays on `lasuite-dev-messages`), NetworkPolicies (`v0.8`), the migration of the dev `Suite`s.
