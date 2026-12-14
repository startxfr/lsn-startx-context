# Work packages

Planned units of work. Copy [template.md](template.md), use the next free number,
file name `WP-NNNN-kebab-title.md`, and add a line below. A WP that leads to an
upstream pull request records the decision and the PR link (rule R6).

| WP | Title | Status | Owner |
|---|---|---|---|
| [WP-0001](WP-0001-local-kind-environment.md) | Local kind environment: infrastructure + Docs | done | lsn-assist |
| [WP-0002](WP-0002-lsn-operator-bootstrap.md) | Bootstrap `lsn-operator` | done | Christophe Larue |
| [WP-0003](WP-0003-openshift-platform-baseline.md) | OpenShift platform baseline on SNO (wave 0) | done | lsn-assist |
| [WP-0004](WP-0004-docs-chart-openshift.md) | Docs chart on OpenShift (wave 1) | done | Christophe Larue |
| [WP-0005](WP-0005-drive-chart-openshift.md) | Drive chart on OpenShift (wave 1) | done | Christophe Larue (lsn-assist) |
| [WP-0006](WP-0006-messages-helm-chart.md) | Messages Helm chart (wave 1) | done | Christophe Larue |
| [WP-0007](WP-0007-identity-keycloak-realm.md) | Keycloak realm and ProConnect brokering | done | Christophe Larue (lsn-assist) |
| [WP-0008](WP-0008-mvp-integration-openshift.md) | MVP integration on OpenShift: Docs, Drive, Messages | in progress | Christophe Larue |
| [WP-0009](WP-0009-messages-configurable-search-index.md) | Messages: configurable OpenSearch index name | done | Christophe Larue |
| [WP-0010](WP-0010-release-roadmap.md) | Release roadmap, December 2026 to December 2027 | ready | lsn-main |
| [WP-0011](WP-0011-upstream-contributions.md) | Upstream contributions of the chart work (after `v1.0.0`) | draft | Christophe Larue |
| [WP-0012](WP-0012-openshift-baseline-compact-okd.md) | OpenShift baseline on the compact cluster and OKD | draft | lsn-socle |
| [WP-0013](WP-0013-single-sign-on-and-global-logout.md) | Single sign-on and global logout across the apps of a Suite (`v0.6`) | done | Christophe Larue |
| [WP-0014](WP-0014-lsn-grist-fork-chart-and-image.md) | lsn-grist-core, the fork, the chart and the image | draft | Christophe Larue |

## Planned

Not written yet; create the WP when the work starts.

- Kind environment: add People (desk) and menshen + find.
- Kind environment: add Meet with LiveKit.
- Kind environment: add Conversations.
- Kind environment: Messages without a Helm chart.
- Build images from the `lsn-*` forks and load them into kind.
- Wave 2 ([ADR-0014](../adr/ADR-0014-deployment-waves-and-mvp.md)): People chart and Keycloak claims; menshen + find
  on OpenShift; Meet chart + LiveKit exposure (needs an ADR: MetalLB vs `hostnetwork-v2`).
- Wave 3 warning: Collabora and OnlyOffice call Drive back on `WOPI_SRC_BASE_URL`, the server-to-server hairpin of WP-0004 finding D10 (self-signed router
  certificate, `301` to HTTPS when called through the Service): plan the internal door of the Docs chart for it ([WP-0005](WP-0005-drive-chart-openshift.md)).
- Wave 3: Conversations, Dictaphone, meet-whisperx chart (GPU), charts for transfers, projects,
  calendars (SabreDAV image), contacts; Collabora with a dedicated SCC; ClamAV for Messages.
