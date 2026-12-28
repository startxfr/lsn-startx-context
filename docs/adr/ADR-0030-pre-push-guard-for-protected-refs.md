# ADR-0030: A pre-push guard for the protected refs of STARTX repositories

- Status: proposed
- Date: 2026-12-28
- Deciders: the user, lsn-main; design OK of lsn-security on 2026-12-28 with the conditions D1 to D7 (D1 the approval match, D2 the chain, D3 the URL, D4 the tags, D5 the worktrees, D6 the scripts, D7 fail closed), checked again at the review of the code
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

### The chain and the guard stage

The hook `.git/hooks/pre-push` of every workspace repository is the file `scripts/hooks/pre-push-dispatch.sh`, installed by `scripts/lsn-hooks.sh`.
It reads standard input **once**, into a temporary file, and runs three stages with the same bytes on stdin and the same arguments, in this order:
the repository's own `pre-push.local` (if any), the guard `.git/hooks/lsn/pre-push-refs.sh`, then the address and key id scan of ADR-0018
(`pre-push-scan.sh`). The first stage that refuses stops the push, and a failure of the dispatcher itself (no temporary file, a missing stage)
refuses it too (`set -eu`). The guard is `scripts/hooks/pre-push-refs.sh`. For each line of the push it applies these rules, and one failure
refuses the whole push, so nothing moves:

1. **Remote.** The remote named `upstream` (any case), or a URL one of whose tokens is an upstream organisation, is refused for every ref. The
   URL is percent-decoded, lowered, and split on `/`, `:` and `@`, so https, `ssh://` (with a port or a user), scp-like `git@host:org/repo`,
   `git://`, `file://` and a local path are all read, with or without `.git`, with a user and a token in front of the host. The organisations are
   `suitenumerique`, `suiteterritoriale` and `gristlabs`, a list that `scripts/lsn-upstream-orgs-test.sh` keeps equal to `LSN_UPSTREAM_ORGS` of
   `lib.sh`. An owner or a repository that only contains the name (`suitenumerique-fork`, `gristlabs-notes`) is not an organisation. git hands the
   hook the URL **after** `url.<x>.insteadOf` and `pushInsteadOf`: observed on git 2.47.3, both are tested; see the limits for other versions.
2. **Protected refs** are `refs/heads/release/*`, `refs/heads/main`, `refs/heads/master`, `refs/heads/devel` (in any case, so `refs/heads/Devel` is
   refused too) and every `refs/tags/*`. A feature branch is not touched by this stage.
3. **Approval.** A protected ref may be updated only if `LSN_PUSH_APPROVED` lists the **remote ref** (the destination on the line that git sends, an
   exact string) with the exact local sha. The parse is strict: the whole variable must be `refs/(heads|tags)/<name>=<40 lower-case hex>` pairs,
   separated by single spaces (no leading or trailing space, no tab or newline, no `=` in a name), and two pairs for one ref are refused, even equal.
   A malformed variable refuses **the whole push**, also a push with no protected ref. A pair for a ref that this push does not carry is ignored (the
   scripts pass the pairs of what they push; a branch that is already up to date sends no line). A key by the local ref when the destination is another
   ref gives no approval.
4. **Deletion.** A deletion of a protected ref (local sha all zeros) is refused always; no variable allows it, not even a pair that holds the zero sha.
5. **`main`, `devel` and `release/*` are fast-forward only, always, with or without the variable** (the user's rule: never force-push or rewrite
   `main` or `devel`): the pushed object must be a commit, the remote sha, when there is one, must be a commit that this clone has, and an ancestor of
   the local sha. The server's `non_fast_forward` rule stays the boundary. The creation of a release branch at a commit of `origin/main` that holds the
   last tag of the line stays in `lsn-push.sh` (one place for that rule, not two).
6. **Tags.** A tag is created and never updated: a tag that the remote has is refused, as the server's release-tags-immutable rule says too. The local
   object must be an annotated tag object that points **straight to a commit** (a tag of a tree or of another tag is refused), and its SSH signature
   must verify with `git verify-tag` against the allowed signers file **of the git configuration**: `gpg.format` must be `ssh` and
   `gpg.ssh.allowedSignersFile` must name a file that exists and is not empty. A failed check for any reason (no file, an empty file, another format,
   a key that the file does not list) refuses the tag. The sha of the pair of a tag is that of the **tag object**, which is what git hands the hook for an
   annotated tag; a commit sha is refused.
