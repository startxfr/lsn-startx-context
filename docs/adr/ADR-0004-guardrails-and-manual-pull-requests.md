# ADR-0004: Guardrails against upstream writes, manual pull requests

- Status: accepted
- Date: 2026-12-07
- Deciders: STARTX La Suite numérique team
- Related: [rules R1, R5, R10](../rules.md), [guard hook](../../scripts/hooks/guard-upstream.sh)

## Context and problem

Rule R1 (never write to upstream) must hold even when a person or a Claude
session makes a mistake. Opening pull requests is an outward-facing action we
want to keep under human control for now.

## Considered options

1. Documentation only.
2. Disable the push URL of every `upstream` remote.
3. Claude Code `PreToolUse` hook on Bash commands.
4. Git `pre-push` hook in each fork.

## Decision

Options 2 and 3.

- Every fork's `upstream` remote gets the push URL `DISABLED-no-push-to-upstream`
  (set by every `lsn-*` script and by `lsn-setup-workspace.sh`): `git push upstream`
  fails at the git level, for people and for Claude.
- The guard hook, installed in the workspace `.claude/settings.json` by
  `lsn-setup-workspace.sh`, refuses: pushes to `upstream` or to an upstream URL;
  pushes of a fork's `main`/`master` outside `lsn-sync.sh` (a fork is a repository
  with an `upstream` remote); commits while a fork's `main`
  is checked out; `gh pr create|merge|review|comment|edit|close|reopen|ready`;
  GitHub write actions (`gh issue/release/repo … create|edit|…`, `gh api -X POST|PUT|PATCH|DELETE`)
  on upstream organisations.
- Pull requests are created by a person from the compare URL printed by
  `lsn-push.sh`.

Option 4 was left out: it needs per-clone installation and duplicates option 2.

## Consequences

- Good: two independent layers; the git-level one also protects work done
  without Claude.
- Bad: the hook matches command text, so it is a safety net, not a sandbox.
  It can be revisited when PR creation is automated (new ADR).
