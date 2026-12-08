{
  "realm": "docs",
  "enabled": true,
  "registrationAllowed": false,
  "clients": [
    {
      "clientId": "docs",
      "enabled": true,
      "protocol": "openid-connect",
      "publicClient": false,
      "secret": "__CLIENT_SECRET__",
      "standardFlowEnabled": true,
      "directAccessGrantsEnabled": false,
      "redirectUris": ["https://docs-test.apps.lsnsno.startx.fr/*"],
      "webOrigins": ["https://docs-test.apps.lsnsno.startx.fr"],
      "attributes": {"post.logout.redirect.uris": "https://docs-test.apps.lsnsno.startx.fr/*"}
    }
  ],
  "users": [
    {
      "username": "docs1", "enabled": true, "email": "docs1@example.com", "emailVerified": true,
      "firstName": "Docs", "lastName": "One",
      "credentials": [{"type": "password", "value": "__USER_PASSWORD__", "temporary": false}]
    },
    {
      "username": "docs2", "enabled": true, "email": "docs2@example.com", "emailVerified": true,
      "firstName": "Docs", "lastName": "Two",
      "credentials": [{"type": "password", "value": "__USER_PASSWORD__", "temporary": false}]
    }
  ]
}
