'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {randomUUID} = require('node:crypto');
const {mkdtempSync, readFileSync, rmSync} = require('node:fs');
const {createRequire} = require('node:module');
const {resolve} = require('node:path');
const functions = createRequire(resolve(__dirname, '../functions/package.json'));
const project = process.env.GCLOUD_PROJECT;
const host = process.env.FIRESTORE_EMULATOR_HOST;
const authHost = process.env.FIREBASE_AUTH_EMULATOR_HOST;
const skip = project !== 'demo-nova-nchat' || !host || !authHost;

async function setup(t) {
  assert.match(host, /^127\.0\.0\.1:\d+$/);
  assert.match(authHost, /^127\.0\.0\.1:\d+$/);
  const {DatabaseSync} = require('node:sqlite');
  const {auth, db} = functions('./lib/src/core/firebase.js');
  const {sha256} = functions('./lib/src/core/hash.js');
  const {syncWatchRewards} = require('./watch-rewards.cjs');
  const signup = await fetch(`http://${authHost}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo`, {
    method: 'POST', headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({email: `${randomUUID()}@example.test`, password: randomUUID(), returnSecureToken: true}),
  });
  assert.equal(signup.status, 200);
  const {localId: uid, idToken} = await signup.json();
  const profile = db.doc(`users/${uid}`);
  const wallet = db.doc(`orb_wallets/${uid}`);
  const clan = db.collection('clans').doc();
  const member = clan.collection('members').doc(uid);
  const hall = clan.collection('guild').doc('hall');
  const world = clan.collection('world').doc('state');
  const checkpoint = db.doc('nchat_checkpoints/watch_rewards');
  const active = db.doc('world_seasons/active');
  const [before, season] = await db.getAll(checkpoint, active);
  const dir = mkdtempSync(resolve(__dirname, '.watch-rewards-'));
  const path = resolve(dir, 'rewards.sqlite');
  const sql = new DatabaseSync(path);
  const receipts = [];
  t.after(async () => {
    sql.close();
    rmSync(dir, {recursive: true});
    const cleanup = [db.recursiveDelete(wallet), profile.delete(), auth.deleteUser(uid),
      before.exists ? checkpoint.set(before.data()) : checkpoint.delete()];
    const current = (await clan.get()).get('seasonId');
    if (current) cleanup.push(db.doc(`world_seasons/${current}/clans/${clan.id}`).delete(),
      season.exists ? active.set(season.data()) : active.delete());
    const audits = await db.collection('audit_logs').where('subjectUid', '==', uid).get();
    await Promise.all([...cleanup, db.recursiveDelete(clan), ...receipts.map(ref => ref.delete()),
      ...audits.docs.map(doc => doc.ref.delete())]);
  });
  if (before.exists) await checkpoint.delete();
  sql.exec('CREATE TABLE watch_rewards(doc_id TEXT PRIMARY KEY, uid TEXT NOT NULL, created_at INTEGER NOT NULL)');
  const insert = sql.prepare('INSERT INTO watch_rewards(rowid,doc_id,uid,created_at) VALUES(?,?,?,?)');
  function complete(rowid, time = Date.now()) {
    const id = sha256(`${uid}:anime:${rowid}`);
    insert.run(rowid, id, uid, time);
    const receipt = db.doc(`watch_rewards/${id}`);
    receipts.push(receipt);
    return {receipt, entry: wallet.collection('ledger').doc(`watch_${id}`)};
  }
  return {db, profile, uid, idToken, wallet, clan, member, hall, world, checkpoint, path, complete, sql,
    sync: () => syncWatchRewards(path)};
}

