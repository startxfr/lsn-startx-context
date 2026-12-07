# ADR-0018: Secret scanning before every commit

- Status: accepted
- Date: 2026-12-07
- Deciders: STARTX La Suite numérique team
- Related: [rules R10](../rules.md#r10-keep-the-guardrails-on), [ADR-0004](ADR-0004-guardrails-and-manual-pull-requests.md),
  [ADR-0015](ADR-0015-startx-artifact-registry.md)

## Context and problem

The workspace now handles real credentials: Quay robot tokens (ADR-0015), soon AWS access for the
SNO lab and kubeconfigs. Commits are made by people and by Claude sessions, in our repositories and
in the forks, whose branches can end up in upstream pull requests. A leaked token in a pushed
commit stays in the history and must be rotated. Nothing checked commits for secrets.

## Considered options

1. A local git pre-commit hook in every workspace repository, using gitleaks, with a built-in
   fallback.
2. The `pre-commit` framework with a `.pre-commit-config.yaml` committed in each repository.
3. Scanning only in CI after the push.

## Decision

Chosen option 1. Option 2 adds a file to every fork, which would show up in upstream pull requests.
Option 3 detects the leak only once it is already public.

- **Where:** `.git/hooks/pre-commit` of every registered fork and STARTX repository. The hook is
  local, so it is never committed and never reaches upstream. `scripts/lsn-hooks.sh` (`make hooks`)
  installs it; `lsn-setup-workspace.sh` and `lsn-fork.sh` call it for every clone. A repository's
  own pre-commit hook is kept as `pre-commit.local` and runs first.
- **What:** `scripts/hooks/pre-commit-secrets.sh` scans the staged changes with **gitleaks**: its
  default rules plus [`.gitleaks.toml`](../../.gitleaks.toml), which adds the Quay robot token.
  Findings are printed with the secret redacted.
- **Fallback:** without gitleaks, built-in patterns (private keys, AWS, GitHub, Slack and Quay
  tokens) still block the commit, with a warning. If the scan itself cannot run, the commit is
  refused (fail closed).
- **False positives:** add the comment `gitleaks:allow` on the line, or the finding's fingerprint
  to `.gitleaksignore` at the repository root. lsn-main reviews both in the commit.
- **No bypass:** the Claude guard hook refuses `git commit --no-verify` / `-n`, setting
  `core.hooksPath`, and editing or removing `.git/hooks/pre-commit` by hand (rule R10).
- **History:** the full history of lsn-startx-context and lsn-operator was scanned once on
  2026-12-07. The forks are not scanned: their history is upstream's.

## Consequences

- Good: a secret is stopped before it exists in any commit, for people and for Claude sessions.
- Good: nothing changes in the forks' content, so upstream pull requests are unaffected.
- Bad: each workstation needs gitleaks for the full rule set. The fallback covers less.
- Bad: a git hook only protects clones set up with `lsn-hooks.sh`. A CI scan on push can be added
  with the release workflows (WP-0010).
- Follow-up: `make hooks CHECK=1` reports any clone where the hook is missing.
