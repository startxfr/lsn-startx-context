'use strict';
// LSN agent tabs: when this workspace opens, check that every lsn-* agent of agents.json has a Claude Code tab, and open
// the missing ones (user rule of 2026-12-21). VSCodium restores the Claude Code tabs that were open by itself; this only
// fills the gaps. A missing agent is resumed from its latest named session (sessions.js), unless that session looks live
// elsewhere (written in the last minutes): then it is only offered. An agent with no session gets an empty new tab, and a
// notification with fixed text asks to name it and choose its model. No text of agents.json ever goes into a prompt.
const vscode = require('vscode');
const fs = require('fs');
const path = require('path');
const { projectDir, latestSessions } = require('./sessions');

const VIEW = 'claudeVSCodePanel';
const NAME = /^lsn-[a-z0-9-]{1,32}$/;
const MODEL = /^claude-[a-z0-9-]{1,40}$/;

function settings() { return vscode.workspace.getConfiguration('lsnAgentTabs'); }

function readAgents(folder, out) {
  const file = path.join(folder, 'lsn-startx-context', 'scripts', 'vscode', 'lsn-agent-tabs', 'agents.json');
  try {
    const data = JSON.parse(fs.readFileSync(file, 'utf8'));
    return (Array.isArray(data.agents) ? data.agents : []).filter((a) => a && typeof a.name === 'string' && NAME.test(a.name));
  } catch (e) {
    out.appendLine(`cannot read ${file}: ${e.message}`);
    return [];
  }
}

// The labels of the Claude Code tabs open in this window (a tab shows the name of its session).
function claudeTabLabels() {
  const labels = [];
  for (const group of vscode.window.tabGroups.all) {
    for (const tab of group.tabs) {
      const input = tab.input;
      if (input instanceof vscode.TabInputWebview && String(input.viewType).includes(VIEW)) labels.push(tab.label);
    }
  }
  return labels;
}

function norm(label) { return String(label).replace(/^[^A-Za-z0-9]+/, '').trim(); }

async function openSession(sessionId, out) {
  try {
    await vscode.commands.executeCommand('claude-vscode.editor.open', sessionId);
    return;
  } catch (e) {
    out.appendLine(`claude-vscode.editor.open failed (${e.message}); trying the documented URI`);
  }
  const uri = vscode.Uri.parse(`${vscode.env.uriScheme}://anthropic.claude-code/open?session=${encodeURIComponent(sessionId)}`);
  await vscode.env.openExternal(uri);
}

// An empty new session tab: no initial prompt, so that nothing of the agent list can reach a message.
async function openNew() {
  await vscode.commands.executeCommand('claude-vscode.editor.open');
}

function freshHint(agent) {
  const model = typeof agent.model === 'string' && MODEL.test(agent.model) ? ` ${agent.model}` : '';
  return `LSN agent tabs: new tab for ${agent.name}. In it: /rename ${agent.name}, then /model${model}, then ask it to read ` +
    'the memory register lsn-session-roles, its role file and lsn-coordination-state.';
}

function sleep(ms) { return new Promise((resolve) => setTimeout(resolve, ms)); }

