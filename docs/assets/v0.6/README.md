# Screenshots of the v0.6 demo and release (2026-12-10)

Ten screenshots taken by the user on 2026-12-10, between 10:13 and 10:18 (desktop clock), on the lab cluster
(`*.apps.lsnsno.startx.fr`), after the demo was updated in place to lsn-operator `v0.6.0-rc.2` and the suite release
`2027.1.0-alpha.4`. They were cropped by the user (browser chrome, address bar and clock removed) and are kept as proof
for the `v0.6` release. Context: [v0.6-gate.md](../../../environments/openshift/lasuite-dev/v0.6-gate.md),
[WP-0013](../../wp/WP-0013-single-sign-on-and-global-logout.md) L4 and the
[demo guide](../../guides/demo-on-openshift.md).

| File | Time | What it proves |
|---|---|---|
| `01-demo-docs-document-created.png` | 10:14 | Docs of the demo (`docs-demo`) works for a signed-in user (avatar `DU`, the Keycloak user `demo`): a document "test document" is created, owned by that user, with some text saved. |
| `02-demo-drive-my-files.png` | 10:13 | Drive of the demo (the page "Fichiers", "Mes fichiers", empty) opens for a signed-in user (avatar `DU`). |
| `03-demo-messages-inbox.png` | 10:14 | Messages of the demo: the user sees the mailbox `demo@demo.example.com` (inbox empty, one message in the Outbox). The toast "Sending message..." is still on screen. |
| `04-demo-messages-sent-pending.png` | 10:14 | A message "test", sent at 10:13 from `demo@demo.example.com` to an outside address, sits in the Outbox with "This message has not yet been delivered to all recipients". Messages creates and queues an outgoing mail; it is **not** delivered, see the notes. |
| `05-console-installed-operators.png` | 10:17 | OpenShift console, Installed Operators, all projects: "La Suite numérique Operator" `0.6.0-rc.2` provided by STARTX, `Succeeded`, `Up to date`, in `lasuite-operator`; also the two Red Hat builds of Keycloak (`lasuite-demo`, `lasuite-dev`), CloudNativePG, cert-manager and GitOps, all `Succeeded`. |
| `06-console-lsn-operator-details.png` | 10:17 | Details of the operator: the provided APIs `Docs`, `Drive`, `File Scanner`, `Messages`, `Suite Platform` and `Suite`; created 2026-12-10, 9:53 AM. |
| `07-console-lsn-operator-subscription.png` | 10:17 | Subscription: channel `candidate-v0`, update approval `Automatic`, `Up to date`, `1 installed`, installed version CSV `lsn-operator.v0.6.0-rc.2`, CatalogSource `lsn-operator` `Healthy`, InstallPlan `install-6cgd6`. |
| `08-console-all-instances.png` | 10:18 | All instances of the operator's APIs across the namespaces: the `Suite`s and `SuitePlatform`s (`demo`, `dev`) and the `Docs` of the demo, with their conditions. The list ends in the middle of the page. |
| `09-console-suiteplatforms.png` | 10:18 | The two platforms `demo` and `dev`, each `Available` and `IdentityReady`. |
| `10-console-suites.png` | 10:18 | The `Suite`s `allinone` (`lasuite-dev-allinone`), `demo` (`lasuite-demo-suite`), `docs` and `drive` (`lasuite-dev-*`) with their conditions: `Available`, `ProviderAvailable`, `InfrastructureReady`, `IdentityReady`, and `SearchReady` for `allinone` and `demo`. `messages` is below the fold. |

## Notes

1. **`04`: the mail stays "not yet delivered".** This is expected: the demo has no outbound mail relay, so a mail to an address
   outside the demo domain cannot leave. It is not a sign-in problem and not a defect of the operator or the charts. Do not present
   it as a delivered mail. The toast "Sending message..." in `03` and `04` belongs to the same pending delivery.
2. **Time zones in the console.** The `Last updated` columns of the lists (`08`, `09`, `10`) show times such as `5:18 AM`, in another
   time zone than the desktop clock (`10:18`), while the detail pages (`06`, `07`) show times that match the clock (`9:53 AM` for the
   creation of the CSV). Do not read the two as the same clock.
3. **What these screenshots do not show.** They show the single sign-in result (the same lab user `demo`, avatar `DU`, in Docs, Drive and
   Messages) and the installed release. They do not show the logout. The global logout is proven by traces: on the all-in-one Suite
   of the lab ([v0.6-gate.md](../../../environments/openshift/lasuite-dev/v0.6-gate.md), rows 6 and 7) and on the demo itself, by lsn-assist
   on `v0.6.0-rc.2` (a logout started at Docs, back-channel `204` from the three apps, then `401` for both sessions), recorded in the
   [demo README](../../../environments/openshift/demo/README.md) and in WP-0013 L4.
4. **Kept on purpose, the user's decision.** The console banner "You are logged in as a temporary administrative user" and the menu
   `kube:admin` are visible in `05` to `10`, and `04` shows an e-mail address of the user in the `To:` line.
