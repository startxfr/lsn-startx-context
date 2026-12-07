# ADR-0002: Upstream scope and `lsn-` fork model

- Status: accepted
- Date: 2026-12-07
- Deciders: STARTX La Suite numérique team
- Related: [rules R1, R2](../rules.md), [forks.tsv](../../forks.tsv), [lsn-fork skill](../../.claude/skills/lsn-fork/SKILL.md)

## Context and problem

STARTX must never commit to La Suite numérique repositories, yet needs to change
their code. The suite is no longer in one organisation: `suitenumerique/messages`
was transferred to `suiteterritoriale/messages`, and the existing fork
`startxfr/lsn-messages` already points there.

## Considered options

1. Upstream = `suitenumerique` only, Messages as an exception.
2. Upstream = `suitenumerique` and `suiteterritoriale`, same rules for both.
3. Open list of organisations decided case by case.

## Decision

Chosen option 2, with the list kept in one variable (`LSN_UPSTREAM_ORGS` in
`scripts/lib.sh`) so that adding an organisation is a one-line change backed by
an ADR.

- Any upstream repository we need to change is forked into `startxfr` as
  `lsn-<upstream repository name>` (`docs` → `lsn-docs`).
- Every fork is registered in `forks.tsv` (name, upstream, fork, default branch).
  This registry drives all the scripts.
- Forks are cloned with full history next to `lsn-startx-context`.
- Third-party projects (LiveKit, BlockNote…) are out of scope unless a new ADR
  says otherwise.

## Consequences

- Good: the same tools and guardrails cover Messages and future transfers;
  `lsn-fork.sh` follows GitHub redirects to the current owner.
- Bad: one more organisation to watch for new repositories.
- Initial forks: lsn-docs, lsn-meet, lsn-drive, lsn-people, lsn-conversations,
  lsn-messages.