7. **Fail closed** (D7). The script runs with `set -euo pipefail`; all of stdin is read, and every line parsed (40 hex digits for both shas, a full
   destination ref, four fields), before any decision; a command that fails inside a check refuses the push, and there is no `|| true` on a check.
   The messages name the ref and the rule, never the value of the variable.

**Why the allowed signers file is the user's configuration and not a file of the repository.** A signers file committed in this repository could be
changed by any commit, and a commit is what a session writes: it would be a weaker trust input than the local configuration of the user, which only the
user's account can edit. So the hook reads the effective git configuration (`~/.gitconfig-lsn` in the user's setup) and commits no signers file. The
configuration is still a file that a session of the same account can write, so this is a mistake catcher too, not a boundary: the server verifies the
signature of a tag as well, and the release workflow checks it.

### LSN_PUSH_APPROVED

    LSN_PUSH_APPROVED="refs/heads/release/0.11=<40 hex> refs/tags/v0.11.4=<40 hex>"

A space-separated list of `<full remote ref>=<full sha>` pairs, set on the command line of **one** `git push` (an assignment in front of that one
command, never `export`ed, never in a profile) by the script that pushes, and only for the ref and the commit that it was asked to push:

- `lsn-push.sh`: `devel` of a STARTX repository (the commit that it scanned and pushes), a release branch with `--approved <sha>` (the pair holds the
  approved hash, which was checked to be a commit of the branch, and is never re-read from `HEAD` or from the branch), and a tag with `--tag`;
- `lsn-sync.sh`, `lsn-merge.sh`, `lsn-promote.sh` and `lsn-devel.sh`: `main` and `devel`, each push with the pair of the branch it pushes
  (`lsn-merge.sh` of a fork pushes both and sets both pairs);
- `lsn-preflight.sh`: the dry run of `devel`, because git runs the pre-push hook for a dry run too; the same dry run by hand is refused.

`lsn-push.sh <repo> --tag <name> --approved <commit>` exists: for a STARTX repository without upstream, a name `vX.Y.Z` or `vX.Y.Z-rc.N` (numbers
without leading zeros), a commit that is on `origin/main` or on `origin/release/X.Y` as the server has them, a tag that the server does not have. It
makes the signed annotated tag, checks it with `git verify-tag`, removes it again if it does not verify, and pushes it with the pair of the tag
object. The user's go for a release tag stays the caller's job.

**It is not a secret.** A session can set the variable by itself. The guard catches a mistake, such as a bare `git push origin release/0.11`; it is
not a boundary against a session that wants to push. The boundary is the server (the ruleset on `release/*`, creation of tags and release branches
restricted, immutable releases) and the approval of the release environment by the user. Rule R3 of `docs/rules.md` stays the rule: `release/*` is
pushed only by `lsn-main`, through `lsn-push.sh --approved`, with the user's go.

### Worktrees and the install

`scripts/lsn-hooks.sh` installs the dispatcher and the two stages next to the pre-commit hook of ADR-0018. `lsn-hooks.sh --check` reports a clone
whose hooks are missing, stale (a `cmp` of the dispatcher and of every copy), or not executable (git skips a hook that is not, with a hint only), and
reads `core.hooksPath` **in every worktree** of the clone as git reads it for that worktree, with `extensions.worktreeConfig` and `config.worktree`,
and compares the hooks folder that git would run with the one of the clone. A hooks path set for one worktree disables the guard there and no hook can
see it; the check is what catches it.

### What the PreToolUse hook keeps

Only what a pre-push hook cannot see: `git push --no-verify` (also through an alias), `-c core.hooksPath=...`, `git config --worktree core.hooksPath`,
`GIT_CONFIG_KEY_n` and `GIT_CONFIG_PARAMETERS` that set it, the edit of `.git/config`, of `config.worktree` and of the hook files, and the `gh` rules
that exist today. The change of that hook for the worktree and the environment forms is a patch proposed to `lsn-main`, who owns the file (see the
follow-up). The text patterns on `main|master|devel` and on `release/*` leave it in two steps: both layers run for one release cycle, then the old
patterns are removed in a separate commit.

## Limits (written down, not hidden)

- A session that sets the variable itself, or runs `git push --no-verify`, or `git -c core.hooksPath=/dev/null push`: the first is not stopped; the
  other two are stopped only by the text patterns of the `PreToolUse` hook, which can be bypassed again. The boundary is the server.
