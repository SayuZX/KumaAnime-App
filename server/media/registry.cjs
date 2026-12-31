'use strict';

const {DatabaseSync} = require('node:sqlite');
const {lstatSync, mkdirSync, realpathSync} = require('node:fs');
const {isAbsolute, join, resolve} = require('node:path');
const {fail} = require('../nova-access-common.cjs');
const {busy} = require('./policy.cjs');

const schema = `
  CREATE TABLE IF NOT EXISTS devices (
    device TEXT PRIMARY KEY, uid TEXT NOT NULL, publicKey TEXT NOT NULL,
    proof TEXT NOT NULL, session INTEGER NOT NULL, seen INTEGER NOT NULL
  ) WITHOUT ROWID;
  CREATE INDEX IF NOT EXISTS account_devices ON devices(uid);
  CREATE TABLE IF NOT EXISTS backup_hints (uid TEXT PRIMARY KEY) WITHOUT ROWID;
  CREATE TABLE IF NOT EXISTS transfers (
    id TEXT PRIMARY KEY, sender TEXT NOT NULL, origin TEXT NOT NULL, senderKey TEXT NOT NULL,
    room TEXT NOT NULL, clientMessageId TEXT NOT NULL, messageId TEXT NOT NULL, type TEXT NOT NULL,
    size INTEGER NOT NULL, chunkSize INTEGER NOT NULL, digest TEXT NOT NULL, mediaQuality TEXT NOT NULL,
    mime TEXT NOT NULL, fingerprint TEXT NOT NULL, state TEXT NOT NULL, publishing INTEGER NOT NULL DEFAULT 0,
    published INTEGER NOT NULL DEFAULT 0, abandoned INTEGER NOT NULL DEFAULT 0,
    reserved INTEGER NOT NULL, stored INTEGER NOT NULL DEFAULT 0,
    next INTEGER NOT NULL DEFAULT 0, deadline INTEGER NOT NULL, created INTEGER NOT NULL, snapshot INTEGER NOT NULL,
    UNIQUE(sender, room, clientMessageId)
  );
  CREATE INDEX IF NOT EXISTS cleanup ON transfers(state, deadline);
  CREATE INDEX IF NOT EXISTS room_deliveries ON transfers(room,state);
  CREATE TABLE IF NOT EXISTS chunks (
    id TEXT NOT NULL REFERENCES transfers(id) ON DELETE CASCADE, idx INTEGER NOT NULL, hash TEXT NOT NULL,
    PRIMARY KEY(id,idx)
  ) WITHOUT ROWID;
  CREATE TABLE IF NOT EXISTS recipients (
    id TEXT NOT NULL REFERENCES transfers(id) ON DELETE CASCADE, uid TEXT NOT NULL,
    device TEXT NOT NULL, session INTEGER NOT NULL, box TEXT, receiptHash TEXT NOT NULL,
    acknowledged INTEGER NOT NULL DEFAULT 0, revoked INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY(id, device)
  ) WITHOUT ROWID;
  CREATE INDEX IF NOT EXISTS pending_device ON recipients(device, acknowledged);
  CREATE TABLE IF NOT EXISTS requests (
    id TEXT NOT NULL REFERENCES transfers(id) ON DELETE CASCADE, requester TEXT NOT NULL, at INTEGER NOT NULL,
    PRIMARY KEY(id, requester)
  );
  CREATE TABLE IF NOT EXISTS signals (
    seq INTEGER PRIMARY KEY AUTOINCREMENT, id TEXT NOT NULL REFERENCES transfers(id) ON DELETE CASCADE,
    device TEXT NOT NULL, payload TEXT NOT NULL, at INTEGER NOT NULL, UNIQUE(id,device,payload)
  );
`;

function directory(path) {
  mkdirSync(path, {recursive: true, mode: 0o700});
  const stat = lstatSync(path);
  if (!stat.isDirectory() || stat.uid !== process.getuid() || (stat.mode & 0o077)) throw new Error('invalid_media_owner');
}

