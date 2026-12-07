# ADR-0011: Identity federation: Keycloak always, ProConnect brokered

- Status: accepted
- Date: 2026-12-07
- Deciders: STARTX La Suite numérique team
- Related: [identity federation analysis](../analysis/openshift-readiness/identity-federation.md),
  [ADR-0010](ADR-0010-infrastructure-providers.md), [WP-0007](../wp/WP-0007-identity-keycloak-realm.md)

## Context and problem

The suite serves two kinds of customers:

- **Public sector** (local authorities, administrations). Their agents log in with ProConnect,
  but some users have no ProConnect identity (elected officials, new mailboxes).
- **Private organisations**, who use their own directory. They may use ProConnect only to
  authenticate public agents.

Every app speaks OIDC through django-lasuite. Messages and People need more than login:
Keycloak admin API provisioning, and the `siret` and `proconnect:roles` claims.

## Considered options

1. Keycloak always; in public-sector mode, Keycloak brokers ProConnect as an upstream IdP.
2. Each app talks directly to ProConnect or to Keycloak, depending on a flag.
3. Both, with the broker as default.

## Decision

Chosen option 1.

- **Every app is a client of one Keycloak.** RHBK on OCP, community Keycloak on OKD, with one
  realm per tenant.
- **Public-sector mode**: the realm brokers ProConnect through Keycloak's built-in
  **generic OpenID Connect identity provider**. Local accounts cover users without
  ProConnect. First-login mappers fill `lastName` (from `usual_name`), `siret` and the role
  claims.
- **ProConnect `sub` is pairwise, i.e. specific to each client** (confirmed 2026-12-07).
  Keycloak links a brokered user by (IdP alias, `sub`), so each tenant realm keeps **one
  ProConnect client for its whole life**. If the client is ever re-registered, every link
  breaks. Users are then re-linked by email through the "first broker login" flow, so that
  flow must keep "detect existing user" enabled.
- **Private mode**: the same realm, without the ProConnect broker. The customer's directory is
  plugged in through LDAP or OIDC federation.
- **ProConnect registration**: STARTX files one DataPass per tenant **on behalf of** the
  administration, which stays data controller. STARTX is the technical contact.
- **Keycloak image**: the **standard Red Hat build of Keycloak image, with no custom
  provider**, so it stays fully supported (decided 2026-12-07). Consequences for Messages,
  whose upstream docs ask for its own `messages-keycloak` image:
  - `identity_sync` (mailbox provisioning through the Admin API) **works**: it uses only the
    standard API.
  - Mandatory TOTP per mail domain is **not available**: it needs `bulk-role-membership`.
    Leave `FEATURE_MAILDOMAIN_MANAGE_TOTP` off and `KEYCLOAK_TOTP_ROLE_ID` unset.
  - Mail-domain custom attributes are **not copied into tokens**: that needs the
    `map-group-attribute` script mapper.
  - The login pages use the default Keycloak theme instead of `lst-dsfr`.
  - The InseeFr ProConnect extension is not used.
- **Clients**: one Keycloak client per app, and its Secret, created by the operator. Messages
  also gets its `identity_sync` service-account client.

## Consequences

- Good: one ProConnect registration per tenant instead of one per app. The app configuration
  is identical in both modes.
- Good: users without ProConnect, mailbox provisioning and central roles work.
- Bad: Keycloak becomes critical and must be highly available on compact and production
  clusters.
- Good: there is no custom image to build. RHBK stays fully supported by Red Hat.
- Bad: Messages loses mandatory TOTP per domain, the custom-attribute claims and the DSFR
  theme. They can come back later through an ADR (a supported theme-only image, or an
  upstream move to standard mappers).
- To verify in [WP-0007](../wp/WP-0007-identity-keycloak-realm.md): the generic OIDC broker
  works with ProConnect:
  - userinfo is returned as a signed JWT;
  - extra authorize parameters are rejected;
  - `acr` is requested through `claims`.
- Follow-up: [WP-0007](../wp/WP-0007-identity-keycloak-realm.md).
