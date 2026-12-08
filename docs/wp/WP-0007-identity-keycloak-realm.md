# WP-0007: Keycloak realm and ProConnect brokering

- Status: in progress (started 2026-12-08, needed by `v0.5`, 2027-01-08, WP-0010)
- Owner: Christophe Larue; work done by lsn-assist (Claude session, coordinated by lsn-main)
- Created: 2026-12-07 · Updated: 2026-12-08
- Related: [ADR-0011](../adr/ADR-0011-identity-federation-keycloak-broker.md),
  [identity federation analysis](../analysis/openshift-readiness/identity-federation.md)

## Objective

A tenant realm template on the **standard RHBK image** lets Docs, Drive and Messages log in through
Keycloak. It works in private mode (local accounts) and in public-sector mode (ProConnect brokered,
integration platform).

## Scope

- **In**
  - RHBK operator with the standard image, and community Keycloak on OKD.
  - Realm template (`KeycloakRealmImport`) containing:
    - clients for docs, drive and messages;
    - the `serviceaccount-messages` client (realm-management roles and the `kc-admin-api` scope);
    - mappers for `siret` and `proconnect:roles`;
    - the ProConnect identity provider (generic OIDC, optional).
  - The DataPass procedure.
- **Out**
  - Custom Keycloak images and providers.
  - Messages' mandatory TOTP and custom-attribute claims.
  - People's resource-server setup (wave 2).
  - Realm changes after day 1. These belong to the operator, because `KeycloakRealmImport` only
    creates realms.

## Tasks

- [ ] Deploy RHBK, with a CNPG database, on the wave 0 baseline. Pin the operator channel.
      The operator supports three database modes and two external Keycloak levels (lsn-operator ADR-0014):
      test on the SNO the CNPG cluster made by the operator and an existing CNPG cluster.
- [ ] Write the customer checklist for an external Keycloak in connection-only mode: the realm and client
      settings the customer creates (redirect URIs, scopes, mappers, ProConnect broker in public-sector
      mode), taken from the realm template. It feeds case 5 of the lsn-operator identity guide.
- [ ] Write the realm template: one confidential client per app, redirect URIs, `serviceaccount-messages`.
      Use the operator's naming (lsn-operator ADR-0007), so the template can be encoded as-is:
      realm `<namespace>-<name>` of the Suite (immutable once created), and the operator's
      admin client `lsn-operator` in the `master` realm.
- [ ] Configure the ProConnect integration platform as a generic OIDC identity provider. Check that it handles:
  - [ ] userinfo returned as a signed JWT;
  - [ ] `nonce`, and a `state` of at least 32 characters;
  - [ ] no extra authorize parameter (`Y000400`);
  - [ ] `acr` requested through `claims`;
  - [ ] logout via `session/end`.
- [ ] First-login flow: import `usual_name` into `lastName`, and the `siret` and role attributes.
      Keep "detect existing user" on, since `sub` is pairwise and links depend on the client.
- [ ] Check every app with `oidc.preset: keycloak` in both modes.
      For Messages: run `identity_sync` with `FEATURE_MAILDOMAIN_MANAGE_TOTP` off.
- [ ] Write the DataPass procedure: one ProConnect client per tenant realm, filed on behalf of
      the administration, with STARTX as the technical contact.

## Done criteria

- On SNO, one local Keycloak user logs in to Docs, Drive and Messages, and an admin-created
  mailbox appears as a Keycloak user.
- A ProConnect integration test account logs in to the three apps through the broker.

## Upstream contribution

None planned. A later option is to propose that Messages replace its script mapper with
standard mappers, which would need its own decision.
