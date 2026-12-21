'use strict';
// LSN agent tabs: when this workspace opens, check that every lsn-* agent of agents.json has a Claude Code tab, and open
// the missing ones (user rule of 2026-12-21). VSCodium restores the Claude Code tabs that were open by itself; this only
// fills the gaps. A missing agent is resumed from its latest named session (sessions.js); an agent with no session
// gets a new tab with a first message to send, and a notification asks to name it and choose its model.
const vscode = require('vscode');
const fs = require('fs');
const path = require('path');
const { projectDir, latestSessions } = require('./sessions');

const VIEW = 'claudeVSCodePanel';
const NAME = /^[a-z0-9-]{1,40}$/;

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

async function openNew(agent) {
  const prompt = `You are the session ${agent.name} of the LSN workspace (${agent.role || 'see the register'}). ` +
    'Read the memory register lsn-session-roles, your role file and lsn-coordination-state, then tell lsn-main that you are back.';
  await vscode.commands.executeCommand('claude-vscode.editor.open', undefined, prompt);
}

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

  const labels = claudeTabLabels();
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
  const sessions = latestSessions(dir, missing.map((a) => a.name), settings().get('maxAgeDays'));
  const resumed = [];
  const fresh = [];
  for (const agent of missing) {
    const s = sessions.get(agent.name);
    try {
      if (s) {
        out.appendLine(`${agent.name}: resuming session ${s.sessionId}`);
        await openSession(s.sessionId, out);
        resumed.push(agent.name);
      } else {
        out.appendLine(`${agent.name}: no named session found, opening a new tab`);
        await openNew(agent);
        fresh.push(agent);
      }
    } catch (e) {
      out.appendLine(`${agent.name}: could not open (${e.message})`);
    }
  }
  if (resumed.length) vscode.window.showInformationMessage(`LSN agent tabs: reopened ${resumed.join(', ')}.`);
  for (const agent of fresh) {
    vscode.window.showWarningMessage(
      `LSN agent tabs: new tab for ${agent.name}. Send its first message, then name it (/rename ${agent.name}) and choose its model (/model ${agent.model || ''}).`);
  }
}

function activate(context) {
  const out = vscode.window.createOutputChannel('LSN agent tabs');
  context.subscriptions.push(out);
  context.subscriptions.push(vscode.commands.registerCommand('lsnAgentTabs.check', () => check(out, 'manual check', true)));
  if (!settings().get('enabled')) return;
  const delay = Math.max(2, Math.min(120, Number(settings().get('delaySeconds')) || 10));
  // Leave VSCodium the time to restore the tabs that were open before the check.
  const timer = setTimeout(() => { check(out, 'startup check', false).catch((e) => out.appendLine(`check failed: ${e.message}`)); }, delay * 1000);
  context.subscriptions.push({ dispose: () => clearTimeout(timer) });
}

function deactivate() {}

module.exports = { activate, deactivate };
