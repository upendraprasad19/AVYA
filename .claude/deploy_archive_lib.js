'use strict';
// Payload-archive helpers for deploy_via_api.js.
//
// Root stays the script's OWN checkout (a feature worktree commits its archive on its
// own branch in the post-deploy close commit; the primary checkout is integration-only,
// CLAUDE.md §4.13, and must not receive deploy writes). What changed vs the old inline
// code is the NAME: `v<N>` was "files in the dir + 1", capped by the 3-file prune at 4,
// so it meant nothing. It is now the Supabase function version the deploy returned.
// The archive is written BEFORE the POST (a copy survives a failed network call), so it
// is first `vpending_<sha>_<pid>.json` and is renamed once the outcome is known:
//   2xx            -> v<version>_<sha>.json  (`vunknown_<sha>_<pid>.json` if no version)
//   thrown / 5xx   -> vunknown_<sha>_<pid>.json (the deploy MAY have landed: keep the copy)
//   definite 4xx   -> discarded (nothing deployed)
// NOTHING is swept or deleted behind the operator's back (three review rounds kept finding
// defects in a stale-pending sweep, so it was removed). A deploy process killed between the
// archive write and the POST leaves a visible untracked vpending_ file, which also blocks
// retiring the worktree until someone looks. vpending_ and vunknown_ files are never counted
// by the prune, and the file just finalized is never pruned (a rollback recreates the
// function at a LOW version while legacy v4_<sha> files from the old file-count naming still
// sit in the directory).
const fs = require('fs');
const path = require('path');

const KEEP = 3;
const VERSIONED = /^v(\d+)_.+\.json$/;
const PENDING = /^vpending_(.+)_(\d+)\.json$/;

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
  const p = path.join(dir, `vpending_${shortSha}_${pid}.json`);
  try {
    fs.writeFileSync(p, JSON.stringify(files, null, 2), 'utf-8');
  } catch (e) {
    try { fs.unlinkSync(p); } catch (e2) { /* nothing was written */ }
    throw e; // no truncated archive is left behind; the caller deploys unarchived and says so
  }
  return p;
}

// Only a status that proves the request was refused before anything deployed may discard
// the copy. 408/429-from-proxy/499/5xx and network errors are NOT proof.
const REJECTED = new Set([400, 401, 403, 404, 409, 413, 422, 429]);
function isDefiniteRejection(status) { return REJECTED.has(status); }

// The follow-up GET of the function is believed only when the function was updated by THIS
// deploy (a concurrent deploy between the POST and the GET would otherwise hand us its
// version). The Management API returns `version` and `updated_at` as epoch-ms numbers
// (read live, 2026-12-16).
function fallbackVersion(getText, deployStartedMs) {
  try {
    const j = JSON.parse(getText);
    if (typeof j.updated_at === 'number' && j.updated_at >= deployStartedMs - 5000) {
      return parseVersion(getText);
    }
  } catch (e) { /* not JSON */ }
  return null;
}

// Drop a pending copy.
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
  let finalPath = path.join(dir, known ? versionedName(version, m[1]) : `vunknown_${m[1]}_${m[2]}.json`);
  // Same version + sha is the same payload (overwrite is fine); an unknown outcome must never
  // overwrite an earlier unknown one (a reused pid with the same sha).
  if (!known && fs.existsSync(finalPath)) finalPath = finalPath.replace(/\.json$/, `_${Date.now()}.json`);
  fs.renameSync(pendingPath, finalPath);
  if (!known) return { finalPath, pruned: [] };
  // Newest = highest real version; mtime only breaks ties (a checkout or pull resets mtimes).
  // The rename has happened: from here on a prune problem must NOT make the caller think the
  // archive was not named. Each entry is tolerated on its own.
  const all = [];
  let names = [];
  try { names = fs.readdirSync(dir); } catch (e) { /* nothing to prune */ }
  for (const n of names) {
    if (!VERSIONED.test(n) || path.join(dir, n) === finalPath) continue;
    try { all.push({ p: path.join(dir, n), v: Number(VERSIONED.exec(n)[1]), m: fs.statSync(path.join(dir, n)).mtimeMs }); } catch (e) { /* vanished */ }
  }
  all.sort((a, b) => (b.v - a.v) || (b.m - a.m));
  const pruned = [];
  for (const stale of all.slice(KEEP - 1)) {
    try { fs.unlinkSync(stale.p); pruned.push(stale.p); } catch (e) { /* leave it */ }
  }
  return { finalPath, pruned };
}

// 2xx: name the archive by the version in the response; else ask `getText` (an injected
// async function returning the function's JSON text, or null; it may THROW) and believe the
// answer only for a function updated by this deploy. Whatever happens in the lookup, the
// archive ends as v<version>_ or vunknown_, never left as vpending_.
async function settleSuccess(pendingPath, responseText, getText, deployStartedMs) {
  let version = parseVersion(responseText);
  if (version == null) {
    try {
      const t = await getText();
      if (t != null) version = fallbackVersion(t, deployStartedMs);
    } catch (e) { /* version stays null */ }
  }
  return { version, ...finalize(pendingPath, version) };
}

// Non-2xx or a thrown request. Only a definite rejection discards; anything else may have
// deployed, so the copy is kept as vunknown_.
function settleFailure(pendingPath, status) {
  if (status != null && isDefiniteRejection(status)) {
    return { discarded: discard(pendingPath), finalPath: null };
  }
  return { discarded: false, finalPath: finalize(pendingPath, null).finalPath };
}

module.exports = { settleSuccess, settleFailure, KEEP, isDefiniteRejection, fallbackVersion, archiveDir, versionedName, parseVersion, writePending, discard, finalize };
