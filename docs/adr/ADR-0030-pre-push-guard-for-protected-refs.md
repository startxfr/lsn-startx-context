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
It reads standard input **once** and holds it in memory (the sentinel discipline: `input="$(cat && printf x)"`, a failed read refuses the push, the
value must end in the sentinel before it is stripped, and a closed standard input is refused first, because the pipe of a command substitution would
take the closed descriptor 0). It then runs three stages, in this order: the guard `.git/hooks/lsn/pre-push-refs.sh`, the address and key id scan of
ADR-0018 (`pre-push-scan.sh`), then the repository's own `pre-push.local` (if any). **Amendment of D2:** the lsn stages run **before** `pre-push.local`,
and each stage gets the exact bytes, the trailing newline included, through its **own fresh pipe**, with the same arguments; there is no copy of the
input on disk and no file shared between the stages. In the first design `pre-push.local` ran first, found the shared copy through `/proc/self/fd/0`
and blanked it, and an unapproved push of `devel` landed (round 2 of the review). Now a `pre-push.local` that rewrites what it can reach cannot change
the verdict of the guard for that push; its own refusal still stops the push. The folder of the stages comes from `$0`, with no `dirname` and no `cd` (a
`CDPATH`, or a `dirname` earlier on `PATH`, cannot move it), and the hooks, the scanner and the pre-commit stub start with `#!/bin/bash -p`, so that `BASH_ENV`, `SHELLOPTS` and the functions of the
environment (`BASH_FUNC_git%%`) are ignored and a `bash` planted on `PATH` is not the interpreter of the chain (`/bin/bash` exists on Fedora, RHEL, Debian and
Ubuntu; a host without it refuses every push, and macOS has bash 3.2 there, which fails closed on `declare -A`). The dispatcher and each stage also remove `BASH_ENV` and `ENV` from
the environment, so that a script that a stage starts does not source them. The first stage that refuses stops the push, and a failure of the dispatcher itself (an unreadable
input, a missing stage) refuses it too (`set -eu`). The guard is `scripts/hooks/pre-push-refs.sh`. For each line of the push it applies these rules,
and one failure refuses the whole push, so nothing moves:

1. **Remote.** The remote named `upstream` (any case), or a URL one of whose tokens is an upstream organisation, is refused for every ref. The
   URL must be printable ASCII of at most 2048 bytes with no backslash, and is percent-decoded **once** (a `%` that is left, a `%` not followed by two hex digits, or a
   backslash or control byte that the decoding makes is refused: a URL that cannot be read with certainty is refused, never accepted), lowered, and
   cut at every character outside `a-z 0-9 . _ -` (a quote, a plus sign or `ext::` cannot hide a token), so https, `ssh://` (with a port or a user), scp-like `git@host:org/repo`,
   `git://`, `file://` and a local path are all read, with or without `.git`, with a user and a token in front of the host. The organisations are
   `suitenumerique`, `suiteterritoriale`, `gristlabs` and `numerique-gouv` (the name that GitHub redirects to `suitenumerique`: the repositories
   `numerique-gouv/impress`, `people`, `drive` and `meet` answer as `suitenumerique/docs`, `people`, `find` and `meet`; a hardening of rule R1), a list that `scripts/lsn-upstream-orgs-test.sh` keeps equal to `LSN_UPSTREAM_ORGS` of
   `lib.sh`. An owner or a repository that only contains the name (`suitenumerique-fork`, `gristlabs-notes`) is not an organisation. git hands the
   hook the URL **after** `url.<x>.insteadOf` and `pushInsteadOf`: observed on git 2.47.3, both are tested; see the limits for other versions.
