# ADR-0030: A pre-push guard for the protected refs of STARTX repositories

- Status: proposed
- Date: 2026-12-28
- Deciders: the user, lsn-main; design review by lsn-security (not done yet)
- Related: [ADR-0008](ADR-0008-devel-integration-branch.md), [ADR-0018](ADR-0018-secret-scanning-pre-commit-hook.md),
  [ADR-0019](ADR-0019-devel-single-working-branch.md), [ADR-0027](ADR-0027-ci-supply-chain-rules.md),
  [ADR-0029](ADR-0029-release-branches-for-patches-of-startx-repositories.md) (release branches for the patches of STARTX repositories,
  proposed; it names the residual that this ADR follows up), lsn-operator
  [ADR-0032](https://github.com/startxfr/lsn-operator/blob/v0.11.4/docs/adr/ADR-0032-patch-releases-from-a-release-branch.md)

## Context and problem

The workspace refuses a push to `main`, `devel`, `release/*` and the upstream organisations in two ways today: the scripts `lsn-*.sh` that
are the only authorised way to push, and the `PreToolUse` hook `scripts/hooks/guard-upstream.sh`, which reads the **text** of a Bash command
and refuses patterns that spell a push. The second layer does not hold. In the review of the `release/*` rules (lsn-operator ADR-0032, rounds
1 to 4) the text patterns were bypassed again and again: quoted words, options before the verb, a `cd`, a separator after the verb, several
commands on one line, `xargs`, `bash -c`, an alias, a variable that holds the branch. Masking the quoted text did not close it (21 bypasses of
the masking alone) and unmasking it refuses messages and `grep` patterns that only spell a push. A guard that reads text cannot be finished.

Git already gives the exact facts. A **pre-push hook** is called with the remote name and URL, and on its standard input one line per ref that
the push will update: `<local ref> <local sha> <remote ref> <remote sha>`. Globs, `--all`, `--mirror`, `--delete`, `--tags`, `:ref` and
`HEAD:ref` are already expanded to that one form, whatever the shell, the quoting or the options were. A pre-push hook already runs in every
workspace repository (`scripts/hooks/pre-push-scan.sh`, ADR-0018: the address and key scan, installed by `scripts/lsn-hooks.sh`); the linked
worktrees of a clone share its hooks folder.

## Considered options

1. Keep patterns on the text of the command in the `PreToolUse` hook, and fix each bypass as it is found.
2. A second stage of the pre-push hook that guards the **refs** that a push updates, with a variable that the `lsn-*` scripts set for their own
   push.
3. Only the rules of the server (rulesets, restricted creation of tags, immutable releases).

## Decision

Chosen option: (2), kept together with (3). Option (3) is the boundary and stays required; option (2) catches the mistake of a session before it
reaches the server; option (1) is reduced to what a pre-push hook cannot see.

### The guard stage

`scripts/hooks/pre-push-refs.sh` is installed by `scripts/lsn-hooks.sh` next to the address scan, in the hooks of every workspace repository,
and runs **before** the scan. For each line of the push it applies these rules, and one failure refuses the whole push (nothing moves):

1. **Remote.** The remote `upstream`, or a URL that names an upstream organisation (`suitenumerique`, `suiteterritoriale`, `gristlabs`), is
   refused for every ref. (The push URL of `upstream` is already disabled; this is a second layer.)
2. **Protected refs** are `refs/heads/release/*`, `refs/heads/main`, `refs/heads/master`, `refs/heads/devel` and every `refs/tags/*`. A feature
   branch is not protected and is not touched by this stage.
3. **Approval.** A protected ref may be updated only if `LSN_PUSH_APPROVED` lists it with the exact local sha (below).
4. **Deletion.** A deletion of a protected ref (local sha all zeros) is refused always; no variable allows it.
5. **`main`, `devel` and `release/*` are fast-forward only, always, with or without the variable** (the user's rule: never force-push or rewrite
   `main` or `devel`): the remote sha, when there is one, must be an ancestor of the local sha, read locally; a remote sha that is not known
   locally is refused. The server's `non_fast_forward` rule stays the boundary. The creation of a release branch at a commit of `origin/main`
   that holds the last tag of the line stays in `lsn-push.sh` (one place for that rule, not two).
6. **Tags.** The local object of a tag must be an annotated tag object whose signature verifies. A lightweight tag, an unsigned tag and a tag
   that already exists on the remote are refused: a published tag is never updated, as the release-tags-immutable rule of the server says too.
7. **Fail closed.** An unparsable line, a sha that is not 40 hex digits, an empty variable for a protected ref, or a command of the hook that
   fails, refuses the push. The message names the ref and the rule, never the value of the variable.

### LSN_PUSH_APPROVED

    LSN_PUSH_APPROVED="refs/heads/release/0.11=<40 hex> refs/tags/v0.11.4=<40 hex>"

A space-separated list of `<full ref>=<full sha>` pairs, set on the command line of **one** `git push` (never exported in a profile) by the
script that pushes: `lsn-push.sh` (`devel` of a STARTX repository, a release branch with `--approved <sha>`), `lsn-sync.sh`, `lsn-merge.sh`,
`lsn-promote.sh` and `lsn-devel.sh` for `main` and `devel`. A pair holds the ref and the sha, so the approval of one ref cannot cover another
ref of the same push. For a tag the sha is that of the **tag object**, which is what the pre-push hook sees for an annotated tag, and a commit
sha is refused. The future mode `lsn-push.sh <repo> --tag <name> --approved <commit>` creates the signed tag, then puts
`refs/tags/<name>=<tag object sha>` in the variable for that one push; it does not exist yet.

**It is not a secret.** A session can set the variable by itself. The guard catches a mistake, such as a bare `git push origin
release/0.11`; it is not a boundary against a session that wants to push. The boundary is the server (the ruleset on `release/*`, creation
of tags and release branches restricted, immutable releases) and the approval of the release environment by the user. Rule R3 of
`docs/rules.md` stays the rule: `release/*` is pushed only by `lsn-main`, through `lsn-push.sh --approved`, with the user's go.

### What the PreToolUse hook keeps

Only what a pre-push hook cannot see: `git push --no-verify` (also through an alias), `-c core.hooksPath=...`, `GIT_CONFIG_*`, a `git config`
of `core.hooksPath` and the edit of the hook files, and the `gh` rules that exist today. The text patterns on `main|master|devel` and on
`release/*` leave it, in two steps: both layers run for one release cycle, then the old patterns are removed in a separate commit.

## Limits (written down, not hidden)

- A session that sets the variable itself, or runs `git push --no-verify`, or `git -c core.hooksPath=/dev/null push`: the first is not
  stopped; the other two are stopped only by the text patterns of the `PreToolUse` hook, which can be bypassed again. The boundary is the server.
- A hook file that is not executable is skipped by git, with only a hint. `lsn-hooks.sh --check` must report it.
- Writes of refs that do not go through `git push`: `gh api` calls on `git/refs`, `gh release create --target` (it creates a tag on the server),
  `gh pr merge`, the web interface. Covered by the server rules and by immutable releases, not by the hook.
- A clone where `lsn-hooks.sh` was not run (a new clone, or a clone made elsewhere) has no guard stage.
- A push by a bare URL other than `origin` and `upstream`: the hook refuses upstream organisations, cannot know that another URL is the fork,
  and checks the protected refs on every remote.
- The rule "a release branch is created at a commit of `origin/main` that holds the last tag" lives only in `lsn-push.sh`: a push with the
  variable set by hand skips it. The `guard` job of the release workflow and the user's approval of the environment are the next layers.
- The content of a signed tag or of a commit is not read here; that is the work of the review and of the release workflow.

## How it is tested

`scripts/lsn-prepush-guard-test.sh`: real pushes against a throwaway bare origin and a throwaway clone with the hook installed; a case is
judged by the exit status of `git push` and by the state of every remote ref before and after, so a refused push that still moved a ref fails.
The cases cover each rule above, the forms that bypassed the text patterns (each is now only a push), a linked worktree, the upstream remote by
name and by URL, and the three limits above, which must stay true. `--self-check` proves with three stub hooks (no hook, a hook that allows
everything, a hook that refuses everything) that the harness tells a guard from no guard. Mutants of the hook run in a `git archive` copy, one
per rule, each of which must fail at least one case. The 91 checks of `lsn-push.sh --approved` (`lsn-release-branch-test.sh`) stay.

## Consequences

- Good: the guard no longer depends on how a command is written; the exact refs are known; the same code covers `release/*`, `main`, `devel`
  and tags, and replaces the patterns that were bypassed.
- Good: it is testable with real pushes, with no network.
- Bad: one more hook stage, an `LSN_PUSH_APPROVED` convention in five scripts and a `--tag` mode in `lsn-push.sh`.
- Bad: the limits above remain; the guard is a mistake catcher.
- Follow-up: the hook, the install in `lsn-hooks.sh`, the `--tag` mode and the export in the scripts, only after the design review of
  lsn-security; the reduction of the `PreToolUse` hook after one release cycle.
