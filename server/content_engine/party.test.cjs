'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const {openStore} = require('../nova-store.cjs');
const {session} = require('../nova-access-common.cjs');
const {handleParty} = require('./party.cjs');

async function setup(t) {
  const dir = mkdtempSync(join(tmpdir(), 'nova-content-party-'));
  const db = openStore(join(dir, 'test.sqlite'));
  t.after(async () => {
    await db.terminate();
    rmSync(dir, {recursive: true, force: true});
  });
  for (const uid of ['host', 'guest', 'other']) {
    await db.doc(`users/${uid}`).set({uid, anonymous: false, role: 'member'});
    await db.doc(`entitlements/${uid}`).set({tierId: 'premium', lifetime: true});
  }
  await db.doc('chats/club').set({kind: 'group', participants: ['host', 'guest']});
  const run = (uid, action, data) => db.runTransaction(async tx => {
    const ctx = await session(db, tx, {uid, firebase: {sign_in_provider: 'password'}});
    const result = await handleParty(ctx, {action, ...data});
    await ctx.applyRates();
    return result;
  });
  const create = () => run('host', 'partyCreate', {roomId: 'club', contentId: 'commonsfilm:22', unitId: '1'});
  return {db, run, create};
}

test('a paused party propagates seeks exactly and a replacement retires the previous clock', async t => {
  const {run, create} = await setup(t);
  const invite = await create();
  await run('host', 'partyUpdate', {...invite, position: 58400, playing: false});
  const joined = await run('guest', 'partyState', invite);
  assert.equal(joined.position, 58400);
  assert.equal(joined.playing, false);
  assert.equal(joined.host, false);
  const next = await create();
  assert.deepEqual(await run('guest', 'partyState', invite), {ended: true});
  await run('host', 'partyUpdate', {...invite, ended: true});
  assert.equal((await run('guest', 'partyState', next)).position, 0);
  await run('host', 'partyUpdate', {...next, ended: true});
  assert.deepEqual(await run('guest', 'partyState', next), {ended: true});
});

test('a valid invitation cannot bypass Premium for the creator or the watcher', async t => {
  const {db, run, create} = await setup(t);
  const premium = {code: 'permission-denied', message: 'premium_required'};
  await db.doc('entitlements/host').delete();
  await assert.rejects(create(), premium);
  await db.doc('entitlements/host').set({tierId: 'premium', lifetime: true});
  const invite = await create();
  await db.doc('entitlements/guest').set({tierId: 'premium', activeUntil: Date.now() - 1});
  await assert.rejects(run('guest', 'partyState', invite), premium);
  await db.doc('entitlements/guest').set({tierId: 'premium', lifetime: true});
  await db.doc('entitlements/host').delete();
  await assert.rejects(run('guest', 'partyState', invite), premium);
  await assert.rejects(run('host', 'partyUpdate', {...invite, position: 20, playing: true}), premium);
});

test('legacy clocks cannot relay playback links or start in a personal call', async t => {
  const {db, run, create} = await setup(t);
  await assert.rejects(run('host', 'partyCreate', {roomId: 'club', contentId: 'commonsfilm:22',
    unitId: 'https://example.invalid/clip.mp4'}), {code: 'invalid-argument'});
  await db.doc('chats/club').update({kind: 'direct'});
  await assert.rejects(create(), {code: 'permission-denied'});
});
test('an expired heartbeat cannot be revived by a late host update', async t => {
  const {db, run, create} = await setup(t);
  const invite = await create();
  const ref = db.doc('content_parties/host');
  const snapshot = await ref.get();
  assert.ok(snapshot.get('expiresAt') > snapshot.get('updated'));
  await ref.update({expiresAt: Date.now() - 1});
  assert.deepEqual(await run('host', 'partyUpdate', {...invite, position: 1, playing: true}), {ended: true});
  assert.equal((await ref.get()).exists, false);
});
test('an invitation does not grant room membership or host control', async t => {
  const {db, run, create} = await setup(t);
  const invite = await create();
  const denied = {code: 'permission-denied'};
  await assert.rejects(run('other', 'partyState', invite), denied);
  await assert.rejects(run('guest', 'partyUpdate', {...invite, playing: true, position: 42}), denied);
  await db.doc('users/host/blocks/guest').set({blocked: true});
  await assert.rejects(run('guest', 'partyState', invite), denied);
  await db.doc('users/host/blocks/guest').delete();
  await db.doc('chats/club').update({participants: ['host']});
  await assert.rejects(run('guest', 'partyState', invite), denied);
});
