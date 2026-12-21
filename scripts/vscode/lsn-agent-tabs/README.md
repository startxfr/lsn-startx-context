# LSN agent tabs (VSCodium extension, STARTX internal)

User rule of 2026-12-21: when the La Suite numérique workspace (the folder that holds `lsn-startx-context`) opens in VSCodium,
there must be one Claude Code tab per `lsn-*` agent, each with its own session (name, model, context). This extension checks
that and opens the missing tabs.

## What it does

- It activates only in a workspace that contains `lsn-startx-context/repos.tsv`, and only in a trusted workspace.
- It waits `lsnAgentTabs.delaySeconds` (10 s) after the start, so that VSCodium first restores the Claude Code tabs that were
  open (the Claude Code extension does that by itself).
- It reads the agent list from `agents.json` in this directory of the workspace (so a change of the list needs no reinstall),
  and compares it with the labels of the open Claude Code tabs (a tab shows the name of its session, set with `/rename`).
- For each missing agent, it finds the latest session file of the workspace whose last top-level `/rename` record carries
  that name and that file's own session id (`sessions.js`, which reads only that record, from the end of each file and
  over its last 8 MB at most) and reopens that session in a new tab, with the command `claude-vscode.editor.open` (session
  id as argument) or, if that fails, the documented URI `<scheme>://anthropic.claude-code/open?session=<id>`.
- If no Claude Code tab is there after the delay, it waits once more before deciding. A session written in the last
  `lsnAgentTabs.liveWindowMinutes` (10) is probably open elsewhere (a terminal, another window, Remote Control): the startup
  check does not open it, it offers it with an "Open anyway" button, so that one agent never runs twice.
- An agent with no named session gets an empty new tab, and a notification asks to name the session (`/rename <name>`), choose
  its model (`/model`) and have it read the register. No text of `agents.json` goes into a prompt: only the validated name
  (`lsn-…`) and a validated model name appear, in the notification.
- The settings are machine-scoped (a workspace `.vscode/settings.json` cannot change them).
- The command **LSN: Check the agent tabs** runs the same check by hand and asks before opening. The output channel
  **LSN agent tabs** lists the tab labels it saw and what it did.

## Limits

- The model of a tab cannot be set by an extension. A resumed session keeps its own model; `agents.json` records the
  expected model for the notification and for the register only.
- `claude-vscode.editor.open` taking a session id is how the Claude Code extension 2.1.353 calls it internally, not a
  documented API: the URI is the fallback.
- Fail safe: when Claude Code tabs are open but none carries an agent name (for example if a future version stops showing
  the session name), the startup check opens nothing and says so, instead of duplicating every session.
- A session that is still running elsewhere (another window, a terminal) makes Claude Code ask "Open here anyway".

## Install, update, remove

```sh
sh lsn-startx-context/scripts/vscode/lsn-agent-tabs/build-vsix.sh      # prints the path of the VSIX (outside the repository)
codium --install-extension ~/.local/state/lsn-agent-tabs/lsn-agent-tabs-0.2.0.vsix
codium --uninstall-extension startx.lsn-agent-tabs
```

Keep `agents.json` in step with the memory register `lsn-session-roles` when an agent is added, renamed or stopped.
