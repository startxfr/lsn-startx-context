# Retired test beds (the old lab of the SNO)

The files here are the record of the lab that proved the charts and the identity stack in December 2026, before the dev platform of [ADR-0021](../../../../docs/adr/ADR-0021-dev-environment-naming.md):
`lsn-docs-test`, `lsn-drive-test`, `lsn-messages-test`, `lsn-kc-test` (RHBK and the fake ProConnect upstream), `lsn-kc-pg`, and the platform namespace `lasuite-prod`. **The namespaces named in the
scripts are being removed**: nothing here is meant to be run again. The live equivalents are one folder up (`../keycloak`, `../allinone`; the per-app `../docs`, `../drive`, `../messages` were retired on 2026-12-10).

| Old folder (was `environments/openshift/...`) | Now | Live equivalent |
|---|---|---|
| `identity-test/` | `retired-test-beds/identity-test/` | `lasuite-dev/keycloak/` |
| `docs-test/` | `retired-test-beds/docs-test/` | `lasuite-dev/allinone/` (the per-app folder `docs/` is retired) |
| `drive-test/` | `retired-test-beds/drive-test/` | `lasuite-dev/allinone/` (the per-app folder `drive/` is retired) |
| `messages-test/` | `retired-test-beds/messages-test/` | `lasuite-dev/allinone/` (the per-app folder `messages/` is retired) |
