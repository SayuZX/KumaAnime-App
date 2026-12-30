'use strict';

const {DatabaseSync} = require('node:sqlite');
const {createHash} = require('node:crypto');
const {execFileSync} = require('node:child_process');
const {renameSync, rmSync, chmodSync} = require('node:fs');
const {join} = require('node:path');

// Only the existing billing OS identity can open the ledger. The independently
// running NChat worker sees receipts, never invoices or checkout credentials.
function projectRewards(source, directory) {
  const db = new DatabaseSync(source, {readOnly: true});
  const tmp = join(directory, 'rewards.next');
  const final = join(directory, 'rewards.sqlite');
  db.exec('PRAGMA query_only=ON; PRAGMA busy_timeout=3000');
  const revision = db.prepare('PRAGMA data_version');
  const lastReward = db.prepare('SELECT max(rowid) AS last FROM watch_rewards');
  const evidence = db.prepare("SELECT 1 FROM sqlite_schema WHERE type='table' AND name='watch_evidence'");
  const members = db.prepare('SELECT uid, data_json, updated_at FROM entitlements ORDER BY uid');
  // Two commits can share a millisecond; max(updated_at) also misses rollbacks.
  function grantRevision() {
    const digest = createHash('sha256');
    for (const row of members.iterate()) {
      digest.update(row.uid).update('\0').update(row.data_json).update('\0');
    }
    return digest.digest('hex');
  }
  let lastVersion, lastRow, lastGrant;
  function update() {
    const version = revision.get().data_version;
    if (lastVersion === version) return;
    db.exec('BEGIN');
    try {
      refresh(version);
    } finally { db.exec('ROLLBACK'); }
  }
  function refresh(version) {
    const high = lastReward.get().last;
    const grants = grantRevision();
    if (high === lastRow && grants === lastGrant) {
      lastVersion = version;
      return;
    }
    rmSync(tmp, {force: true});
    const copy = new DatabaseSync(tmp);
    try {
      const rows = db.prepare(evidence.get() ?
        `SELECT w.rowid, w.doc_id, w.uid, w.created_at, CASE WHEN e.kind IN ('anime','movie') THEN e.kind END AS kind
         FROM watch_rewards w LEFT JOIN watch_evidence e ON e.doc_id = w.doc_id ORDER BY w.rowid` :
        'SELECT rowid, doc_id, uid, created_at, NULL AS kind FROM watch_rewards ORDER BY rowid');
      copy.exec('PRAGMA journal_mode=MEMORY; BEGIN; CREATE TABLE watch_rewards (doc_id TEXT PRIMARY KEY, uid TEXT NOT NULL, created_at INTEGER NOT NULL, kind TEXT)');
      const insert = copy.prepare('INSERT INTO watch_rewards(rowid,doc_id,uid,created_at,kind) VALUES (?,?,?,?,?)');
      for (const row of rows.iterate()) insert.run(row.rowid, row.doc_id, row.uid, row.created_at, row.kind);
      copy.exec('CREATE TABLE memberships(uid TEXT PRIMARY KEY, grant_json TEXT NOT NULL, updated_at INTEGER NOT NULL)');
      const grant = copy.prepare('INSERT INTO memberships VALUES(?,?,?)');
      const period = value => value && ({tierId: value.tierId, tierName: value.tierName,
        activeUntil: value.activeUntil, lifetime: value.lifetime, subscriberRole: value.subscriberRole,
        badgeIds: value.badgeIds, featureIds: value.featureIds, watchQuotaLimit: value.watchQuotaLimit,
        entitlement: value.entitlement, sandbox: value.sandbox});
      for (const row of members.iterate()) {
        const value = JSON.parse(row.data_json);
        grant.run(row.uid, JSON.stringify({...period(value), next: period(value.next) ?? null}), row.updated_at);
      }
      copy.exec('COMMIT');
    } finally {
      copy.close();
    }
    chmodSync(tmp, 0o640);
    renameSync(tmp, final);
    lastRow = high;
    lastGrant = grants;
    lastVersion = version;
  }
  return {update, close: () => db.close()};
}

if (require.main === module) {
  const projection = projectRewards('/var/lib/nova-billing/billing.sqlite', '/run/nova-nchat-rewards');
  projection.update();
  if (process.env.NOTIFY_SOCKET) execFileSync('/usr/bin/systemd-notify', ['--ready']);
  const timer = setInterval(projection.update, 5000);
  const stop = () => { clearInterval(timer); projection.close(); };
  process.once('SIGTERM', stop);
  process.once('SIGINT', stop);
}
module.exports = {projectRewards};
