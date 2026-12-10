# WP-0013: Single sign-on and global logout across the apps of a Suite

- Status: done (released in `v0.6.0`, 2026-12-10, five weeks before the target 2027-01-15)
- Owner: Christophe Larue; coordinated by lsn-main (operator tasks: lsn-operator; charts, forks and lab: lsn-assist; guides: lsn-documentaliste)
- Created: 2026-12-09 · Updated: 2026-12-10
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
  - a logout started at ProConnect ([WP-0007](WP-0007-identity-keycloak-realm.md), `v0.11`);
  - the upstream pull requests themselves ([WP-0011](WP-0011-upstream-contributions.md), after `v1.0.0`, opened by a person).

## Tasks

Decisions and records:

- [x] The user reviews and accepts [ADR-0022](../adr/ADR-0022-single-sign-on-and-global-logout.md). Status `accepted`, decisions of 2026-12-09.
- [x] Amend [ADR-0021](../adr/ADR-0021-dev-environment-naming.md):
  - `lasuite-dev-allinone` (`Suite` `allinone` on platform `dev`; hosts `docs-aio`, `drive-aio`, `messages-aio` under `.apps.lsnsno.startx.fr`);
  - `lasuite-demo` (platform `demo`), the demo use case.
- [x] Add SSO and global logout to the `v0.6` row of [WP-0010](WP-0010-release-roadmap.md).

lsn-operator (recorded in its WP-0004, "The `v0.6` series"; code reviewed by lsn-main). **O1 to O5 are done and released in `v0.6.0-rc.1` (tag `4d950ce`) and `v0.6.0-rc.2` (tag `c52e539`)**, installed on the SNO on 2026-12-10:

- [x] **O1, owner tag.** Done; proven on the SNO at the `v0.6.0-rc.1` upgrade (the master client of each platform moved).
  - The realm and client tag holds `<namespace>/<name>` of the owning `Suite`. A realm or client owned by another `Suite` gives `RealmConflict` and is never changed.
  - The finalizer deletes only what its own `Suite` owns.
  - Migration of the `v0.5` value `"true"`: the `Suite` whose realm name matches rewrites it to its own identity. If two `Suite`s claim it, neither does, and both report `RealmConflict`.
  - Test: two `Suite`s with the same `spec.identity.realm`.
- [x] **O2, back-channel logout** on every managed client (done; Keycloak also trusts the certificates of the apps, a second truststore found while preparing O5):
  - `backchannel.logout.url` = `https://<host>/api/v1.0/backchannel-logout/`;
  - `backchannel.logout.session.required: true`;
  - `frontchannelLogout: false`.
  - These fields are compared for drift like the others, and set on the existing `v0.5` clients at the first deep pass.
- [x] **O3, `spec.identity.extraClients`.** Done.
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
- [x] **O4, Docs values rendered by the operator** (done with the suite release `2027.1.0-alpha.3`, and the Docs backend image of `alpha.4`):
  - `FRONTEND_SILENT_LOGIN_ENABLED=True`;
  - `SESSION_ENGINE=django.contrib.sessions.backends.cached_db`;
  - both through the Docs chart values, and the user may override them.
  - Check that the Docs chart has the `clearsessions` CronJob of C4.
- [x] **O5, e2e on kind** (community Keycloak; done, E2E run 48491357348 on `alpha.4` requires the Docs sign-out and the removed session row):
  - sign in to Docs, then a silent login on a second client of the same realm;
  - a back-channel logout: Keycloak calls `/api/v1.0/backchannel-logout/`, and the Docs session row is gone;
  - an `extraClients` entry created, deleted in Keycloak, then created again.

Charts and forks (lsn-assist; gitmoji, sign-off; each published chart pinned on the lab and kind):

- [x] **C1, Docs chart.** Done: `lsn-docs` `f43b5865` (silent login and database sessions with the `keycloak` preset), `bc8c0a7d` (a note: changing the engine signs users out once) and `f457f3857` (`OIDC_OP_URL`, 2026-12-10); the backend image `docs-backend:6.1.1-startx.1` reads `SESSION_ENGINE` (suite release `2027.1.0-alpha.4`).
  - The `keycloak` preset sets `FRONTEND_SILENT_LOGIN_ENABLED=True` and `SESSION_ENGINE=…cached_db`.
  - Values turn both off.
  - Test in the chart's test script.
