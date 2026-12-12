# 2026-12-12: both lab Suites move to suite release 2027.1.0-alpha.11

Record of a change on the SNO (`lsnsno`), by lsn-main, on the user's direct go (night of 2026-12-11 to 12:
"move allinone and demo to alpha.11 through the committed manifests, with BEFORE and AFTER traces and the
undo written; nothing else"). Read with [ADR-0021](../../../docs/adr/ADR-0021-dev-environment-naming.md) for the names.

## What changed

| Time (UTC) | Action | Suite |
|---|---|---|
| 23:34:12 | BEFORE trace (`scripts/trace.sh --label before-alpha11`) | both |
| 23:34:52 | `oc apply -f allinone/00-suite.yaml` (commit `68fbc83`: `spec.version` alpha.9 to alpha.11) | `lasuite-dev-allinone/allinone` |
| 23:34:54 | `oc patch suite demo --type merge -p '{"spec":{"version":"2027.1.0-alpha.11"}}'` (same value as the `SUITE_VERSION` default of `demo.sh` in `68fbc83`) | `lasuite-demo-suite/demo` |
| 23:36:11 | AFTER trace with `--wait 120` (CSV unchanged, every Suite Available and not Progressing) | both |

`oc diff` before the apply showed one line only: `spec.version`. The operator is `lsn-operator.v0.8.1`
(unchanged): it ignores the capability `malware-rescan` of alpha.11, so no re-scan CronJob exists on the lab yet.

## What the traces show (`trace.sh compare`)

- **Expected and seen:** in both Suites, the Drive backend, its celery beat and its celery default workers
  rolled once to `quay.io/startx_lsn/drive-backend:1.2.0-startx.4@sha256:a4cd969f…` (from `1.2.0-startx.2`).
  The Drive upgrade Jobs ran (8 completed pods per namespace).
- **Not changed:** Keycloak, Docs, Messages, the file scanner app and ClamAV, PostgreSQL, Valkey, the platform
  namespaces. Both Suites ended `Available`, not `Progressing`.
- **Not from this change:** in `lasuite-demo-suite`, the `filescanner-worker` pod changed. lsn-assist ran
  two F7 tests of 60 s on the demo Suite on the user's go (worker replicas 0 through the Suite values, at
  23:28:47 to 23:29:53Z and 23:33:27 to 23:34:34Z, the second started by the user). The second overlapped
  this move. Its residue on the demo Suite was `spec.apps.fileScanner.values: {"worker": {}}`. This record
  first called it harmless: it was not. The demo `FileScanner` reported `Supported` False, `ValuesConflict`,
  from 23:34:34Z until lsn-assist cleared the residue at 09:16:03Z on 2026-12-12 (fact review of lsn-assist).
  Lesson: announce every lab write to lsn-main first, so that two changes do not overlap, and read the
  conditions of every app after a lab write, not only those of the `Suite`.

Traces (outside the repository): `~/.local/state/lsn-gate/trace-before-alpha11-20261211T233412Z.txt` and
`trace-after-alpha11-20261211T233557Z.txt`.

## Undo

Back to alpha.9 (allowed before operator v0.10, which enforces no path; rolls Drive back to `1.2.0-startx.2`):

```bash
export KUBECONFIG=~/.kube/lsnsno.kubeconfig
git -C lsn-startx-context revert 68fbc83     # or edit allinone/00-suite.yaml back to 2027.1.0-alpha.9
oc apply -f lsn-startx-context/environments/openshift/lasuite-dev/allinone/00-suite.yaml
oc -n lasuite-demo-suite patch suite demo --type merge -p '{"spec":{"version":"2027.1.0-alpha.9"}}'
```

Take a trace before and after, as above.