test('cutover excludes history, concurrent workers settle once, restart respects the durable anchor', {skip}, async t => {
  const {db, profile, uid, idToken, wallet, clan, member, hall, world, checkpoint, path, complete, sync, sql} = await setup(t);
  const {Timestamp} = functions('firebase-admin/firestore');
  await Promise.all([
    profile.create({uid, role: 'member', xp: 95, level: 0, episodesWatched: 19, orbs: 72, clanId: clan.id}),
    wallet.create({uid, balance: 30, locked: 8, lifetimeEarned: 50, lifetimeRedeemed: 12}),
    clan.create({name: 'Kuma', tag: 'KMA', worldId: `clan:${clan.id}`, totalXp: 20, reputation: 145}),
    world.create({level: 1, treasury: 15}),
  ]);
  const legacy = complete(7);
  await sync();
  const baseline = await checkpoint.get();
  assert.equal(baseline.get('rowid'), 7);
  assert.equal((await legacy.receipt.get()).exists, false);
  assert.equal((await legacy.entry.get()).exists, false);
  assert.equal((await profile.get()).get('xp'), 95);
  for (const method of ['GET', 'PATCH']) {
    if (process.env.NOVA_DATABASE) {
      await functions('./lib/test/novaAccess.js').checkNovaAccess(idToken, 403, checkpoint.path,
        method === 'PATCH' ? {rowid: {integerValue: '0'}} : undefined);
      continue;
    }
    const response = await fetch(`http://${host}/v1/projects/${project}/databases/(default)/documents/${checkpoint.path}`, {
      method, headers: {Authorization: `Bearer ${idToken}`, 'Content-Type': 'application/json'},
      body: method === 'PATCH' ? JSON.stringify({fields: {rowid: {integerValue: '0'}}}) : undefined,
    });
    assert.equal(response.status, 403);
  }

  const cutover = baseline.get('activatedAtMs');
  const lateHistory = complete(9, cutover - 1);
  const prior = complete(10, cutover);
  await member.create({uid, role: 'member', joinedAt: Timestamp.fromMillis(cutover + 1), xp: 3, supplies: 1});
  await sync();
  assert.equal((await lateHistory.receipt.get()).exists, false);
  assert.equal((await prior.receipt.get()).get('uid'), uid);
  assert.equal((await profile.get()).get('level'), 1);
  assert.equal((await member.get()).get('supplies'), 1);
  assert.equal((await hall.get()).exists, false);

  const now = Date.now();
  const fresh = complete(17, now);
  const another = complete(18, now);
  const original = readFileSync(path);
  await Promise.all([sync(), sync()]);
  const settled = await checkpoint.get();
  assert.equal(settled.get('rowid'), 18);
  await sync();
  assert.ok((await checkpoint.get()).updateTime.isEqual(settled.updateTime));
  assert.deepEqual(readFileSync(path), original);
  for (const {entry, receipt} of [fresh, another]) {
    assert.equal((await entry.get()).get('amount'), 5);
    assert.equal((await receipt.get()).get('xpAwarded'), 5);
  }
  const user = (await profile.get()).data();
  assert.deepEqual([user.xp, user.level, user.episodesWatched, user.orbs], [110, 1, 22, 72]);
  const coins = (await wallet.get()).data();
  assert.deepEqual([coins.balance, coins.locked, coins.lifetimeEarned, coins.lifetimeRedeemed], [45, 8, 65, 12]);
  const player = (await member.get()).data();
  assert.deepEqual([player.xp, player.supplies], [13, 11]);
  const group = (await clan.get()).data();
  assert.deepEqual([group.totalXp, group.seasonXp, group.reputation], [30, 10, 150]);
  const guild = (await hall.get()).data();
  assert.deepEqual([guild.daily, guild.weekly, guild.dailyWins, guild.materials], [10, 10, 1, 5]);
  assert.deepEqual((await world.get()).data(), {level: 2, treasury: 15});
  assert.equal((await db.doc(`world_seasons/${group.seasonId}/clans/${clan.id}`).get()).get('score'), 10);

  sql.prepare('DELETE FROM watch_rewards WHERE rowid = ?').run(18);
  complete(19);
  await assert.rejects(sync(), /watch_projection_changed/);
  assert.ok((await checkpoint.get()).updateTime.isEqual(settled.updateTime));
  assert.equal((await wallet.get()).get('balance'), 45);
});

test('empty activation, conflict isolation and failed guild writes do not split the reward transaction', {skip}, async t => {
  const {db, profile, uid, wallet, clan, member, world, checkpoint, complete, sync} = await setup(t);
  await sync();
  assert.equal((await checkpoint.get()).get('rowid'), 0);
  const orphan = complete(1);
  await sync();
  assert.equal((await profile.get()).exists, false);
  assert.equal((await orphan.receipt.get()).exists, false);
  assert.equal((await wallet.get()).exists, false);

  const paid = complete(2);
  const recorded = complete(3);
  await Promise.all([
    profile.create({uid, clanId: clan.id, xp: 30}),
    wallet.create({uid, balance: 10}),
    paid.entry.create({kind: 'watch_reward', amount: 5}),
    recorded.receipt.create({uid, xpAwarded: 5, orbsAwarded: 5}),
    clan.create({name: 'Kuma', worldId: `clan:${clan.id}`, reputation: 145}),
    member.create({uid, role: 'member', joinedAt: Date.now() - 1000, xp: 0}),
  ]);
  await sync();
  assert.equal((await paid.receipt.get()).exists, false);
  assert.equal((await recorded.entry.get()).exists, false);
  assert.equal((await checkpoint.get()).get('rowid'), 3);
  const logs = await db.collection('audit_logs').where('subjectUid', '==', uid).get();
  assert.deepEqual(logs.docs.map(doc => doc.get('reasons')[0]).sort(),
    ['inconsistent_reward', 'inconsistent_reward', 'unverified_profile']);

  // This contribution crosses the World tier threshold. A missing state doc
  // makes the shared guild write fail, so neither money nor cursor may move.
  const pending = complete(4);
  await assert.rejects(sync());
  assert.equal((await checkpoint.get()).get('rowid'), 3);
  assert.equal((await pending.receipt.get()).exists, false);
  assert.equal((await pending.entry.get()).exists, false);
  assert.equal((await profile.get()).get('xp'), 30);
  assert.equal((await wallet.get()).get('balance'), 10);
  assert.equal((await member.get()).get('xp'), 0);
  await world.create({level: 1});
  await sync();
  assert.equal((await checkpoint.get()).get('rowid'), 4);
  assert.equal((await wallet.get()).get('balance'), 15);
  assert.equal((await profile.get()).get('xp'), 35);
  assert.equal((await member.get()).get('xp'), 5);
  assert.equal((await world.get()).get('level'), 2);
});

test.after(async () => {
  if (!skip) await functions('./lib/src/core/firebase.js').db.terminate();
});
