'use strict';
// Finds the latest Claude Code session of each agent name, from the session files of a workspace.
// Claude Code writes a "custom-title" record (the name given with /rename) into the session file, again and again,
// so the last one is near the end: each file is read from its end, by chunks, until one is found. Only the name
// and the session id of that record are kept; nothing else of the file is read into memory or returned.
const fs = require('fs');
const path = require('path');
const os = require('os');

const MARK = Buffer.from('"type":"custom-title"');
const CHUNK = 1024 * 1024;
const ID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

// The directory where Claude Code keeps the session files of a workspace folder.
function projectDir(workspaceFolder, home = os.homedir()) {
  return path.join(home, '.claude', 'projects', workspaceFolder.replace(/[^A-Za-z0-9]/g, '-'));
}

// The last custom-title record of one session file: {title, sessionId} or null.
function lastTitle(file) {
  let fd;
  try {
    fd = fs.openSync(file, fs.constants.O_RDONLY | (fs.constants.O_NOFOLLOW || 0));
    const size = fs.fstatSync(fd).size;
    let end = size;
    let carry = Buffer.alloc(0);
    while (end > 0) {
      const start = Math.max(0, end - CHUNK);
      const buf = Buffer.alloc(end - start);
      fs.readSync(fd, buf, 0, buf.length, start);
      const all = Buffer.concat([buf, carry]);
      const at = all.lastIndexOf(MARK);
      if (at >= 0) {
        const lineStart = all.lastIndexOf(0x0a, at) + 1;
        let lineEnd = all.indexOf(0x0a, at);
        if (lineStart === 0 && start > 0) { carry = all.subarray(0, Math.min(all.length, at + 4096)); end = start; continue; }
        if (lineEnd < 0) lineEnd = all.length;
        const rec = JSON.parse(all.subarray(lineStart, lineEnd).toString('utf8'));
        if (typeof rec.customTitle === 'string' && typeof rec.sessionId === 'string' && ID.test(rec.sessionId)) {
          return { title: rec.customTitle.trim(), sessionId: rec.sessionId };
        }
        return null;
      }
      carry = all.subarray(0, Math.min(all.length, MARK.length + 4096));
      end = start;
    }
    return null;
  } catch {
    return null;
  } finally {
    if (fd !== undefined) fs.closeSync(fd);
  }
}

// For each wanted name, the session id of the most recently written session file that carries that name.
// Returns a Map name -> {sessionId, mtime}. Files older than maxAgeDays are ignored.
function latestSessions(dir, names, maxAgeDays = 45) {
  const found = new Map();
  let entries;
  try { entries = fs.readdirSync(dir, { withFileTypes: true }); } catch { return found; }
  const limit = Date.now() - maxAgeDays * 86400 * 1000;
  const files = entries
    .filter((e) => e.isFile() && e.name.endsWith('.jsonl') && ID.test(e.name.slice(0, -6)))
    .map((e) => { const p = path.join(dir, e.name); return { p, mtime: fs.statSync(p).mtimeMs }; })
    .filter((f) => f.mtime >= limit)
    .sort((a, b) => b.mtime - a.mtime);
  const wanted = new Set(names);
  for (const f of files) {
    if (found.size === wanted.size) break;
    const t = lastTitle(f.p);
    if (t && wanted.has(t.title) && !found.has(t.title)) found.set(t.title, { sessionId: t.sessionId, mtime: f.mtime });
  }
  return found;
}

module.exports = { projectDir, lastTitle, latestSessions };