2. **Protected refs** are `refs/heads/release/*`, `refs/heads/main`, `refs/heads/master`, `refs/heads/devel`, `refs/heads/stable` (the release branch that
   the user's global rules name; in any case, so `refs/heads/Devel` is refused too) and every `refs/tags/*`. A feature branch is not touched by this stage.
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
   object must be an annotated tag object that points **straight to a commit** (a tag of a tree or of another tag is refused), whose `tag <name>`
   header is **the name of the ref** (an old signed object cannot be replayed under a new name: `git tag v0.12.0 v0.12.0-rc.1` is refused), and whose
   signature is an **SSH** one. `git verify-tag` takes its verifier from the armour of the object, not from `gpg.format`, so an OpenPGP or X.509 tag
   would be checked against the GnuPG keyring and never against the signers file: there must be at least one `-----BEGIN ` line in the object and
   every one of them must be the SSH one (git verifies the last block, so this is safe; a tag message that holds such a line is refused). The check then runs `git verify-tag` with its inputs pinned: `gpg.format=ssh`, `gpg.ssh.allowedSignersFile` read from the git
   configuration files and required to be an **absolute** path to an existing, non-empty file (a relative path would resolve against the work tree,
   i.e. committed content), `gpg.ssh.program` an `ssh-keygen` that is **root-owned in a root-owned folder that nobody else can write** (`/usr/bin/ssh-keygen` first,
   then the other system folders and the one that `PATH` finds; a planted one first on an otherwise genuine `PATH` is not used, because `/usr/bin/stat` and `/usr/bin/readlink` are called by
   absolute path too; none at all, or a host whose `stat` and `readlink` are not the GNU ones at `/usr/bin`, refuses the tag), and the
   OpenPGP and X.509 programs set to `false`. Nothing of the configuration of the push is read: not `-c` or `--config-env` (`GIT_CONFIG_PARAMETERS`,
   `GIT_CONFIG_COUNT`), and not `GIT_CONFIG`, which makes `git config --get` read another file. `GIT_CONFIG_GLOBAL`, `GIT_CONFIG_SYSTEM`, `HOME` and `XDG_CONFIG_HOME` still choose
   the global and system files (one written limit, below). A failed check for any reason refuses the tag. The sha of the pair of a tag is that of the **tag object**, which is what git hands the
   hook for an annotated tag; a commit sha is refused.
7. **Fail closed** (D7). The script runs with `set -euo pipefail`; a closed standard input is refused first, all of stdin is read (a failed read, whose
   status is that of `cat`, refuses the push, also when the stage runs alone, and the sentinel must be there before it is stripped), and every line is
   parsed (40 hex digits for both shas, a full destination ref, four fields), before any decision; a command that fails inside a check refuses the push.
   The checks that end in a comparison after `|| true` compare the value and fail closed when it is empty. The messages name the ref and the rule,
   never the value of the variable, and the refusal for a missing approval names the scripts to use and says never to set the approval by hand.
8. **The objects are judged as they are sent.** `git push` packs the real objects, so the guard switches replace refs and grafts off
   (`GIT_NO_REPLACE_OBJECTS=1`, `GIT_GRAFT_FILE=/dev/null`) and refuses the push when the repository has a graft file (`info/grafts`) or the
   environment names another one; `git replace --graft` and `git replace <tag> <signed tag>` can no longer make a rewrite look like a fast-forward or an
   unsigned tag look signed. The commands of the guard run with `core.commitGraph=false`, and `lsn_is_ancestor` of `scripts/lib.sh` with `-c core.commitGraph=false`: git trusts a
   commit-graph file without a check of its content, and a file whose first parent of one commit was rewritten makes `git merge-base --is-ancestor`
   (and the fast-forward check of `git push` itself) say yes for a rewrite of `devel` or of a release branch, or for a commit that is not on `main`. The
   round 3 review reproduced it on git 2.47.3 (my first attempt, which forged the tip commit itself, did not: the commit under the tip has to be forged, with a
   commit date in the future for the rewritten commits); the cases M17 and M18, and the check of `--tag` in the scripts test, pin it with
   `scripts/lsn-prepush-forge-graph.py`. `advice.graftFileDeprecated=false` keeps git 2.47 from printing a hint on every command because of `GIT_GRAFT_FILE=/dev/null`.
   `LC_ALL=C` makes the lower-casing independent of the locale.

**Why the allowed signers file is the user's configuration and not a file of the repository.** A signers file committed in this repository could be
changed by any commit, and a commit is what a session writes: it would be a weaker trust input than the local configuration of the user, which only the
user's account can edit. So the hook reads the effective git configuration (`~/.gitconfig-lsn` in the user's setup) and commits no signers file. The
configuration is still a file that a session of the same account can write, so this is a mistake catcher too, not a boundary. The server does **not**
verify the signature of a tag: the rulesets require signed commits on `main`, `devel` and `release/*` only, and the rules on tags cover their
creation, update and deletion (restricted to the release path, with immutable releases); the release workflow checks what it checks.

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
without leading zeros, nothing else), a commit that is on `origin/main` or on `origin/release/X.Y` as the server has them, a tag that the server does
not have, and `gpg.format` `ssh` (it refuses before it signs). The whole script runs with no replace refs, no graft file and none of `-c`, `--config-env`, `GIT_CONFIG`, `GIT_CONFIG_PARAMETERS` and `GIT_CONFIG_COUNT` of the caller, set at its
top before any check (the ancestor checks of a release branch and of a tag included). It makes the signed annotated tag, or reuses a local one of an earlier run only when
its object is the annotated tag of that commit **made for that name**, runs the guard stage itself once on the tag object (one set of rules, not two:
SSH armour, name, signature against the signers file, pinned inputs, no replace ref), removes a tag that it has just made when the stage refuses
it, and pushes the tag object with its pair (`<tag object>:refs/tags/<name>`). The user's go for a release tag stays the caller's job. Every push of
the scripts passes `--no-follow-tags`, so that `push.followTags=true` cannot add a tag that has no pair.