function registry(config) {
  const {root} = config;
  if (!isAbsolute(root) || resolve(root) === '/' || resolve(root) !== root) throw new Error('invalid_media_root');
  directory(root);
  const base = realpathSync(root);
  if (base.startsWith(`${resolve(__dirname, '../..')}/`) || base === resolve(__dirname, '../..') ||
      /^\/(?:var\/www|usr\/share\/nginx|srv\/www)(?:\/|$)/.test(base)) throw new Error('invalid_media_root');
  const blobs = join(base, 'ciphertext');
  directory(blobs);
  // A second gateway must not start a competing orphan sweep while the first
  // still has live file descriptors. A process exit releases the SQLite lock.
  const owner = new DatabaseSync(join(base, 'writer.lock'));
  let sql;
  try {
    owner.exec('BEGIN EXCLUSIVE');
    sql = new DatabaseSync(join(base, 'media.sqlite'));
    sql.exec(`PRAGMA journal_mode=WAL; PRAGMA synchronous=FULL; PRAGMA foreign_keys=ON;
      PRAGMA cache_size=-2048; PRAGMA secure_delete=ON; ${schema}`);
    // Additive migration: existing device registrations and queued ciphertext
    // keep their original timestamp-only authorization until re-registration.
    for (const table of ['devices', 'recipients']) {
      if (!sql.prepare(`PRAGMA table_info(${table})`).all().some(column => column.name === 'sessionKey')) {
        sql.exec(`ALTER TABLE ${table} ADD COLUMN sessionKey TEXT`);
      }
    }
    if (!sql.prepare('PRAGMA table_info(transfers)').all().some(column => column.name === 'viewOnce')) {
      sql.exec('ALTER TABLE transfers ADD COLUMN viewOnce INTEGER NOT NULL DEFAULT 0');
    }
  } catch (error) {
    sql?.close();
    owner.close();
    throw error;
  }
  const cache = new Map();
  function statement(query) {
    if (!cache.has(query)) cache.set(query, sql.prepare(query));
    return cache.get(query);
  }
  function atomic(work) {
    sql.exec('BEGIN IMMEDIATE');
    try {
      const result = work();
      sql.exec('COMMIT');
      return result;
    } finally {
      if (sql.isTransaction) sql.exec('ROLLBACK');
    }
  }
  const find = id => statement('SELECT * FROM transfers WHERE id=?').get(id);
  const receiver = (id, device) => statement('SELECT * FROM recipients WHERE id=? AND device=?').get(id, device);
  const counts = id => statement('SELECT count(*) total, coalesce(sum(acknowledged),0) delivered FROM recipients WHERE id=? AND revoked=0').get(id);
  function transfer(id) {
    const item = find(id);
    if (!item) fail('not-found', 'media_expired');
    return item;
  }
  function touch(id) {
    statement("UPDATE transfers SET deadline=? WHERE id=? AND state IN ('uploading','direct')").run(Date.now() + config.idle, id);
  }
  function reserve(uid, bytes, freeBytes) {
    const {total, mine, remaining, outstanding} = statement(`SELECT coalesce(sum(reserved),0) total,
      coalesce(sum(CASE WHEN sender=? THEN reserved END),0) mine,
      coalesce(sum(reserved-stored),0) remaining, count(*) outstanding FROM transfers WHERE reserved>0`).get(uid);
    if (total + bytes > config.quota || mine + bytes > config.userQuota || outstanding >= 16384) busy('media_quota');
    if (freeBytes - remaining - bytes < config.reserve) busy('media_disk_pressure');
  }
  function insert(item, devices, freeBytes, restart) {
    atomic(() => {
      if (restart) statement(`DELETE FROM transfers WHERE id=? AND state='expired' AND published=0
        AND reserved=0 AND abandoned=1 AND fingerprint=?`).run(item.id, item.fingerprint);
      if (find(item.id) || statement('SELECT 1 FROM transfers WHERE sender=? AND room=? AND clientMessageId=?')
        .get(item.sender, item.room, item.clientMessageId)) fail('already-exists', 'media_conflict');
      const {active} = statement(`SELECT count(*) active FROM transfers WHERE sender=? AND state IN ('direct','uploading','ready')`).get(item.sender);
      if (active >= 32) busy('media_queue_full');
      const metadata = 16384 + devices.reduce((bytes, target) => bytes + target.box.length + 512, 0);
      if (freeBytes < config.reserve + metadata) busy('media_disk_pressure');
      if (item.reserved) reserve(item.sender, item.reserved, freeBytes - metadata);
      statement(`INSERT INTO transfers(id,sender,origin,senderKey,room,clientMessageId,messageId,type,size,chunkSize,
        digest,mediaQuality,mime,fingerprint,state,reserved,deadline,created,snapshot,viewOnce) VALUES
        ($id,$sender,$origin,$senderKey,$room,$clientMessageId,$messageId,$type,$size,$chunkSize,
        $digest,$mediaQuality,$mime,$fingerprint,$state,$reserved,$deadline,$created,$snapshot,$viewOnce)`).run(item);
      const add = statement(`INSERT INTO recipients(id,uid,device,box,receiptHash,session,sessionKey)
        SELECT ?,?,?,?,?,session,sessionKey FROM devices WHERE device=?`);
      for (const target of devices) add.run(item.id, target.uid, target.device, target.box, target.receiptHash, target.device);
    });
  }
  function finish(id, state) {
    statement(`UPDATE transfers SET state=?,publishing=0,
      abandoned=(state IN ('direct','uploading') AND ?='expired') WHERE id=?`).run(state, state, id);
    statement('UPDATE recipients SET box=NULL WHERE id=?').run(id);
    statement('DELETE FROM signals WHERE id=?').run(id);
  }
  function publish(id) {
    atomic(() => {
      statement("UPDATE transfers SET state='published',published=1,publishing=0 WHERE id=?").run(id);
      const {delivered, total} = counts(id);
      if (delivered === total) finish(id, 'delivered');
    });
  }
  function acknowledge(item, actor) {
    atomic(() => {
      if (item.viewOnce) {
        statement('UPDATE recipients SET acknowledged=1,box=NULL WHERE id=? AND uid=?').run(item.id, actor.uid);
      } else {
        statement('UPDATE recipients SET acknowledged=1 WHERE id=? AND device=?').run(item.id, actor.device);
      }
      if (item.state === 'direct') {
        statement("UPDATE transfers SET state='ready',deadline=? WHERE id=?").run(Date.now() + config.public.ttlSeconds * 1000, item.id);
        statement('DELETE FROM signals WHERE id=?').run(item.id);
      } else if (item.state === 'published') {
        const {delivered, total} = counts(item.id);
        if (delivered === total) finish(item.id, 'delivered');
      }
    });
  }
  function metrics() {
    const summary = statement('SELECT coalesce(sum(reserved),0) reservedBytes, coalesce(sum(stored),0) storedBytes FROM transfers').get();
    summary.transfers = Object.fromEntries(statement('SELECT state,count(*) n FROM transfers GROUP BY state').all().map(r => [r.state, r.n]));
    summary.pending = statement(`SELECT count(*) n FROM recipients r JOIN transfers t ON t.id=r.id
      WHERE r.acknowledged=0 AND r.revoked=0 AND t.state IN ('direct','published')`).get().n;
    return summary;
  }
  return {blobs, statement, atomic, find, transfer, receiver, counts, insert, reserve, publish, acknowledge, finish, touch, metrics,
    close() { sql.close(); owner.close(); }};
}

module.exports = {registry};
