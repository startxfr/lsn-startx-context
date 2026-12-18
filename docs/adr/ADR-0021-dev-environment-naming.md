# ADR-0021: Naming of the dev environments (SNO and kind)

- Status: accepted, amended 2026-12-09 by [WP-0013](../wp/WP-0013-single-sign-on-and-global-logout.md) and [ADR-0022](ADR-0022-single-sign-on-and-global-logout.md) (an all-in-one `Suite` and a demo environment), and on 2026-12-10 (the per-app `Suite`s of the SNO are retired)
- Date: 2026-12-09
- Deciders: STARTX La Suite numérique team (user decision of 2026-12-09)
- Related: [ADR-0010](ADR-0010-infrastructure-providers.md), [ADR-0022](ADR-0022-single-sign-on-and-global-logout.md), [WP-0013](../wp/WP-0013-single-sign-on-and-global-logout.md), [WP-0003](../wp/WP-0003-openshift-platform-baseline.md),
  [WP-0010](../wp/WP-0010-release-roadmap.md), the S3 package of the SNO (`environments/openshift`),
  lsn-operator ADR-0004 (SuitePlatform, Suite and app resources), ADR-0014 (Keycloak database modes and
  external levels) and ADR-0015 (infrastructure implementation for v0.4)

## Context and problem

The SNO lab grew one namespace per test: `lsn-docs-test`, `lsn-drive-test`, `lsn-messages-test`,
`lsn-kc-test`, `lsn-kc-pg` and others. The platform namespace was `lasuite-prod`, although nothing on the
lab is production. kind uses other names (`dev-backend`, `docs`, `drive`, `messages`).

From v0.4, the operator writes the connection Secrets of a `Suite`, so the dev environments must exercise
the operator, not only charts installed by hand. lsn-operator ADR-0004 says that a `Suite` holds all its
objects in its own namespace. One namespace per app therefore means one `Suite` per app.

We need one naming scheme for the SNO and kind that fits the operator model and also covers later
environments.

## Considered options

1. **One `SuitePlatform` `dev`, and one `Suite` per app namespace**, `lasuite-dev-<app>`.
2. One `Suite` with every app in `lasuite-dev`.
3. Apps in their own namespaces, installed by hand only, without the operator.
4. Docs alone deployed by the operator, the other apps by hand.

## Decision

Chosen option 1. Option 2 is rejected because the user wants one namespace per app. Options 3 and 4 are
rejected because the dev environment must exercise the operator.

### Naming rule

An environment `<env>` is a `SuitePlatform` with:

- a platform namespace, `lasuite-<env>`;
- one `Suite` namespace per app, `lasuite-<env>-<app>` (the all-in-one `Suite` of the [amendment](#amendment-of-2026-12-09-an-all-in-one-suite-and-a-demo-environment) is the one exception).

The operator itself runs in `lasuite-operator`. A future environment (`prod` or another) follows the same
rule.

### SNO

The SNO keeps only these namespaces:

| Namespace | Content |
|---|---|
| `lasuite-operator` | The operator. |
| `lasuite-dev` | The `SuitePlatform` `dev`, which replaces `lasuite-prod`. It holds a Red Hat build of Keycloak with one realm per app. The Keycloak is declared to the operator as an external Keycloak until operator v0.5. |
| `lasuite-dev-docs` | A `Suite`. The operator deploys Docs. |
| `lasuite-dev-drive` | A `Suite`. The operator provides PostgreSQL, Valkey and S3. The STARTX chart is installed by hand on the Suite's Secrets until operator v0.7 (Wave 1 app resources, WP-0010). |
| `lasuite-dev-messages` | A `Suite`, same as Drive. The chart is installed by hand until operator v0.7. |
| `lasuite-dev-allinone` | Added 2026-12-09: a `Suite` that serves the three apps in one realm, see the [amendment](#amendment-of-2026-12-09-an-all-in-one-suite-and-a-demo-environment). |

- The ad-hoc namespaces (`lsn-*-test`, `lsn-kc-test`, `lsn-kc-pg`) are removed.
- **Hosts**: `docs-dev`, `drive-dev`, `messages-dev` and `auth-dev`, under `.apps.lsnsno.startx.fr`.
- **S3**: the three existing SNO buckets are reused, with their CORS wildcard `https://*.apps.lsnsno.startx.fr`.
  The v0.4 `lasuite-gate` plan, with its dedicated buckets and IAM user, is abandoned.
- **The SNO gate of operator v0.4 runs in `lasuite-dev`**, against these namespaces and buckets.

### kind

kind uses the same scheme:

- `dev-backend` becomes `lasuite-dev`, which holds the shared backends;
- `docs`, `drive` and `messages` become `lasuite-dev-docs`, `lasuite-dev-drive` and `lasuite-dev-messages`;
- the `nip.io` URLs do not change.

### Operator CI

The operator's end-to-end namespaces keep the `lsn-e2e-*` names. They live on throwaway CI clusters and
are not an environment.

## Amendment of 2026-12-09: an all-in-one Suite and a demo environment

Single sign-on and global logout hold between the apps of one `Suite`, one realm per `Suite` (ADR-0022, WP-0013). The `lasuite-dev` lab, with one `Suite` per app,
cannot show them. Decided on 2026-12-09, in addition to the rules above, which do not change:

- **`lasuite-dev-allinone`**: the `Suite` `allinone` on the platform `dev`, with the three apps in one realm.
  - Hosts `docs-aio`, `drive-aio` and `messages-aio`, under `.apps.lsnsno.startx.fr`.
  - Messages has no public inbound mail there: the inbound Service stays on `lasuite-dev-messages`.
- **`lasuite-demo`**: the platform `demo`, with its own managed Keycloak and database, and one `Suite` with the three apps. It is deployed with
  `make demo-deploy` and removed with `make demo-destroy` (WP-0013, L2). It is a use case to show and to try, not a lab environment of the team.

The one-`Suite`-per-app namespaces of the table above stay, and keep their hosts.

## Amendment of 2026-12-10: the per-app Suites of the SNO are retired

User decision of 2026-12-10, after the v0.7 gate ([v0.7-gate.md](../../environments/openshift/lasuite-dev/v0.7-gate.md)): on the SNO, **`lasuite-dev-allinone` is the only test `Suite` of the platform `dev`** (and the demo stays, on its own platform).
The `Suite`s `docs`, `drive` and `messages`, with everything they deployed (apps, databases, generated Secrets, their realms), and their namespaces `lasuite-dev-docs`, `lasuite-dev-drive` and `lasuite-dev-messages` are retired. The all-in-one `Suite`
runs the same three apps in one realm, and it is the one that shows the single sign-on and the global logout, so a second set of per-app `Suite`s only cost memory and upkeep on a single node.

- The naming rule does not change: an environment with one `Suite` per app would still be `lasuite-<env>-<app>`. The SNO does not use that form any more.
- **kind is not affected**: it keeps `lasuite-dev-docs`, `lasuite-dev-drive` and `lasuite-dev-messages` for its own apps ([environments/kind](../../environments/kind/README.md)).
- The hosts `docs-dev`, `drive-dev` and `messages-dev` are free again; the apps are at `docs-aio`, `drive-aio` and `messages-aio`.
- The S3 buckets `<lab-dev-docs-bucket>`, `-drive` and `-messages` are not deleted by this decision (the user decides), and the IAM user `<lab-app-iam-user>` still holds the Secret `lasuite-s3` of `lasuite-dev-allinone`.
- The manifests and READMEs of the retired folders are in the git history (`git log --diff-filter=D -- environments/openshift/lasuite-dev/{docs,drive,messages}`); what was still useful moved to the
  [allinone README](../../environments/openshift/lasuite-dev/allinone/README.md).

## Consequences

- Good: one rule for the SNO, kind and later environments. A namespace name tells its environment and its
  app.
- Good: the dev environment runs the operator model (`SuitePlatform`, `Suite` per app) from v0.4, and
  each app is handed over to the operator as it gains support (Docs now, Drive and Messages in v0.7).
- Good: no new AWS buckets or IAM user for the gate.
- Bad: one `Suite` per app means one realm per app in the dev Keycloak, while a real tenant has one realm
  for all its apps (ADR-0011). Since the amendment of 2026-12-09, cross-app features within one realm are
  exercised in the all-in-one `Suite` and in the demo, not in the per-app `Suite`s.
- Bad: the gate shares buckets with the dev apps, so a test can leave objects behind in them.
- Bad: the test beds, their READMEs and the WPs that name the old namespaces must be updated.
- Follow-up:
  - lsn-assist renames the `environments/` folders and their namespaces, and updates the S3 package, where
    the v0.4 gate section becomes obsolete.
  - The WPs that name `lasuite-prod` or the `lsn-*-test` namespaces (WP-0003, WP-0007, WP-0010, and the
    Docs, Drive and Messages WPs) are updated, and so are the links of
    [the Messages guide](../guides/messages-on-openshift.md) to the test beds.
  - lsn-operator amends its ADR-0015: the SNO gate (option 9) runs in `lasuite-dev` on the existing lab
    buckets, not in a test namespace with buckets of its own.