**It is not a secret.** A session can set the variable by itself. The guard catches a mistake, such as a bare `git push origin release/0.11`; it is
not a boundary against a session that wants to push. The boundary is the server (the ruleset on `release/*`, creation of tags and release branches
restricted, immutable releases) and the approval of the release environment by the user. Rule R3 of `docs/rules.md` stays the rule: `release/*` is
pushed only by `lsn-main`, through `lsn-push.sh --approved`, with the user's go.

### Worktrees and the install

`scripts/lsn-hooks.sh` installs the dispatcher and the two stages next to the pre-commit hook of ADR-0018, **atomically**: every new file is first
written under a temporary name in its own folder (a failure there leaves the repository as it was), a foreign hook is copied to its `.local` name
while it stays in place, the stages are renamed over the old ones, and the two stubs last, so there is no moment with no pre-push hook.
`lsn-hooks.sh --check` reports a clone whose hooks are missing, stale (a `cmp` of the dispatcher and of every copy), or not executable (git skips a
hook that is not, with a hint only; every executable bit is pinned by a test), and finds what moves the hooks away from **every worktree**: it reads
`config.worktree` of the clone and of every folder of `<git-common-dir>/worktrees` straight from the clone (a worktree that was moved with `mv`, or
whose folder is gone, is still listed there and git still runs in it), lists the worktrees with `-z` (a path with a space or a newline is read
whole), compares the hooks folder that git would run in each with the one of the clone, and **reports, never skips**, a listed worktree that is
missing or moved, an unreadable configuration file, a failed listing, a folder that is not a git repository, and a clone whose `.git` is a file.
It also refuses to install into, or to check, a registered folder that is not the top of its own clone (a plain folder inside another repository would
be written into the hooks of the parent), reports a prunable entry whose old path holds another repository, reports an `include` or `includeIf` in a
repository configuration file (an `onbranch` condition can set the hooks path after the check) and an unreadable file, accepts a byte-identical
`pre-push.local` (an installation that stopped half way), and fails when the registry cannot be read. **It is a check at one moment**: a hooks path
that comes later from an include, a global `includeIf`, the environment or a command line is not seen. A hooks path set for one worktree disables the
guard there and no hook can see it; the check is what catches it.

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
- The allowed signers file is in the user's git configuration, which a session of the same account can edit (see above); the server does not verify
  the signature of a tag. A tag that is signed by an expired key still passes (the verify time is the date in the tag, which the signer sets), any
  principal of the file can sign, and the guard does not check that the commit of a tag is on `main` or on a release branch (`lsn-push.sh --tag` does).
- `--config-env=core.hooksPath=...`, `-c include.path=...`, `-c core.hooksPath=...`, `--no-verify` and every config layer (system, global, local,
  `include`, `includeIf`, `config.worktree`) skip the **whole** chain: the guard, the scan and `pre-push.local` alike. The text patterns of the
  `PreToolUse` hook and the install check are the layers for them.
- The inputs that the guard reads are files and a few variables that the same account owns: the system, global, local, `include`, `includeIf` (an
  `onbranch:` condition that sets `core.hooksPath` too) and `config.worktree` files, `GIT_CONFIG_GLOBAL` and `GIT_CONFIG_SYSTEM`, `HOME`,
  `XDG_CONFIG_HOME`, and `PATH`. `GIT_CONFIG_GLOBAL` or `GIT_CONFIG_SYSTEM` naming a file whose signers list a key makes a tag of that key pass, and `HOME` or
  `XDG_CONFIG_HOME` do the same: they are written limits, not refusals (both test harnesses export `GIT_CONFIG_GLOBAL`). The interpreter and `ssh-keygen`, `stat`
  and `readlink` are absolute, but `git`, `awk`, `cat`, `basename` and the `python3` of the scan come from the `PATH` of the caller: a caller that controls `PATH`
  controls the chain, as it controls `git` itself. The `-c` and `--config-env` settings of the push itself are not read.
