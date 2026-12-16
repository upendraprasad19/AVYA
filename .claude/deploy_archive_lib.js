'use strict';
// Payload-archive helpers for deploy_via_api.js.
//
// Root stays the script's OWN checkout (a feature worktree commits its archive on its
// own branch in the post-deploy close commit; the primary checkout is integration-only,
// CLAUDE.md §4.13, and must not receive deploy writes). What changed vs the old inline
// code is the NAME: `v<N>` was "files in the dir + 1", capped by the 3-file prune at 4,
// so it meant nothing. It is now the Supabase function version the deploy returned.
// The archive is written BEFORE the POST (a copy survives a failed network call), so it
// is first `vpending_<sha>_<pid>.json` and is renamed once the version is known. Only a
// DEFINITE rejection (HTTP 4xx) discards it: a thrown fetch or a 5xx may still have
// deployed, so that copy is kept. A later archive of the same function sweeps pending
// files older than PENDING_STALE_MS whose writer process is gone. A deploy that
// succeeded but whose version could not be learned becomes `vunknown_<sha>.json`.
// Pending and unknown files are never counted by the prune; the file just finalized is
// never pruned (a rollback recreates the function at a LOW version while legacy v4 files
// from the old file-count naming still sit in the directory).
const fs = require('fs');
const path = require('path');

const KEEP = 3;
const PENDING_STALE_MS = 60 * 60 * 1000;
const VERSIONED = /^v(\d+)_.+\.json$/;
const PENDING = /^vpending_(.+)_(\d+)\.json$/;

function pidAlive(pid) {
  try { process.kill(pid, 0); return true; } catch (e) { return e.code === 'EPERM'; }
}

function archiveDir(checkoutRoot, fnName) {
  return path.join(checkoutRoot, 'backups', 'edge_function_payloads', fnName);
}

function versionedName(version, shortSha) {
  return `v${version}_${shortSha}.json`;
}

// Deploy responses are JSON with a numeric `version`; anything else -> null.
function parseVersion(text) {
  try {
    const j = JSON.parse(text);
    const v = Array.isArray(j) ? (j[0] && j[0].version) : j && j.version;
    return Number.isInteger(v) && v > 0 ? v : null;
  } catch (e) { return null; }
}

function writePending(checkoutRoot, fnName, files, shortSha, pid = process.pid) {
  const dir = archiveDir(checkoutRoot, fnName);
  fs.mkdirSync(dir, { recursive: true });
  const now = Date.now();
  for (const n of fs.readdirSync(dir)) {
    if (!PENDING.test(n)) continue;
    const p = path.join(dir, n);
    try {
      const pid = Number(PENDING.exec(n)[2]);
      if (now - fs.statSync(p).mtimeMs > PENDING_STALE_MS && !pidAlive(pid)) {
        fs.unlinkSync(p);
        console.warn(`[deploy] swept stale pending archive ${n}`);
      }
    } catch (e) { /* raced with another deploy: leave it */ }
  }
  const p = path.join(dir, `vpending_${shortSha}_${pid}.json`);
  fs.writeFileSync(p, JSON.stringify(files, null, 2), 'utf-8');
  return p;
}

// A failed deploy is not a version: drop its pending copy.
function discard(pendingPath) {
  try { fs.unlinkSync(pendingPath); return true; } catch (e) { return false; }
}

// Rename a pending archive to its version name (`vunknown_` when the version could not
// be learned), then prune. Returns { finalPath, pruned }.
function finalize(pendingPath, version) {
  const m = PENDING.exec(path.basename(pendingPath));
  if (!m) throw new Error(`not a pending archive: ${pendingPath}`);
  if (!fs.existsSync(pendingPath)) throw new Error(`pending archive vanished: ${pendingPath}`);
  const dir = path.dirname(pendingPath);
  const known = Number.isInteger(version) && version > 0;
  const finalPath = path.join(dir, known ? versionedName(version, m[1]) : `vunknown_${m[1]}.json`);
  fs.renameSync(pendingPath, finalPath);
  if (!known) return { finalPath, pruned: [] };
  // Newest = highest real version; mtime only breaks ties (a checkout or pull resets mtimes).
  const all = fs.readdirSync(dir)
    .filter((n) => VERSIONED.test(n) && path.join(dir, n) !== finalPath)
    .map((n) => ({ p: path.join(dir, n), v: Number(VERSIONED.exec(n)[1]), m: fs.statSync(path.join(dir, n)).mtimeMs }))
    .sort((a, b) => (b.v - a.v) || (b.m - a.m));
  const pruned = [];
  for (const stale of all.slice(KEEP - 1)) { fs.unlinkSync(stale.p); pruned.push(stale.p); }
  return { finalPath, pruned };
}

module.exports = { KEEP, pidAlive, PENDING_STALE_MS, archiveDir, versionedName, parseVersion, writePending, discard, finalize };