async function check(out, reason, ask) {
  const folder = vscode.workspace.workspaceFolders && vscode.workspace.workspaceFolders[0] && vscode.workspace.workspaceFolders[0].uri.fsPath;
  if (!folder) return;
  const agents = readAgents(folder, out);
  if (agents.length === 0) return;
  const claude = vscode.extensions.getExtension('anthropic.claude-code');
  if (!claude) {
    vscode.window.showWarningMessage('LSN agent tabs: the Claude Code extension is not installed.');
    return;
  }
  if (!claude.isActive) await claude.activate();

  let labels = claudeTabLabels();
  if (labels.length === 0 && !ask) {
    // Nothing restored yet: wait once more before deciding, VSCodium may still be restoring the tabs.
    await sleep(delayMs());
    labels = claudeTabLabels();
  }
  out.appendLine(`[${new Date().toISOString()}] ${reason}: Claude Code tabs open: ${labels.map((l) => JSON.stringify(l)).join(', ') || 'none'}`);
  const names = new Set(labels.map(norm));
  const missing = agents.filter((a) => !names.has(a.name));
  if (missing.length === 0) {
    out.appendLine('every agent has its tab');
    if (ask) vscode.window.showInformationMessage('LSN agent tabs: every agent has its tab.');
    return;
  }
  // Fail safe: Claude Code tabs are open but none carries an agent name. The labels are probably not the session names
  // (a change of the Claude Code extension), and opening would duplicate every session: do nothing without asking.
  if (labels.length > 0 && missing.length === agents.length && !ask) {
    out.appendLine('Claude Code tabs are open but none carries an agent name: nothing opened (run "LSN: Check the agent tabs")');
    vscode.window.showWarningMessage('LSN agent tabs: no open Claude Code tab carries an agent name; nothing was opened. Run "LSN: Check the agent tabs" to open them.');
    return;
  }
  if (ask) {
    const pick = await vscode.window.showInformationMessage(
      `LSN agent tabs: missing ${missing.map((a) => a.name).join(', ')}. Open them?`, 'Open', 'Cancel');
    if (pick !== 'Open') return;
  }

  const dir = settings().get('projectDir') || projectDir(folder);
  const sessions = await latestSessions(dir, missing.map((a) => a.name), settings().get('maxAgeDays'));
  const liveMs = Math.max(0, Number(settings().get('liveWindowMinutes')) || 0) * 60 * 1000;
  const resumed = [];
  const fresh = [];
  const live = [];
  for (const agent of missing) {
    const s = sessions.get(agent.name);
    try {
      if (s && Date.now() - s.mtime < liveMs) {
        // Probably running elsewhere (a terminal, another window, Remote Control): two processes on one session would
        // make two live instances of the same agent. Offer it, never open it by itself.
        out.appendLine(`${agent.name}: session ${s.sessionId} written ${Math.round((Date.now() - s.mtime) / 60000)} min ago, probably live elsewhere: not opened`);
        live.push({ agent, s });
      } else if (s) {
        out.appendLine(`${agent.name}: resuming session ${s.sessionId}`);
        await openSession(s.sessionId, out);
        resumed.push(agent.name);
      } else {
        out.appendLine(`${agent.name}: no named session found, opening a new tab`);
        await openNew();
        fresh.push(agent);
      }
    } catch (e) {
      out.appendLine(`${agent.name}: could not open (${e.message})`);
    }
  }
  if (resumed.length) vscode.window.showInformationMessage(`LSN agent tabs: reopened ${resumed.join(', ')}.`);
  for (const agent of fresh) vscode.window.showWarningMessage(freshHint(agent));
  for (const { agent, s } of live) {
    vscode.window.showWarningMessage(
      `LSN agent tabs: ${agent.name} was active in the last minutes, probably open elsewhere; not opened.`, 'Open anyway')
      .then((pick) => { if (pick === 'Open anyway') openSession(s.sessionId, out).catch((e) => out.appendLine(`${agent.name}: ${e.message}`)); });
  }
}

function delayMs() { return Math.max(2, Math.min(120, Number(settings().get('delaySeconds')) || 10)) * 1000; }

function activate(context) {
  const out = vscode.window.createOutputChannel('LSN agent tabs');
  context.subscriptions.push(out);
  context.subscriptions.push(vscode.commands.registerCommand('lsnAgentTabs.check', () => check(out, 'manual check', true)));
  if (!settings().get('enabled')) return;
  // Leave VSCodium the time to restore the tabs that were open before the check.
  const timer = setTimeout(() => { check(out, 'startup check', false).catch((e) => out.appendLine(`check failed: ${e.message}`)); }, delayMs());
  context.subscriptions.push({ dispose: () => clearTimeout(timer) });
}

function deactivate() {}

module.exports = { activate, deactivate };
