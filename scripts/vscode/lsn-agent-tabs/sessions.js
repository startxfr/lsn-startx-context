'use strict';
// Finds the latest Claude Code session of each agent name, from the session files of a workspace.
// Claude Code writes a "custom-title" record (the name given with /rename) into the session file, again and again,
// so the last one is near the end: each file is read from its end, by chunks, over its last TAIL bytes at most, until a
// top-level custom-title record of that same session is found. Only its name and session id are kept; nothing else
// of the file is returned or logged.
const fsp = require('fs').promises;
const fs = require('fs');
const path = require('path');
const os = require('os');

const MARK = Buffer.from('"type":"custom-title"');
const CHUNK = 1024 * 1024;
const TAIL = 8 * 1024 * 1024;
const ID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

// The directory where Claude Code keeps the session files of a workspace folder.
function projectDir(workspaceFolder, home = os.homedir()) {
  return path.join(home, '.claude', 'projects', workspaceFolder.replace(/[^A-Za-z0-9]/g, '-'));
}

// The parsed record of the line that holds the byte at `at`, or null.
function recordAt(buf, at) {
  const start = buf.lastIndexOf(0x0a, at) + 1;
  let end = buf.indexOf(0x0a, at);
  if (end < 0) end = buf.length;
  try { return { rec: JSON.parse(buf.subarray(start, end).toString('utf8')), start }; } catch { return { rec: null, start }; }
}

// The last top-level custom-title record of one session file whose sessionId is the file's own: {title, sessionId} or null.
async function lastTitle(file) {
  const own = path.basename(file, '.jsonl');
  if (!ID.test(own)) return null;
  let fh;
  try {
    fh = await fsp.open(file, fs.constants.O_RDONLY | (fs.constants.O_NOFOLLOW || 0));
    const size = (await fh.stat()).size;
    const floor = Math.max(0, size - TAIL);
    // Read the tail in chunks from the end; keep complete lines only (a chunk starts after its first newline,
    // unless it starts at the floor or at the start of the file).
    let end = size;
    let carry = Buffer.alloc(0);
    while (end > floor) {
      const start = Math.max(floor, end - CHUNK);
      const buf = Buffer.alloc(end - start);
      await fh.read(buf, 0, buf.length, start);
      let all = Buffer.concat([buf, carry]);
      let from = 0;
      if (start > floor) {
        const nl = all.indexOf(0x0a);
        if (nl < 0) { carry = all; end = start; continue; }
        from = nl + 1;
      }
      const lines = all.subarray(from);
      let at = lines.lastIndexOf(MARK);
      while (at >= 0) {
        const { rec, start: lineStart } = recordAt(lines, at);
        if (rec && rec.type === 'custom-title' && typeof rec.customTitle === 'string' && rec.sessionId === own) {
          return { title: rec.customTitle.trim(), sessionId: own };
        }
        at = lineStart > 0 ? lines.lastIndexOf(MARK, lineStart - 1) : -1;
      }
      carry = all.subarray(0, from);
      end = start;
    }
    return null;
  } catch {
    return null;
  } finally {
    if (fh) await fh.close();
  }
}

// For each wanted name, the session of the most recently written session file that carries that name.
// Returns a Map name -> {sessionId, mtime}. Files older than maxAgeDays are ignored.
async function latestSessions(dir, names, maxAgeDays = 45) {
  const found = new Map();
  let entries;
  try { entries = await fsp.readdir(dir, { withFileTypes: true }); } catch { return found; }
  const limit = Date.now() - maxAgeDays * 86400 * 1000;
  const files = [];
  for (const e of entries) {
    if (!e.isFile() || !e.name.endsWith('.jsonl') || !ID.test(e.name.slice(0, -6))) continue;
    const p = path.join(dir, e.name);
    try { const st = await fsp.lstat(p); if (st.isFile() && st.mtimeMs >= limit) files.push({ p, mtime: st.mtimeMs }); } catch { /* gone */ }
  }
  files.sort((a, b) => b.mtime - a.mtime);
  const wanted = new Set(names);
  for (const f of files) {
    if (found.size === wanted.size) break;
    const t = await lastTitle(f.p);
    if (t && wanted.has(t.title) && !found.has(t.title)) found.set(t.title, { sessionId: t.sessionId, mtime: f.mtime });
  }
  return found;
}

module.exports = { projectDir, lastTitle, latestSessions };