- [x] **C2, `lsn-drive`.** Done: `9c489ac7` (`SESSION_ENGINE` from the environment) and `7b9e64ad` (chart values), image `drive-backend:1.2.0-startx.1`, chart `1.2.0-startx.5`.
  - Find why `SESSION_ENGINE` is the custom `core.authentication.sessions` (a cache `SessionStore` subclass), and keep its behaviour in a DB-backed variant.
  - Make the engine configurable by environment.
  - The chart sets it with the `keycloak` preset, and silent login too.
  - Tests of the fork and the chart.
- [x] **C3, `lsn-messages`.** Done: `96728501` (`SESSION_ENGINE` from the environment), `25ddcaea` (chart values) and `d91796e3` (`OIDC_OP_URL`, 2026-12-10); image `messages-backend:0.10.0-startx.4`, chart `0.1.0-startx.10`.
  - The same: the engine is hard-coded `…backends.cache`.
  - Check that the mobile session handoff and the custom logout views still work with `cached_db`.
  - The chart sets the engine and silent login with the `keycloak` preset.
- [x] **C4, `clearsessions`.** Done: `lsn-docs` `9fd7c204`, `lsn-drive` `91e49d02`, `lsn-messages` `1e026166`. Each chart gets a `CronJob` (daily by default) running `python manage.py clearsessions` whenever the session engine is database-backed. Without it, the session table only grows.
- [x] **C5, the `sid` check** on the lab. **Gap confirmed on 2026-12-10**, on Drive and Messages of `lasuite-dev-allinone`, with Keycloak `26.6.9`:
  - The logout token **has a `sid`** (the Drive log prints it: "Back-channel logout successful for sub=…, sid=…").
  - But django-lasuite stores `self._token_info.get("sid")`, the **token endpoint response**, which has no `sid`: the claim is in the ID token. So `session["oidc_sid"]` is `None` in every session, while the
    stored ID token of the same session has a `sid` claim. Read in the Django shell of both backends.
  - With no `sid` in the session, `logout_user_sessions` takes its "delete all the sessions of the user" branch. **One sign-out ends every session of the user in that app.** Proven on Drive with two cookie
    jars for `docs1`: the sign-out of session A at Drive ended the Drive session of B, whose Keycloak session was still alive (trace in [allinone/README.md](../../environments/openshift/lasuite-dev/allinone/README.md#applied-on-2026-12-10-v06-gate-step-5)).
  - **The fix is ready in the fork, in no image**: `lsn-django-lasuite` `devel`, commit `eea37d1` (the `sid` comes from the verified ID token claims, with the token response as a fallback), five tests (three fail without
    the change), `ruff` clean, the whole `tests/oidc_login` passes (195). `upstream/main` of django-lasuite (`d97654b`, 2026-12-09) still has the line. No fork build of the library is made: the gap stays a known limitation
    in `v0.6`, as [ADR-0022](../adr/ADR-0022-single-sign-on-and-global-logout.md) decided.
  - **Still to do, by a person**: the upstream issue and pull request, from the fork `main` after `lsn-promote` (rules R1, R5, R6), once the team has decided it here under [WP-0011](WP-0011-upstream-contributions.md).
- [x] **C6, refresh-token side effect.** django-lasuite's `RefreshOIDCAccessToken` overwrites the stored ID token with `None` after a refresh, which turns the next logout into a local-only one. No STARTX chart enables that middleware: keep it off, and note it in the guides. Noted on 2026-12-10 in [the values contract](../guides/startx-charts-values-contract.md#single-sign-on-and-global-logout) and in the limits of [the demo guide](../guides/demo-on-openshift.md#known-limits); read from the code, not tried on the lab.

Lab and demo (lsn-assist; SNO `KUBECONFIG=~/.kube/lsnsno.kubeconfig` only):

- [x] **L1, all-in-one `Suite`** (done 2026-12-10: applied on `alpha.3`, moved to `alpha.4`, [allinone/README.md](../../environments/openshift/lasuite-dev/allinone/README.md), [v0.6-gate.md](../../environments/openshift/lasuite-dev/v0.6-gate.md) steps 5 to 7) in `lasuite-dev-allinone` on platform `dev`:
  - Docs deployed by the operator; Drive and Messages installed by hand on the `Suite` Secrets until `v0.7`;
  - hosts `docs-aio`, `drive-aio`, `messages-aio`;
  - S3: prefixes in the three existing buckets, or new buckets if the user prefers (to ask when the task starts);
  - Messages without public inbound mail (the inbound Service stays on `lasuite-dev-messages`);
  - manifests and README under `environments/openshift/lasuite-dev/allinone/`.
- [x] **L2, the demo use case.** `make demo-deploy` done: the demo runs on the SNO, in place on `alpha.4` since 2026-12-10, `CONFIRM=yes make demo-deploy` exit 0 ([v0.6-gate.md](../../environments/openshift/lasuite-dev/v0.6-gate.md), the Demo rows).
  - [x] `make demo-destroy` **run on 2026-12-10**, then `make demo-deploy` again from nothing: destroy exit 0 (both namespaces and the RHBK operator removed, the buckets kept); the first deploy stopped at the S3 Secret as designed; the user ran `create-s3-set.sh demo --secret-only` after a fresh `oc login` (it rotated the IAM key); the second deploy exit 0, the platform on a new RHBK (InstallPlan `install-hg7m7`), the `Suite` on `2027.1.0-alpha.4` with every condition `True`, all pods ready, the three apps answering 200 ([v0.6-gate.md](../../environments/openshift/lasuite-dev/v0.6-gate.md), row Demo, clean install). The first Messages sign-in (*No access*, as expected, the single sign-on with Docs still holding) and `make demo-mailbox` ("ok: the Messages mailbox of the demo user is there") followed the same day.
  - Platform `demo` (namespace `lasuite-demo`) with its own managed Keycloak and database, and one `Suite` with the three apps.
  - `make demo-deploy` and `make demo-destroy` in `environments/openshift/demo/`, idempotent:
    - `demo-destroy` deletes the `Suite`, then the platform, with `deletionPolicy: Delete`, then the namespaces;
    - it never deletes S3 buckets or anything outside the demo namespaces;
    - it asks for confirmation unless `CONFIRM=yes`.
  - Secrets come from the user's local files (`~/.config/lsn/secrets/`, rule of the workspace), never from the repository.
- [x] **L3, the demo guide** (lsn-documentaliste, from L2): `docs/guides/demo-on-openshift.md`, from an OpenShift 4.22 cluster.
  - Written 2026-12-09 and updated on 2026-12-10 after the in-place runs: [demo-on-openshift.md](../guides/demo-on-openshift.md), from the scripts of L2. Ticked on lsn-main's decision of 2026-12-10. **A newcomer has not followed it on a bare cluster**, and a clean install of the `v0.6` version is untested: that proof is the last done criterion below, not this task.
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
- [x] **L4, proofs** on `lasuite-dev-allinone` and on the demo:
  - [x] sign in to Docs as a lab user, then open Drive and Messages with no prompt and no click (silent login): traced on `allinone` and on the demo (`/users/me` 200 with no form), and checked by the user in a browser on `allinone`;
  - [x] sign out of one app, then the other two ask for a sign-in at the next request (back-channel logout, within seconds): **204 from Docs, Drive and Messages** on `allinone` (alpha.4, from each of the three apps in turn on operator `v0.6.0-rc.1`, and again from Docs on `v0.6.0-rc.2`) and on the demo (from Docs), then 401 on the three apps;
  - [x] the logout reaches the three clients: shown by the backend logs of the three apps (the back-channel `POST` and its 204), which replace the Keycloak event log (decision of lsn-main, 2026-12-10: the events of the realms are not enabled, `eventsEnabled` false in `demo`, and are not turned on for this proof);
  - [x] two browsers: the `sid` behaviour of C5 (confirmed, a sign-out ends every session of the user in each app; fix `eea37d1` in no image);
  - [x] a hand-made client in the console is left untouched by the operator; an `extraClients` entry is managed (traced on `allinone`, 2026-12-10, see [allinone/README.md](../../environments/openshift/lasuite-dev/allinone/README.md)): the manual client keeps its attributes and gets no owner tag across the reconciles, the `extraClients` client is created with the owner tag and its Secret, set back when changed by hand, and deleted with its Secret when the entry is removed;
  - [x] the user's browser check on the demo (2026-12-10, operator `v0.6.0-rc.2`, suite release `2027.1.0-alpha.4`: Docs, Drive and Messages open with the user `demo`; screenshots kept by the user in `docs/assets/v0.6/`, committed once cropped). The `allinone` one is done too.

Guides (lsn-documentaliste):

- [x] lsn-operator identity guide: SSO in a `Suite`, global logout, `extraClients`, the manual client with its back-channel URL, and the known limitations (`sid`, no SSO between `Suite`s, ProConnect-initiated logout). Written by lsn-operator (`dbf2de3`, `5c6807b`), checked on 2026-12-10 against this list: silent login, no SSO between `Suite`s, the ProConnect-initiated logout and the status banner are in.
- [x] `docs/guides/startx-charts-values-contract.md`: the silent-login and session-engine values (written 2026-12-10, with the `OIDC_OP_URL` setting, the `clearsessions` CronJob and the C6 note).

## Done criteria

- On the SNO, in `lasuite-dev-allinone` and in the demo: one sign-in opens Docs, Drive and Messages without a click, and one sign-out closes the three within seconds. The user checks it in a browser.
- Two `Suite`s with the same realm name: the second one reports `RealmConflict`, and the realm is left as it was.
- An `extraClients` entry is created, repaired and removed by the operator; a hand-made client is never changed.
- `make demo-deploy` then `make demo-destroy` leave the cluster as it was, apart from the S3 buckets, and the guide lets a newcomer do it from a bare OpenShift 4.22 with its prerequisites.

## Upstream contribution

- `suitenumerique/docs`, `suitenumerique/drive`, `suiteterritoriale/messages`: a configurable session engine for Drive and Messages, and the chart values. They are candidates for [WP-0011](WP-0011-upstream-contributions.md), after `v1.0.0`.
- `suitenumerique/django-lasuite`: the `sid` fix (C5 confirmed): commit `eea37d1` of the fork, an issue first, written here and opened by a person (rules R1, R5). Candidate for WP-0011; the team decision is to be recorded here.
- `suiteterritoriale/messages`: the setting `OIDC_OP_URL`, which is **missing on upstream `main`** (`f52d4c41`, 2026-12-09, checked): django-lasuite reads `settings.OIDC_OP_URL` to validate every back-channel logout
  token, so with upstream Messages the endpoint fails with an `AttributeError` and answers 400 whatever the configuration. Fork commit `d91796e3` (the setting, a test), found on the lab on 2026-12-10. Second
  candidate for WP-0011, small and independent of the session engine; Docs and Drive define it already.

## Notes

- Study of 2026-12-09, read from the code. The facts and their file references are in [ADR-0022](../adr/ADR-0022-single-sign-on-and-global-logout.md). Three of them are not verified on a lab yet:
  - `sid` in the token answer of Keycloak (**checked on 2026-12-10**: it is not there, it is in the ID token, see C5);
  - the Keycloak default for `frontchannelLogout` on clients created through the Admin API;
  - Drive's runtime `mozilla-django-oidc`.
- Silent login per app:
  - Docs tries it once per browser until the next successful sign-in;
  - Drive and Messages try it after a 401, at most every 30 s;
  - Messages skips it on native platforms.
- The realm settings of `v0.5` (SSO idle 8 h, max 12 h) already bound the Keycloak session. The apps' own sessions last 12 h (`SESSION_COOKIE_AGE`), which is why back-channel logout is needed.
