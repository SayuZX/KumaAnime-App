'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {mkdtempSync, rmSync, statSync} = require('node:fs');
const {join} = require('node:path');
const {tmpdir} = require('node:os');
const {DatabaseSync} = require('node:sqlite');
const {projectRewards} = require('./reward-projection.cjs');

test('only committed reward receipts leave WAL; gaps and old readers survive refresh', t => {
  const dir = mkdtempSync(join(tmpdir(), 'nova-receipts-'));
  const source = join(dir, 'billing.sqlite');
  const destination = join(dir, 'rewards.sqlite');
  const billing = new DatabaseSync(source);
  billing.exec(`PRAGMA journal_mode=WAL;
    CREATE TABLE watch_rewards(doc_id TEXT PRIMARY KEY, uid TEXT NOT NULL, created_at INTEGER NOT NULL);
    CREATE TABLE payment_transactions(id TEXT PRIMARY KEY);
    CREATE TABLE entitlements(uid TEXT PRIMARY KEY, data_json TEXT NOT NULL, updated_at INTEGER NOT NULL);
    INSERT INTO entitlements VALUES ('member','{"tierId":"silver","lastTransactionId":"private","next":{"tierId":"gold","lastTransactionId":"private"}}',1);
    INSERT INTO watch_rewards(rowid, doc_id, uid, created_at) VALUES (7,'r1','member',120);`);
  const projection = projectRewards(source, dir);
  const readers = [];
  const open = () => {
    const reader = new DatabaseSync(destination, {readOnly: true});
    readers.push(reader);
    return reader;
  };
  t.after(() => {
    for (const reader of readers) reader.close();
    projection.close();
    billing.close();
    rmSync(dir, {recursive: true});
  });
  projection.update();
  const query = 'SELECT rowid,doc_id,uid,created_at FROM watch_rewards ORDER BY rowid';
  const first = open();
  assert.deepEqual(first.prepare(query).all(), billing.prepare(query).all());
  assert.deepEqual(first.prepare("SELECT name FROM sqlite_schema WHERE type='table'").all().map(r => r.name), ['watch_rewards', 'memberships']);
  const grants = reader => JSON.parse(reader.prepare('SELECT grant_json FROM memberships').get().grant_json);
  assert.deepEqual(grants(first), {tierId: 'silver', next: {tierId: 'gold'}});
  assert.equal(statSync(destination).mode & 0o777, 0o640);
  const original = statSync(destination).ino;
  billing.exec("INSERT INTO payment_transactions VALUES ('one'); BEGIN; INSERT INTO watch_rewards VALUES ('r2','member',124)");
  projection.update();
  assert.equal(statSync(destination).ino, original);
  assert.equal(open().prepare(query).all().length, 1);
  billing.exec('COMMIT');
  projection.update();
  assert.deepEqual(open().prepare(query).all(), billing.prepare(query).all());
  billing.exec(`UPDATE entitlements SET data_json='{"tierId":"gold"}',updated_at=2`);
  projection.update();
  assert.deepEqual(grants(open()), {tierId:'gold', next:null});
  billing.exec(`UPDATE entitlements SET data_json='{"tierId":null}', updated_at=2`);
  projection.update();
  assert.deepEqual(grants(open()), {tierId:null, next:null});
  assert.deepEqual(grants(first), {tierId:'silver', next:{tierId:'gold'}});
  assert.equal(first.prepare(query).all().length, 1);
});
