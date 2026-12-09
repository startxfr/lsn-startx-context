      # LAB ONLY, not part of the template: two local users for the browser test. The password is the Secret key lab-password.
      - username: docs1
        enabled: true
        email: docs1@example.com
        emailVerified: true
        firstName: Docs
        lastName: One
        credentials: [{type: password, value: "${LAB_PASSWORD}", temporary: false}]
      - username: docs2
        enabled: true
        email: docs2@example.com
        emailVerified: true
        firstName: Docs
        lastName: Two
        credentials: [{type: password, value: "${LAB_PASSWORD}", temporary: false}]
