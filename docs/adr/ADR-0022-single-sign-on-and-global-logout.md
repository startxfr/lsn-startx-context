# ADR-0022: Single sign-on and global logout across the apps of a Suite

- Status: accepted
- Date: 2026-12-09
- Deciders: Christophe Larue (user decisions of 2026-12-09); written by lsn-main
- Related: [ADR-0011](ADR-0011-identity-federation-keycloak-broker.md) (one realm per tenant),
  [ADR-0021](ADR-0021-dev-environment-naming.md) (one `Suite` per app namespace on dev),
  [WP-0013](../wp/WP-0013-single-sign-on-and-global-logout.md) (the work, target `v0.6`),
  [WP-0007](../wp/WP-0007-identity-keycloak-realm.md), [WP-0010](../wp/WP-0010-release-roadmap.md),
  lsn-operator [WP-0004](https://github.com/startxfr/lsn-operator/blob/main/docs/wp/WP-0004-identity.md) and ADR-0007, ADR-0014

## Context and problem

A user who signs in to one app of a tenant should be signed in to its other apps (single sign-on, SSO), and signing out of one app should sign them out of all of them
(global logout). Facts established on 2026-12-09 from the code (django-lasuite 0.0.31 to 1.2.1, the three apps, lsn-operator `v0.5`):

- **SSO is per realm.** Keycloak keeps one browser session per realm: an app whose client sits in the same realm gets the user back without a password. lsn-operator
  `v0.5` creates one realm per `Suite` with one client per enabled app, so the apps of one `Suite` already share SSO by design (not yet proven on a lab).
  The `lasuite-dev` lab has one `Suite` per app (ADR-0021), hence one realm per app and no SSO between Docs, Drive and Messages.
- **Silent login exists but is off.** The three apps can try `prompt=none` on their own (`?silent=true` in django-lasuite, a frontend trigger in each app), behind
  `FRONTEND_SILENT_LOGIN_ENABLED`, which defaults to `False` everywhere and is set by none of the STARTX charts. Without it, the second app needs one click on
  "sign in", without a password.
- **Global logout does not work today.** Signing out of one app ends the Keycloak session (RP-initiated logout with `id_token_hint`), but every app keeps its own
  Django session (12 h) and never asks Keycloak again (no refresh middleware). django-lasuite has an OIDC **back-channel logout** view
  (`/api/v1.0/backchannel-logout/`), but it only works with database sessions: Docs uses cache sessions by default (configurable), Drive and Messages hard-code
  cache sessions (Redis), and lsn-operator registers no back-channel URL on the clients. No app implements front-channel logout.
- **Precision of the back-channel logout.** django-lasuite finds the session by `sid`, read from the token endpoint answer where Keycloak most likely does not put it
  (Keycloak puts `sid` in the ID token); it then falls back to `sub` and deletes **every** session of that user in the app. **Verified on the lab on 2026-12-10** (see the consequences).
- **Ownership of a realm.** The operator tags its realms and clients `lasuite.startx.fr/managed: "true"`, without naming the owning `Suite`: two `Suite`s that set the
  same `spec.identity.realm` would both reconcile it, undo each other's clients, and either one could delete it.
- **Apps outside the `Suite`.** Drive and Messages are installed by hand until `v0.7`, and a customer may add another OIDC app. They need a client in the `Suite`
  realm, with the same SSO and logout behaviour, without the operator ever taking over clients it did not create.

## Considered options

1. **Scope of SSO**: (a) one realm per `Suite`, strict, no sharing; (b) one realm per `Suite` plus an explicit sharing between `Suite`s; (c) one realm per platform.
2. **Global logout**: (a) OIDC back-channel logout; (b) OIDC front-channel logout (hidden iframes, third-party cookies); (c) short sessions with token refresh.
3. **Precision**: (a) accept "all the user's sessions in the app" in `v0.6`, then correct `sid` upstream; (b) require the exact session before `v0.6` (a fork of
   django-lasuite rebuilt into the three images).
4. **Silent login**: (a) on by default in the STARTX charts and the operator, values to turn it off; (b) off, documented.
5. **Apps outside the `Suite`**: (a) clients declared in the `Suite` (`spec.identity.extraClients`), managed by the operator, plus a documented manual way;
   (b) manual way only; (c) a new namespaced resource pointing at a `Suite`.

## Decision

User decisions of 2026-12-09, all for `v0.6`:

1. **One realm per `Suite`, strict** (1a). SSO and global logout hold between the apps of one `Suite`, never between `Suite`s (tenant isolation, ADR-0011). The
   ownership tag names the owner: `lasuite.startx.fr/managed: "<namespace>/<name>"`; a realm or client owned by another `Suite` is a `RealmConflict`, and only
   its owner deletes it. The `lasuite-dev` lab stays as it is (one `Suite` per app) and gains an **all-in-one** example, a `Suite` that serves the three apps in
   one realm (namespace `lasuite-dev-allinone`); a separate **demo** use case (platform `demo`, namespace `lasuite-demo`) is deployable with `make demo-deploy` and
   removed with `make demo-destroy`.
2. **Back-channel logout** (2a). Every client the operator manages gets `backchannel.logout.url` = `https://<host>/api/v1.0/backchannel-logout/` and
   `backchannel.logout.session.required: true`; the apps run database-backed sessions (`django.contrib.sessions.backends.cached_db`), configurable in the charts:
   an environment setting for Docs, a small change in the `lsn-drive` and `lsn-messages` forks where the engine is hard-coded. Front-channel logout and session
   refresh are not used.
3. **Accept, then correct** (3a). In `v0.6` a global logout closes all the user's sessions in each app; the `sid` behaviour of Keycloak is checked on the lab and,
   if confirmed, a small fix (read `sid` from the ID token) is proposed to `suitenumerique/django-lasuite` through WP-0011 (rules R1, R5, R6: a person opens it).
   The fix is prepared in the fork `lsn-django-lasuite` (cloned in the workspace), but shipping a fork build is a last resort: it means rebuilding the image of
   every app that uses the library. It ships from the fork only for a security flaw or a change we cannot avoid; the accepted `sid` gap is neither, so the
   apps keep the upstream release until upstream takes the fix.
4. **Silent login on by default** (4a): the `keycloak` preset of the STARTX charts and the Docs values rendered by the operator set
   `FRONTEND_SILENT_LOGIN_ENABLED=True`; values turn it off.
5. **Declared clients plus a manual way** (5a). `Suite.spec.identity.extraClients` lists clients for apps the `Suite` does not deploy (name, root URL, redirect
   and post-logout URIs, back-channel URL); the operator creates them with the owner tag, repairs them like the app clients and writes their connection Secret.
   A client created by hand in the console stays the customer's: the operator never touches it, and the guide says how to set its back-channel URL.

## Consequences

- Good: SSO comes from Keycloak itself; the operator only keeps every app of a tenant in one realm and declares the logout URL. No new component.
- Good: back-channel logout is the OIDC standard and already in django-lasuite; ProConnect brokering (`v0.11`) keeps working, since the apps only talk to Keycloak.
- Good: the owner tag closes the shared-realm hole found in `v0.5`.
- Bad: database sessions add a write per session change and need `clearsessions` on a schedule; Drive and Messages carry a fork change until upstream takes it.
- Bad: until the `sid` fix, signing out on one device signs the user out on all their devices, in every app of the `Suite`. **Proven on 2026-12-10** on Drive with two sessions of one user: the logout token
  has a `sid`, but `oidc_sid` is `None` in every session (the library reads it from the token endpoint response; it is a claim of the ID token). The fix is ready in the fork `lsn-django-lasuite`
  (commit `eea37d1`), proposed upstream through WP-0011, and is in **no image**: the gap is accepted in `v0.6`, as decided above.
- Bad: no SSO between `Suite`s, by design; the dev lab shows SSO only in its all-in-one `Suite`.
- Bad: a logout started at ProConnect does not reach Keycloak unless ProConnect calls it back; out of scope here (WP-0007, `v0.11`).
- Bad, handled (found 2026-12-09 while writing the e2e): the back-channel logout needs Keycloak to trust the certificate of each app, which it calls at its
  public host. A managed Keycloak trusts the CA of the OpenShift router (copied from `openshift-config-managed/default-ingress-cert`) and, through
  `network.tls.trustedCASecretRef`, any other private CA; a public CA needs nothing. An external Keycloak must be given the CA of the apps by its owner
  (lsn-operator `35c51a8`).
- Follow-up: [WP-0013](../wp/WP-0013-single-sign-on-and-global-logout.md); an amendment of ADR-0021 for `lasuite-dev-allinone` and `lasuite-demo`; the operator tasks
  recorded in lsn-operator WP-0004 when `v0.6` starts; the WP-0010 `v0.6` row.