- Pushes that do not run `pre-push`: `git send-pack` and a hand-driven remote helper (`devel` can be rewound or deleted that way); transport
  overrides (`--receive-pack`, `--exec`, `GIT_SSH_COMMAND`, `core.sshCommand`, an `ext::` URL); and several push URLs on one remote, for which the hook
  runs once per URL, so that the earlier URLs are pushed before a later one is refused.
- The `PreToolUse` matcher is `Bash` only: the `Write` and `Edit` tools on `.git/config`, `.git/hooks` and `~/.gitconfig*` are never examined.
- Every write of refs that does not go through `git push`: the GitHub API (`gh api` on `git/refs`, `gh repo sync`, `merge-upstream`, a `contents` PUT,
  a `refs` PATCH), `gh release create --target` (it creates a tag on the server), the merge of a pull request, and the web interface. The server
  rules and immutable releases are the boundary.
- GitHub redirects a renamed or transferred repository. The repositories of the map moved between `suitenumerique` and `suiteterritoriale`, both on
  the list, and the former name `numerique-gouv` is on it too (checked read-only on GitHub: four repositories redirect to `suitenumerique`; `lsn-fork.sh` takes the
  same list, so it accepts a repository of that owner and follows the redirect, which is intended; `forks.tsv` should still record the canonical `suitenumerique` name when both exist). Another former name that is not known is not seen.
- Legitimate pushes that this stage now refuses, on purpose (fail closed): a URL with a non-ASCII byte, a bare `%`, a backslash or `%0A`, or more
  than 2048 bytes; any push from a repository that has `info/grafts`; a tag whose message holds a `-----BEGIN ` line; a push from a host where
  `ssh-keygen` is not root-owned, or where `stat` and `readlink` are not the GNU ones at `/usr/bin`; a hook run with a closed standard input. A missing
  or empty `repos.tsv` is an error for `lsn-hooks.sh`, `lsn-sync.sh`, `lsn-devel.sh` and `lsn-status.sh`: the three STARTX repositories are never dropped in silence.
- A new clone, a mirror or a clone made elsewhere has no hook. The cure is `init.templateDir` in the user's git configuration, which is an action of
  the user (a script can be given); it is not part of this change.
- The rule "a release branch is created at a commit of `origin/main` that holds the last tag" lives only in `lsn-push.sh`: a push with the variable
  set by hand skips it. The `guard` job of the release workflow and the user's approval of the environment are the next layers.
- The content of a signed tag or of a commit is not read here; that is the work of the review and of the release workflow.
- Several checks are redundant by design, so that a mutant that removes one of them survives: a deletion of a protected ref is refused by its own
  rule and again by the "is a commit" and the ancestor checks; a line that cannot be read is refused by the four-field check, the sha check and the
  full-ref check; a tag of a tree or of another tag is refused by the peeled type and by the direct type; and the allowed signers file is required by
  the guard and again by `git verify-tag` itself, which fails without one. The tests kill the mutants that remove the layers of a deletion and of an
  unreadable line together (H13b, H25b); the signers file layer of `git` cannot be mutated from here.

- The scripts print the origin URL with its userinfo (`lib.sh`, pre-existing, outside this change): a v-next item.
- bash 5.1 is required (`${x,,}`, `printf -v`, arrays); git 2.47.3 and OpenSSH 8.7 are the versions that were tested.

## How it is tested

