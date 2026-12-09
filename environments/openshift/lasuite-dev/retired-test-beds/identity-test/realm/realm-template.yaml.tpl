# Tenant realm template of the Suite (WP-0007), as a KeycloakRealmImport. The operator will encode the same content through the Admin
# API (lsn-operator ADR-0007): realm name <namespace>-<name> of the Suite, immutable; every object it declares carries the attribute
# lasuite.startx.fr/managed. Placeholders: __NAME__ (the KeycloakRealmImport), __REALM__, __DOCS_HOST__, __DRIVE_HOST__, __MESSAGES_HOST__ are
# replaced by render.sh; ${NAME} ones come from the Secret lsn-kc-clients through spec.placeholders (no secret in this file).
# Public-sector mode adds the ProConnect identity provider (proconnect-idp.yaml.tpl, merged by render.sh). Users are not part of the
# template (only the lab adds two, lab-users.yaml.tpl).
apiVersion: k8s.keycloak.org/v2alpha1
kind: KeycloakRealmImport
metadata:
  name: __NAME__
  namespace: lsn-kc-test
spec:
  keycloakCRName: keycloak
  placeholders:
    DOCS_SECRET: {secret: {name: lsn-kc-clients, key: docs}}
    DRIVE_SECRET: {secret: {name: lsn-kc-clients, key: drive}}
    MESSAGES_SECRET: {secret: {name: lsn-kc-clients, key: messages}}
    MESSAGES_SA_SECRET: {secret: {name: lsn-kc-clients, key: messages-sa}}
    LAB_PASSWORD: {secret: {name: lsn-kc-clients, key: lab-password}}
  realm:
    realm: __REALM__
    displayName: __REALM__
    enabled: true
    sslRequired: external
    registrationAllowed: false
    resetPasswordAllowed: false
    loginWithEmailAllowed: true
    duplicateEmailsAllowed: false
    rememberMe: false
    # token and session lifetimes the operator declares (ProConnect sessions last 12 h)
    accessTokenLifespan: 300
    ssoSessionIdleTimeout: 28800
    ssoSessionMaxLifespan: 43200
    attributes:
      lasuite.startx.fr/managed: "true"
    # `siret` and `proconnect_roles` are user attributes: Keycloak 26 drops attributes that the user profile does not declare
    components:
      org.keycloak.userprofile.UserProfileProvider:
        - providerId: declarative-user-profile
          config:
            kc.user.profile.config:
              - |-
                {"attributes":[
                  {"name":"username","displayName":"${username}","validations":{"length":{"min":3,"max":255},"username-prohibited-characters":{},"up-username-not-idn-homograph":{}},"permissions":{"view":["admin","user"],"edit":["admin","user"]},"multivalued":false},
                  {"name":"email","displayName":"${email}","validations":{"email":{},"length":{"max":255}},"required":{"roles":["user"]},"permissions":{"view":["admin","user"],"edit":["admin","user"]},"multivalued":false},
                  {"name":"firstName","displayName":"${firstName}","validations":{"length":{"max":255},"person-name-prohibited-characters":{}},"permissions":{"view":["admin","user"],"edit":["admin","user"]},"multivalued":false},
                  {"name":"lastName","displayName":"${lastName}","validations":{"length":{"max":255},"person-name-prohibited-characters":{}},"permissions":{"view":["admin","user"],"edit":["admin","user"]},"multivalued":false},
                  {"name":"siret","displayName":"SIRET","permissions":{"view":["admin","user"],"edit":["admin"]},"multivalued":false},
                  {"name":"proconnect_roles","displayName":"ProConnect roles","permissions":{"view":["admin","user"],"edit":["admin"]},"multivalued":true}
                ],"unmanagedAttributePolicy":"ADMIN_EDIT"}
    # First login through a broker (ProConnect). "Create User If Unique" detects an existing user (by email), and then "Handle Existing Account" links the
    # accounts after a confirmation and a check by email or password: `sub` is pairwise, so a re-registered ProConnect client must find its users again.
    # Review Profile only asks when something is missing (the mappers fill the names and the email).
    authenticationFlows:
      - alias: lsn first broker login
        description: First broker login of the Suite realm, with "detect existing user"
        providerId: basic-flow
        topLevel: true
        builtIn: false
        authenticationExecutions:
          - authenticator: idp-review-profile
            authenticatorConfig: lsn review profile
            requirement: REQUIRED
            priority: 10
            userSetupAllowed: false
            autheticatorFlow: false
          - flowAlias: lsn user creation or linking
            requirement: REQUIRED
            priority: 20
            userSetupAllowed: false
            autheticatorFlow: true
      - alias: lsn user creation or linking
        providerId: basic-flow
        topLevel: false
        builtIn: false
        authenticationExecutions:
          - authenticator: idp-create-user-if-unique
            authenticatorConfig: lsn create unique user
            requirement: ALTERNATIVE
            priority: 10
            userSetupAllowed: false
            autheticatorFlow: false
          - flowAlias: lsn handle existing account
            requirement: ALTERNATIVE
            priority: 20
            userSetupAllowed: false
            autheticatorFlow: true
      - alias: lsn handle existing account
        providerId: basic-flow
        topLevel: false
        builtIn: false
        authenticationExecutions:
          - authenticator: idp-confirm-link
            requirement: REQUIRED
            priority: 10
            userSetupAllowed: false
            autheticatorFlow: false
          - flowAlias: lsn account verification options
            requirement: REQUIRED
            priority: 20
            userSetupAllowed: false
            autheticatorFlow: true
      - alias: lsn account verification options
        providerId: basic-flow
        topLevel: false
        builtIn: false
        authenticationExecutions:
          - authenticator: idp-email-verification
            requirement: ALTERNATIVE
            priority: 10
            userSetupAllowed: false
            autheticatorFlow: false
          - flowAlias: lsn verify existing account by re-authentication
            requirement: ALTERNATIVE
            priority: 20
            userSetupAllowed: false
            autheticatorFlow: true
      - alias: lsn verify existing account by re-authentication
        providerId: basic-flow
        topLevel: false
        builtIn: false
        authenticationExecutions:
          - authenticator: idp-username-password-form
            requirement: REQUIRED
            priority: 10
            userSetupAllowed: false
            autheticatorFlow: false
    authenticatorConfig:
      - alias: lsn review profile
        config: {update.profile.on.first.login: missing}
      - alias: lsn create unique user
        config: {require.password.update.after.registration: "false"}
    clients:
      - clientId: docs
        name: Docs
        enabled: true
        protocol: openid-connect
        publicClient: false
        secret: ${DOCS_SECRET}
        standardFlowEnabled: true
        implicitFlowEnabled: false
        directAccessGrantsEnabled: false
        serviceAccountsEnabled: false
        rootUrl: https://__DOCS_HOST__
        baseUrl: https://__DOCS_HOST__
        redirectUris: ["https://__DOCS_HOST__/api/v1.0/callback/"]
        webOrigins: ["https://__DOCS_HOST__"]
        defaultClientScopes: [web-origins, acr, profile, roles, basic, email]
        attributes:
          post.logout.redirect.uris: https://__DOCS_HOST__/*
          lasuite.startx.fr/managed: "true"
        protocolMappers: &siretMapper
          - name: siret
            protocol: openid-connect
            protocolMapper: oidc-usermodel-attribute-mapper
            consentRequired: false
            config:
              user.attribute: siret
              claim.name: siret
              jsonType.label: String
              id.token.claim: "true"
              access.token.claim: "true"
              userinfo.token.claim: "true"
      - clientId: drive
        name: Drive
        enabled: true
        protocol: openid-connect
        publicClient: false
        secret: ${DRIVE_SECRET}
        standardFlowEnabled: true
        implicitFlowEnabled: false
        directAccessGrantsEnabled: false
        serviceAccountsEnabled: false
        rootUrl: https://__DRIVE_HOST__
        baseUrl: https://__DRIVE_HOST__
        redirectUris: ["https://__DRIVE_HOST__/api/v1.0/callback/"]
        webOrigins: ["https://__DRIVE_HOST__"]
        defaultClientScopes: [web-origins, acr, profile, roles, basic, email]
        attributes:
          post.logout.redirect.uris: https://__DRIVE_HOST__/*
          lasuite.startx.fr/managed: "true"
        protocolMappers: *siretMapper
      - clientId: messages
        name: Messages
        enabled: true
        protocol: openid-connect
        publicClient: false
        secret: ${MESSAGES_SECRET}
        standardFlowEnabled: true
        implicitFlowEnabled: false
        directAccessGrantsEnabled: false
        serviceAccountsEnabled: false
        rootUrl: https://__MESSAGES_HOST__
        baseUrl: https://__MESSAGES_HOST__
        redirectUris:
          - https://__MESSAGES_HOST__/api/v1.0/callback/
          - https://__MESSAGES_HOST__/api/v1.0/logout-callback/
        webOrigins: ["https://__MESSAGES_HOST__"]
        defaultClientScopes: [web-origins, acr, profile, roles, basic, email]
        attributes:
          post.logout.redirect.uris: https://__MESSAGES_HOST__/*
          lasuite.startx.fr/managed: "true"
        protocolMappers: *siretMapper
      # identity_sync of Messages: the service account of this client calls the Admin REST API of THIS realm
      - clientId: serviceaccount-messages
        name: Messages identity sync
        enabled: true
        protocol: openid-connect
        publicClient: false
        secret: ${MESSAGES_SA_SECRET}
        standardFlowEnabled: false
        implicitFlowEnabled: false
        directAccessGrantsEnabled: false
        serviceAccountsEnabled: true
        authorizationServicesEnabled: true
        rootUrl: https://__MESSAGES_HOST__
        defaultClientScopes: [kc-admin-api, web-origins, acr, profile, roles, basic, email]
        attributes:
          lasuite.startx.fr/managed: "true"
    users:
      - username: service-account-serviceaccount-messages
        enabled: true
        serviceAccountClientId: serviceaccount-messages
        clientRoles:
          realm-management: [query-users, manage-users, view-users, view-realm]
