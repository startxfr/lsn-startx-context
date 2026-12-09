# WP-0013: Single sign-on and global logout across the apps of a Suite

- Status: ready (target `v0.6`, 2027-01-15; plan accepted by the user on 2026-12-09)
- Owner: Christophe Larue; coordinated by lsn-main (operator tasks: lsn-operator; charts, forks and lab: lsn-assist; guides: lsn-documentaliste)
- Created: 2026-12-09 · Updated: 2026-12-09
- Related: [ADR-0022](../adr/ADR-0022-single-sign-on-and-global-logout.md) (the decisions), [ADR-0011](../adr/ADR-0011-identity-federation-keycloak-broker.md),
  [ADR-0021](../adr/ADR-0021-dev-environment-naming.md), [WP-0007](WP-0007-identity-keycloak-realm.md), [WP-0010](WP-0010-release-roadmap.md),
  [WP-0011](WP-0011-upstream-contributions.md), forks `lsn-docs`, `lsn-drive`, `lsn-messages`, lsn-operator
  [WP-0004](https://github.com/startxfr/lsn-operator/blob/main/docs/wp/WP-0004-identity.md)

## Objective

In one `Suite`, a user who signs in to Docs, Drive or Messages is signed in to the other two without a click, and signing out of any of them signs them out of
all of them within seconds. An app added outside the `Suite` can join both. Proven on the SNO in an all-in-one `Suite` and in a `make demo-deploy` platform.

## Scope

- In:
  - lsn-operator: the owner tag, back-channel logout on its clients, `extraClients`, the Docs values;
  - the STARTX charts of Docs, Drive and Messages: silent login, database sessions, `clearsessions`;
  - the `lsn-drive` and `lsn-messages` forks: a configurable session engine;
  - the lab: the all-in-one `Suite`, the `demo` platform with `make demo-deploy` and `make demo-destroy`, and its install guide from an OpenShift 4.22 cluster;
  - the `sid` check, and its upstream issue if confirmed.
- Out:
  - SSO between `Suite`s (ADR-0022: one realm per `Suite`, strict);
  - front-channel logout;
  - a logout started at ProConnect ([WP-0007](WP-0007-identity-keycloak-realm.md), `v0.8`);
  - the upstream pull requests themselves ([WP-0011](WP-0011-upstream-contributions.md), after `v1.0.0`, opened by a person).

## Tasks

Decisions and records:

- [ ] The user reviews and accepts [ADR-0022](../adr/ADR-0022-single-sign-on-and-global-logout.md).
- [x] Amend [ADR-0021](../adr/ADR-0021-dev-environment-naming.md):
  - `lasuite-dev-allinone` (`Suite` `allinone` on platform `dev`; hosts `docs-aio`, `drive-aio`, `messages-aio` under `.apps.lsnsno.startx.fr`);
  - `lasuite-demo` (platform `demo`), the demo use case.
- [x] Add SSO and global logout to the `v0.6` row of [WP-0010](WP-0010-release-roadmap.md).

lsn-operator (recorded in its WP-0004 when `v0.6` starts; code reviewed by lsn-main):

- [ ] **O1, owner tag.**
  - The realm and client tag holds `<namespace>/<name>` of the owning `Suite`. A realm or client owned by another `Suite` gives `RealmConflict` and is never changed.
  - The finalizer deletes only what its own `Suite` owns.
  - Migration of the `v0.5` value `"true"`: the `Suite` whose realm name matches rewrites it to its own identity. If two `Suite`s claim it, neither does, and both report `RealmConflict`.
  - Test: two `Suite`s with the same `spec.identity.realm`.
- [ ] **O2, back-channel logout** on every managed client:
  - `backchannel.logout.url` = `https://<host>/api/v1.0/backchannel-logout/`;
  - `backchannel.logout.session.required: true`;
  - `frontchannelLogout: false`.
  - These fields are compared for drift like the others, and set on the existing `v0.5` clients at the first deep pass.
- [ ] **O3, `spec.identity.extraClients`.**
  - Each entry has:
    - `clientId` (DNS-label pattern, unique in the `Suite`, not `docs`, `drive`, `messages` or `serviceaccount-*`);
    - `displayName`;
    - `rootUrl`;
    - `redirectUris`;
    - optional `postLogoutRedirectUris` (default `<rootUrl>/*`);
    - optional `backchannelLogoutUrl`.
  - Confidential clients only, with the owner tag.
  - The Secret `<suite>-<clientId>-oidc` uses the `oidc` keys of connections.md.
  - Repair: the same as for the app clients (deleted, then created again with a new secret).
  - Removing an entry deletes its client and Secret. That is also the rule for a disabled app (the open WP-0004 line).
  - CEL and envtest tests; the identity guide gets a section.
- [ ] **O4, Docs values rendered by the operator**:
  - `FRONTEND_SILENT_LOGIN_ENABLED=True`;
  - `SESSION_ENGINE=django.contrib.sessions.backends.cached_db`;
  - both through the Docs chart values, and the user may override them.
  - Check that the Docs chart has the `clearsessions` CronJob of C4.
- [ ] **O5, e2e on kind** (community Keycloak):
  - sign in to Docs, then a silent login on a second client of the same realm;
  - a back-channel logout: Keycloak calls `/api/v1.0/backchannel-logout/`, and the Docs session row is gone;
  - an `extraClients` entry created, deleted in Keycloak, then created again.

Charts and forks (lsn-assist; gitmoji, sign-off; each published chart pinned on the lab and kind):

- [ ] **C1, Docs chart.**
  - The `keycloak` preset sets `FRONTEND_SILENT_LOGIN_ENABLED=True` and `SESSION_ENGINE=…cached_db`.
  - Values turn both off.
  - Test in the chart's test script.
- [ ] **C2, `lsn-drive`.**
  - Find why `SESSION_ENGINE` is the custom `core.authentication.sessions` (a cache `SessionStore` subclass), and keep its behaviour in a DB-backed variant.
  - Make the engine configurable by environment.
  - The chart sets it with the `keycloak` preset, and silent login too.
  - Tests of the fork and the chart.
- [ ] **C3, `lsn-messages`.**
  - The same: the engine is hard-coded `…backends.cache`.
  - Check that the mobile session handoff and the custom logout views still work with `cached_db`.
  - The chart sets the engine and silent login with the `keycloak` preset.
- [ ] **C4, `clearsessions`.** Each chart gets a `CronJob` (daily by default) running `python manage.py clearsessions` whenever the session engine is database-backed. Without it, the session table only grows.
- [ ] **C5, the `sid` check** on the lab.
  - Does `session["oidc_sid"]` get a value with Keycloak?
  - If not, a back-channel logout from one device deletes every session of the user. Record it.
  - Write the upstream issue and fix for `suitenumerique/django-lasuite`: read `sid` from the ID token. Prepare the fix in the fork `lsn-django-lasuite`
    (a branch on its `devel`, with tests). The user opens the issue and the pull request, under WP-0011 (rules R1, R5, R6).
  - Do **not** ship a fork build of the library to the apps for this gap: that means rebuilding every app image. Ship from the fork only for a security flaw
    or a change we cannot avoid (user decision of 2026-12-09). Until upstream releases the fix, the behaviour is documented as a known limitation.
- [ ] **C6, refresh-token side effect.** django-lasuite's `RefreshOIDCAccessToken` overwrites the stored ID token with `None` after a refresh, which turns the next logout into a local-only one. No STARTX chart enables that middleware: keep it off, and note it in the guides.

Lab and demo (lsn-assist; SNO `KUBECONFIG=~/.kube/lsnsno.kubeconfig` only):

- [ ] **L1, all-in-one `Suite`** in `lasuite-dev-allinone` on platform `dev`:
  - Docs deployed by the operator; Drive and Messages installed by hand on the `Suite` Secrets until `v0.7`;
  - hosts `docs-aio`, `drive-aio`, `messages-aio`;
  - S3: prefixes in the three existing buckets, or new buckets if the user prefers (to ask when the task starts);
  - Messages without public inbound mail (the inbound Service stays on `lasuite-dev-messages`);
  - manifests and README under `environments/openshift/lasuite-dev/allinone/`.
- [ ] **L2, the demo use case.**
  - Platform `demo` (namespace `lasuite-demo`) with its own managed Keycloak and database, and one `Suite` with the three apps.
  - `make demo-deploy` and `make demo-destroy` in `environments/openshift/demo/`, idempotent:
    - `demo-destroy` deletes the `Suite`, then the platform, with `deletionPolicy: Delete`, then the namespaces;
    - it never deletes S3 buckets or anything outside the demo namespaces;
    - it asks for confirmation unless `CONFIRM=yes`.
  - Secrets come from the user's local files (`~/.config/lsn/secrets/`, rule of the workspace), never from the repository.
- [ ] **L3, the demo guide** (lsn-documentaliste, from L2): `docs/guides/demo-on-openshift.md`, from an OpenShift 4.22 cluster.
  - Written 2026-12-09: [demo-on-openshift.md](../guides/demo-on-openshift.md), from the scripts of L2. **Stays unticked until the first real run** (a newcomer follows it on a bare cluster).
  - Prerequisites:
    - cluster-admin;
    - a default `StorageClass`;
    - the router wildcard domain;
    - CloudNativePG;
    - the RHBK operator with an `OperatorGroup` and a `Subscription` in `lasuite-demo`;
    - the OpenSearch operator and its SCC (ADR-0020) for Messages search;
    - an S3 endpoint with three buckets, their CORS, and one access key;
    - the lsn-operator `CatalogSource` and `Subscription`.
  - Then `make demo-deploy`, the checks, the SSO and logout walk-through, and `make demo-destroy`.
- [ ] **L4, proofs** on `lasuite-dev-allinone` and on the demo:
  - sign in to Docs as a lab user, then open Drive and Messages with no prompt and no click (silent login);
  - sign out of Drive, then Docs and Messages ask for a sign-in at the next request (back-channel logout, within seconds);
  - the Keycloak event log shows the logout reaching the three clients;
  - two browsers: the `sid` behaviour of C5;
  - a hand-made client in the console is left untouched by the operator; an `extraClients` entry is managed.
  - The user's browser checks close it.

Guides (lsn-documentaliste):

- [ ] lsn-operator identity guide: SSO in a `Suite`, global logout, `extraClients`, the manual client with its back-channel URL, and the known limitations (`sid`, no SSO between `Suite`s, ProConnect-initiated logout).
- [ ] `docs/guides/startx-charts-values-contract.md`: the silent-login and session-engine values.

## Done criteria

- On the SNO, in `lasuite-dev-allinone` and in the demo: one sign-in opens Docs, Drive and Messages without a click, and one sign-out closes the three within seconds. The user checks it in a browser.
- Two `Suite`s with the same realm name: the second one reports `RealmConflict`, and the realm is left as it was.
- An `extraClients` entry is created, repaired and removed by the operator; a hand-made client is never changed.
- `make demo-deploy` then `make demo-destroy` leave the cluster as it was, apart from the S3 buckets, and the guide lets a newcomer do it from a bare OpenShift 4.22 with its prerequisites.

## Upstream contribution

- `suitenumerique/docs`, `suitenumerique/drive`, `suiteterritoriale/messages`: a configurable session engine for Drive and Messages, and the chart values. They are candidates for [WP-0011](WP-0011-upstream-contributions.md), after `v1.0.0`.
- `suitenumerique/django-lasuite`: the `sid` fix if C5 confirms the gap. That is an issue first, written here and opened by a person (rules R1, R5).

## Notes

- Study of 2026-12-09, read from the code. The facts and their file references are in [ADR-0022](../adr/ADR-0022-single-sign-on-and-global-logout.md). Three of them are not verified on a lab yet:
  - `sid` in the token answer of Keycloak;
  - the Keycloak default for `frontchannelLogout` on clients created through the Admin API;
  - Drive's runtime `mozilla-django-oidc`.
- Silent login per app:
  - Docs tries it once per browser until the next successful sign-in;
  - Drive and Messages try it after a 401, at most every 30 s;
  - Messages skips it on native platforms.
- The realm settings of `v0.5` (SSO idle 8 h, max 12 h) already bound the Keycloak session. The apps' own sessions last 12 h (`SESSION_COOKIE_AGE`), which is why back-channel logout is needed.