`scripts/lsn-prepush-guard-test.sh`: real pushes against a throwaway bare origin and a throwaway clone, judged by the exit status of `git push` and
by the state of every remote ref before and after, so a refused push that still moved a ref fails. 178 cases of three kinds: the stage installed
as the hook (the rules above, the forms that bypassed the text patterns, a linked worktree, dry runs, the signature, the armour, the name and the
object of a tag, replace refs and grafts, the `-c`, `--config-env` and `GIT_CONFIG` forms, a planted `ssh-keygen` with its `stat` and `readlink`, `BASH_ENV`, an exported
function `git`, a forged commit-graph), the stage run by hand
with a crafted URL or stdin (every URL form, the backslash, double-encoding and 2048-byte forms, junk lines, no `git`, no `cat`, no `ssh-keygen` on
the path, a closed stdin), and the real dispatcher with the real scan (a planted public address is still refused with the guard installed, the
three stages get the same stdin bytes, the last newline included, and the real arguments in the order guard, scan, `pre-push.local`, a refusing
stage stops the chain, a `pre-push.local` that truncates its stdin and rewrites the stage files cannot change the verdict, a `CDPATH`, a `dirname`
on `PATH`, `BASH_ENV` and a `bash` that exits 0 first on `PATH` change nothing). The setup is hermetic (no network, no SSH agent, `HOME` and the XDG folders replaced, a private GnuPG
home with a throwaway key), every setup step is checked and the status of the setup of each case is part of its verdict. `--self-check` proves with
three stub hooks (no hook, a hook that allows everything, a hook that refuses everything; the stubs start with `bash -p` like the real stages) that
the harness tells a guard from no guard (`make prepush-selfcheck`, about 8 minutes).
`scripts/lsn-prepush-scripts-test.sh` (129 checks) runs `lsn-push.sh`, `lsn-sync.sh`, `lsn-merge.sh`, `lsn-promote.sh`, `lsn-devel.sh` and `--tag` for
a STARTX repository and for a fork in a throwaway workspace with the hooks installed, through a `git` wrapper that logs the variable of each push and
flags any other git command that sees it; it also covers the tag names, a reused OpenPGP tag, an alias of another tag, a replaced tag, a replace graft
that puts a commit on `origin/main`, a forged commit-graph that does the same, `GIT_CONFIG`, `push.followTags=true` on a feature branch and on `devel`, every push with a pair or a force carrying
`--no-follow-tags`, no hint about the graft file, a registry that cannot be read or has no row (`forks.tsv`, `repos.tsv`, and the three scripts that read the list), and the masked userinfo.
`scripts/lsn-hooks-test.sh` (145 checks) covers the install, every executable bit, moved, reused and odd-path worktrees, the includes, an unreadable
file, a clone whose `.git` is a file, a folder inside another repository, a failed listing, an identical `.local`, and an installation that fails
half way; the release branch, preflight and guard tests run with the guard installed (the 91 checks of `lsn-push.sh --approved` stay).

Mutants run in a `git archive` copy (a script kept outside the repository, one exact replacement per mutant, or one per file for the mutants of several
files): 125 mutants of the guard, the dispatcher, the stages, `lsn-hooks.sh` and the scripts, about one per rule and per fix of the three reviews; 103 are
killed (the mutants of two or three files at once, such as `GIT_CONFIG` unset by neither the guard stage nor `lsn-push.sh`, and `BASH_ENV` reaching the scanner
with the dispatcher, the stage and the scanner all unprotected, kill what the single ones cannot). The 22 that survive alone are redundant layers by design,
each killed together with its twin, or equivalents, or without a test that shows them:
- twins: the deletion rule and the commit and ancestor checks (H13, H13b); the four-field check and the sha and full-ref checks (H25, H25b); the peeled
  and the direct type of a tag (H21a, H21b); the non-SSH armour rule and the OpenPGP and X.509 program pins (G01, G03, G03b); the first and the second
  backslash check of the URL (G04, G04b); the graft file check and the switch-off of the graft file (G10, G11, G10b); the unset of `GIT_CONFIG` in the
  guard and in `lsn-push.sh` (S18, and the two-file mutant that kills them together); `BASH_ENV` removed by the dispatcher, by the scan stage, by the
  secret scan stage, or ignored by the scanner (`-p`): each of B3a, B3b, B3c and B3d is covered by the others, and B3e and B3f remove all three layers of
  the push chain and of the commit chain and are killed; a missing `repos.tsv` or a registry of forks that cannot be read is also refused by the "no row"
  rule (B5a, S19), and B5ab and S19b remove both and are killed;
- refused anyway by `git` or by the rest of the code: a tag with no armour line (G02), a `%` with no hex digits whose result holds a backslash (G06), a
  missing `ssh-keygen` (G15, `git verify-tag` cannot run without one), the ownership test of `ssh-keygen` while `/usr/bin` is tried first (G23b), an
  unreadable configuration file that `git` fails on first (L15);
- equivalents or untestable: the tag pushed by name instead of by object (S14, the same object); a closed standard input in the dispatcher (D11: git
  never closes it, so no case can).
The signers file layer of `git` cannot be mutated from here.

## Consequences

- Good: the guard no longer depends on how a command is written; the exact refs are known; the same code covers `release/*`, `main`, `devel`
  and tags, and replaces the patterns that were bypassed.
- Good: it is testable with real pushes, with no network.
- Bad: one more hook stage, an `LSN_PUSH_APPROVED` convention in six scripts and a `--tag` mode in `lsn-push.sh`.
- Bad: the limits above remain; the guard is a mistake catcher.
- Follow-up: the install in the real repositories only after the review of lsn-security and the user's go (`scripts/lsn-hooks.sh`, then
  `--check`); the patch of the `PreToolUse` hook for the worktree and environment forms (proposed to `lsn-main`, who owns that file); the
  reduction of that hook after one release cycle.
