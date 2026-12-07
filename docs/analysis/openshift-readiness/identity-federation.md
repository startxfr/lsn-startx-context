# Identity federation: ProConnect and Keycloak

Date: 2026-12-07. Decision: [ADR-0011](../../adr/ADR-0011-identity-federation-keycloak-broker.md).

## Two kinds of customers

| Mode | Customer | Users |
|---|---|---|
| **Public sector** (local authorities, administrations) | collectivité, OPSN, ministry | public agents who log in with ProConnect, plus people without a ProConnect identity (elected officials, contractors, new mailboxes) |
| **Private** | company, association | accounts in the customer's own directory |

## Federation patterns

| Criterion | A: each app talks to ProConnect | **B: apps talk to Keycloak, Keycloak federates ProConnect** | C: Keycloak only |
|---|---|---|---|
| ProConnect registrations | one per app, per environment, per tenant | **one per tenant** | none |
| App configuration | Each app handles the signed-JWT userinfo, `usual_name`, ACR through claims, and strict parameters | **one standard OIDC provider for every app** | standard |
| Users without ProConnect | no | yes | yes |
| Central roles and groups (Messages `identity_sync`, People claims) | no | yes | yes |
| Who uses it | DINUM's own instances | ANCT Suite territoriale, openDesk | private customers |

We chose **B for the public sector and C for private customers**. The apps see only
Keycloak, so the public-sector and private modes differ only in the Keycloak realm, not in
the configuration of each app.

## ProConnect as an upstream IdP

Sources: <https://partenaires.proconnect.gouv.fr/docs/fournisseur-service>.

**Discovery and flow**

- Discovery document: `https://<proconnect-domain>/api/v2/.well-known/openid-configuration`.
  There are two platforms: Internet and RIE.
- Authorization code flow:
  - `state` and `nonce` must each be at least 32 characters.
  - **Any unknown extra parameter is rejected** with `Y000400`.
  - The redirect URI must match exactly, and an authorization code lives 60 s.

**Tokens and claims**

- The ID token and the userinfo response are signed (RS256, ES256 or HS256). Userinfo comes back as a **JWT**.
- Claims:
  - from the identity provider: `given_name`, `usual_name`, `email`, `uid`, `siret`;
  - computed by ProConnect: `sub`, `idp_id`, `organization_label`.
- ACR and MFA:
  - Request them through the `claims` parameter, then check `acr` in the ID token.
  - Levels go from `eidas1` to `eidas1-mfa`. MFA becomes mandatory on sensitive State systems on 2027-02-28.

**Logout and session**

- Logout: `GET /api/v2/session/end` with `id_token_hint`, `state` and `post_logout_redirect_uri`.
- The session lasts 12 h.

**Registration**

- Registration goes through **DataPass**; DINUM takes about 5 working days.
- A vendor may file it **on behalf of** the administration, which stays the data controller.
- A private organisation may use ProConnect **only to authenticate public-sector professionals**.

**`sub` is pairwise**: it is specific to each ProConnect client (confirmed 2026-12-07).

**Keycloak side**

- Broker with the built-in **generic OpenID Connect provider** of the standard RHBK image
  ([ADR-0011](../../adr/ADR-0011-identity-federation-keycloak-broker.md)).
- The [InseeFr/Keycloak-FranceConnect](https://github.com/inseefr/Keycloak-FranceConnect) extension
  is not used: it would need a custom image.
- Because `sub` is pairwise, keep one ProConnect client per tenant realm for life.
- First-login mappers:
  - `usual_name` → `lastName`;
  - `siret` → the user attribute `siret`;
  - ProConnect role → the attribute behind `proconnect:roles`.

## What each app needs from Keycloak

| App | Client needs | Mappers and attributes |
|---|---|---|
| Docs | confidential client, `openid email profile` | none |
| Drive | same | `siret` claim if DeployCenter entitlements are used |
| Messages | `messages` client; also a `serviceaccount-messages` client with realm-management rights and the `kc-admin-api` scope for `identity_sync` | Upstream asks for its own image. With the standard RHBK image we lose mandatory TOTP (`bulk-role-membership`), the custom-attribute claims (`map-group-attribute`) and the `lst-dsfr` theme. `identity_sync` still works |
| People (wave 2) | client + resource server (JSON introspection, RS256) | `siret`, and a claim literally named `proconnect:roles` |
| Meet, Conversations | standard | none |

## Chart presets

Inside the apps, the chart only needs a **generic OIDC preset** derived from an issuer URL:

| | `keycloak` (our default) | `proconnect` (upstream value only) |
|---|---|---|
| Endpoints | `{issuer}/protocol/openid-connect/{auth,token,userinfo,certs,logout}` | `{issuer}/api/v2/{authorize,token,userinfo,jwks,session/end}` |
| Scopes | `openid email profile` | `openid email given_name usual_name siret` |
| Extra parameters | `{}` | `{"acr_values":"eidas1"}` |
| Full name fields | `given_name,family_name` | `given_name,usual_name` |
| Client secret | `existingSecret` + `secretKeyRef` | same |

Some variable names differ between products: Docs uses `OIDC_USERINFO_ESSENTIAL_CLAIMS` where Drive uses
`OIDC_USER_INFO`. Each chart therefore carries its own preset.

The operator creates one Keycloak client per app and fills in its Secret.

## Open questions

- Does Keycloak's generic OIDC broker handle ProConnect's specifics? To test in WP-0007:
  - userinfo returned as a signed JWT;
  - no extra authorize parameter accepted;
  - `acr` requested through `claims`.
- Upstream Docs plans to migrate "users to accounts"; `suitenumerique/accounts` may later take
  Keycloak's broker role. Watch it.
