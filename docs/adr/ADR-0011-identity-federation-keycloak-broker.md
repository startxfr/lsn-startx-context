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
- **Public-sector mode**: the realm brokers ProConnect, either through the InseeFr
  "Agent Connect" provider or through generic OIDC. Local accounts cover users without
  ProConnect. First-login mappers fill `lastName` (from `usual_name`), `siret` and the role
  claims.
- **Private mode**: the same realm, without the ProConnect broker. The customer's directory is
  plugged in through LDAP or OIDC federation.
- **ProConnect registration**: STARTX files one DataPass per tenant **on behalf of** the
  administration, which stays data controller. STARTX is the technical contact.
- **Keycloak image**: a custom RHBK image carries the Messages providers (theme, script mapper,
  bulk-role-membership) and the ProConnect broker extension.
- **Clients**: one Keycloak client per app, and its Secret, created by the operator. Messages
  also gets its `identity_sync` service-account client.

## Consequences

- Good: one ProConnect registration per tenant instead of one per app. The app configuration
  is identical in both modes.
- Good: users without ProConnect, mailbox provisioning and central roles work.
- Bad: Keycloak becomes critical and must be highly available on compact and production
  clusters.
- Bad: a custom RHBK image must be maintained, and its support status checked with Red Hat.
- Open: is ProConnect `sub` pairwise? May one client serve several local authorities? To ask
  ProConnect support.
- Follow-up: [WP-0007](../wp/WP-0007-identity-keycloak-realm.md).
