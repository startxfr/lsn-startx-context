# Guides

Step-by-step guides for operators who install or run La Suite numérique with the STARTX charts and
tools. A guide turns facts proven in a WP into steps: the WP keeps the test log, the guide keeps the
procedure. When a guide and a WP disagree, the WP and its test bed are the source.

| Guide | What it covers | Source |
|---|---|---|
| [demo-on-openshift.md](demo-on-openshift.md) | Try La Suite numérique with lsn-operator on a bare OpenShift 4.22 cluster: prerequisites, `make demo-deploy`, a walk-through of single sign-on and global logout, `make demo-destroy`, known limits. Not run end to end yet | [WP-0013](../wp/WP-0013-single-sign-on-and-global-logout.md), [environments/openshift/demo](../../environments/openshift/demo/README.md) |
| [messages-on-openshift.md](messages-on-openshift.md) | Install Messages on OpenShift with the STARTX chart: prerequisites, Secrets, inbound and outbound mail, DKIM, spam filter, traps | [WP-0006](../wp/WP-0006-messages-helm-chart.md) |
| [startx-charts-values-contract.md](startx-charts-values-contract.md) | The values shared by the Docs, Drive and Messages charts (`openshift`, `route.*`, `oidc.*`, `mediaProxy.*`, placement, `existingSecret`, `envVars`, `extraVolumes`, Job labels) and where the charts differ | [ADR-0012](../adr/ADR-0012-openshift-support-in-upstream-charts.md), the charts' `tests/openshift.sh` |
