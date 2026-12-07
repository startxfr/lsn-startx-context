# WP-0007: Keycloak realm and ProConnect brokering

- Status: draft
- Owner: –
- Created: 2026-12-07 · Updated: 2026-12-07
- Related: [ADR-0011](../adr/ADR-0011-identity-federation-keycloak-broker.md),
  [identity federation analysis](../analysis/openshift-readiness/identity-federation.md)

## Objective

A tenant realm template and a custom Keycloak image let Docs, Drive and Messages log in through Keycloak,
in private mode (local accounts) and in public-sector mode (ProConnect brokered, integration platform).

## Scope

- **In:**
  - A custom RHBK image with:
    - the Messages providers;
    - the ProConnect broker extension;
    - an equivalent image for community Keycloak on OKD.
  - A realm template (`KeycloakRealmImport`): clients for docs, drive and messages, the
    `serviceaccount-messages` client, mappers (`siret`, `proconnect:roles`), and the ProConnect
    identity provider (optional).
  - The DataPass procedure.
- **Out:**
  - People's resource-server setup (wave 2).
  - Managing realms after day 1. The operator owns that, because `KeycloakRealmImport` only creates realms.

## Tasks

- [ ] Build the image from `lsn-messages/src/keycloak` and `InseeFr/Keycloak-FranceConnect` on top of the RHBK base image; pin its version.
- [ ] Write the realm template, with one confidential client per app and their redirect URIs.
- [ ] Configure the ProConnect broker on the integration platform. Map `usual_name` to `lastName` and keep `siret` and the roles. Request `acr` through `claims`.
- [ ] Check that each app works with `oidc.preset: keycloak` in both modes.
- [ ] Ask ProConnect support:
  - Is `sub` pairwise?
  - Can one client serve several collectivités?
  - May STARTX be the technical contact on behalf of a collectivité?
- [ ] Ask Red Hat whether a custom RHBK image with these providers is supported.
- [ ] Write the DataPass procedure.

## Done criteria

- On SNO, one user logs in to Docs, Drive and Messages with a local Keycloak account.
- A ProConnect integration test account logs in to the three apps through the broker.

## Upstream contribution

None planned. Messages' Keycloak providers are reused as they are.
