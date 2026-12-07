# ADR-0005: English everywhere, per-repository commit conventions

- Status: accepted
- Date: 2026-12-07
- Deciders: STARTX La Suite numérique team
- Related: [rules R8, R9](../rules.md)

## Context and problem

Upstream projects are written in English and enforce their own commit format
with gitlint. STARTX repositories need a convention too, and contributions must
be acceptable upstream without rewriting.

## Decision

- **Language**: English for every document, ADR, WP, code comment and commit, in
  all repositories (forks and STARTX projects).
- **In `lsn-*` forks**: the upstream convention, read from the fork's
  `CONTRIBUTING.md`. Today for docs, meet, drive, people, conversations, messages:
  `<gitmoji>(<scope>) <lowercase title>` (80 characters max, blank line, body),
  `git commit --signoff` (DCO) and signed commits (`-S`), CHANGELOG entry for
  non-trivial changes.
- **In STARTX repositories** (`lsn-startx-context`, `lsn-operator`):
  [Conventional Commits](https://www.conventionalcommits.org/) 1.0
  (`feat(scope): …`, `fix: …`, `docs: …`, `chore: …`).

## Consequences

- Good: feature branches can be proposed upstream as they are.
- Bad: two commit styles to know; `lsn-push.sh` warns when a fork commit title
  does not match the upstream pattern.
- Follow-up: each team member configures a signing key (`user.signingkey`).
