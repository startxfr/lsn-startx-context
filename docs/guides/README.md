# Guides

Step-by-step guides for operators who install or run La Suite numérique with the STARTX charts and
tools. A guide turns facts proven in a WP into steps: the WP keeps the test log, the guide keeps the
procedure. When a guide and a WP disagree, the WP and its test bed are the source.

| Guide | What it covers | Source |
|---|---|---|
| [messages-on-openshift.md](messages-on-openshift.md) | Install Messages on OpenShift with the STARTX chart: prerequisites, Secrets, inbound and outbound mail, DKIM, spam filter, traps | [WP-0006](../wp/WP-0006-messages-helm-chart.md) |
| [startx-charts-values-contract.md](startx-charts-values-contract.md) | The values shared by the Docs, Drive and Messages charts (`openshift`, `route.*`, `oidc.*`, `mediaProxy.*`, placement, `existingSecret`, `envVars`, `extraVolumes`, Job labels) and where the charts differ | [ADR-0012](../adr/ADR-0012-openshift-support-in-upstream-charts.md), the charts' `tests/openshift.sh` |