- A per-worktree hooks path (`git config --worktree core.hooksPath`, case L04 of the tests): no hook sees it; `lsn-hooks.sh --check` and the
  `PreToolUse` patch are the two layers.
- A hook file that is not executable is skipped by git, with only a hint (case L03): `lsn-hooks.sh --check` reports it.
- The URL: git 2.47.3 hands the hook the URL **after** `insteadOf` and `pushInsteadOf` (tested). That was not read in the source of git and not checked
  on another version; the tests run on the git of this workstation. A push by a bare URL that is neither `origin` nor `upstream`: the hook refuses
  upstream organisations, cannot know that another URL is the fork, and checks the protected refs on every remote.
- The allowed signers file is in the user's git configuration, which a session of the same account can edit (see above); the signature is also
  verified by the server and by the release workflow.
- Writes of refs that do not go through `git push`: `gh api` calls on `git/refs`, `gh release create --target` (it creates a tag on the server),
  `gh pr merge`, the web interface. Covered by the server rules and by immutable releases, not by the hook.
- A clone where `lsn-hooks.sh` was not run (a new clone, or a clone made elsewhere) has no guard stage.
- The rule "a release branch is created at a commit of `origin/main` that holds the last tag" lives only in `lsn-push.sh`: a push with the variable
  set by hand skips it. The `guard` job of the release workflow and the user's approval of the environment are the next layers.
- The content of a signed tag or of a commit is not read here; that is the work of the review and of the release workflow.
- Several checks are redundant by design, so that a mutant that removes one of them survives: a deletion of a protected ref is refused by its own
  rule and again by the "is a commit" and the ancestor checks; a line that cannot be read is refused by the four-field check, the sha check and the
  full-ref check; a tag of a tree or of another tag is refused by the peeled type and by the direct type; and the allowed signers file is required by
  the guard and again by `git verify-tag` itself, which fails without one. The tests kill the mutants that remove the layers of a deletion and of an
  unreadable line together (H13b, H25b); the signers file layer of `git` cannot be mutated from here.

## How it is tested

`scripts/lsn-prepush-guard-test.sh`: real pushes against a throwaway bare origin and a throwaway clone, judged by the exit status of `git push` and
by the state of every remote ref before and after, so a refused push that still moved a ref fails. 130 cases of three kinds: the stage installed
as the hook (the rules above, the forms that bypassed the text patterns, a linked worktree, dry runs, the signature and the object of a tag), the
stage run by hand with a crafted URL or stdin (every URL form, junk lines, no `git` on the path), and the real dispatcher with the real scan
(a planted public address is still refused with the guard installed, the three stages get the same stdin bytes and arguments in the right order, a
refusing stage stops the chain, a missing stage or no temporary directory refuses). `--self-check` proves with three stub hooks (no hook, a hook
that allows everything, a hook that refuses everything) that the harness tells a guard from no guard (`make prepush-selfcheck`, about 8 minutes).
`scripts/lsn-prepush-scripts-test.sh` runs `lsn-push.sh`, `lsn-sync.sh`, `lsn-merge.sh`, `lsn-promote.sh`, `lsn-devel.sh` and `--tag` for a STARTX
repository and for a fork in a throwaway workspace with the hooks installed, through a `git` wrapper that logs the variable of each push and flags any
other git command that sees it; and the release branch, preflight and hooks tests run with the guard installed. Mutants run in a `git archive` copy (a script kept outside the repository; 45 mutants of the
guard, the dispatcher, `lsn-hooks.sh` and the scripts, about one per rule): 42 are killed, 40 of them alone and 2 with the redundant layers
below removed together; the 3 single mutants that survive alone are those layers. The 91 checks of `lsn-push.sh --approved` (`lsn-release-branch-test.sh`) stay.

## Consequences

- Good: the guard no longer depends on how a command is written; the exact refs are known; the same code covers `release/*`, `main`, `devel`
  and tags, and replaces the patterns that were bypassed.
- Good: it is testable with real pushes, with no network.
- Bad: one more hook stage, an `LSN_PUSH_APPROVED` convention in six scripts and a `--tag` mode in `lsn-push.sh`.
- Bad: the limits above remain; the guard is a mistake catcher.
- Follow-up: the install in the real repositories only after the review of lsn-security and the user's go (`scripts/lsn-hooks.sh`, then
  `--check`); the patch of the `PreToolUse` hook for the worktree and environment forms (proposed to `lsn-main`, who owns that file); the
  reduction of that hook after one release cycle.
