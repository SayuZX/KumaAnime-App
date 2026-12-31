'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const {openStore} = require('./nova-store.cjs');
const {readData, commitData} = require('./nova-access.cjs');
const {Timestamp} = require('./nova-access-common.cjs');
const {expireCalls} = require('./direct-call-expiry.cjs');

const now = {$op: 'now'};
const sdp = (type, id) => ({type, sdp: `v=0\r\na=ice-ufrag:${id}\r\n`});
const claims = uid => ({uid, email: `${uid}@example.test`, firebase: {sign_in_provider: 'password'}});
const denied = operation => assert.rejects(operation, {code: 'permission-denied'});

async function setup(t) {
  const dir = mkdtempSync(join(tmpdir(), 'direct-signaling-'));
  const db = openStore(join(dir, 'test.sqlite'));
  t.after(async () => {
    await db.terminate();
    rmSync(dir, {recursive: true, force: true});
  });
  for (const uid of ['a', 'b', 'c']) {
    await db.doc(`users/${uid}`).set({uid, nickname: uid, role: 'member', anonymous: false});
  }
  for (const caller of ['a', 'c']) {
    await db.doc(`chats/${caller}_b`).set({kind: 'direct', participants: [caller, 'b']});
  }
  function write(uid, path, data, op = 'update') {
    return commitData(db, claims(uid), {writes: [{op, path, data}]});
  }
  function dial(uid, id, type = 'video') {
    return write(uid, `calls/${id}`, {callerId: uid, calleeId: 'b', chatId: `${uid}_b`,
      type, participants: [uid, 'b'], status: 'ringing', createdAt: now, offer: sdp('offer', 'first')}, 'set');
  }
  const answer = id => write('b', `calls/${id}`, {status: 'ongoing', answer: sdp('answer', 'first'), answeredAt: now});
  const get = async path => (await readData(db, claims('b'), {path})).docs[0].data;
  return {db, dial, answer, write, get};
}

test('video privacy independent of voice; concurrent accepts admit one session and busy calls remain in history', async t => {
  const {db, dial, answer, get, write} = await setup(t);
  await db.doc('users/b/nchatSettings/account').set({values: {videoCallPrivacy: 'nobody', callPrivacy: 'everyone'}});
  await denied(dial('a', 'video'));
  await dial('a', 'one', 'voice');
  await dial('c', 'two', 'voice');
  const results = await Promise.allSettled([answer('one'), answer('two')]);
  assert.equal(results.filter(result => result.status === 'fulfilled').length, 1);
  assert.equal(results.find(result => result.status === 'rejected').reason.code, 'already-exists');
  const free = results[0].status === 'fulfilled' ? 'c' : 'a';
  const remaining = free === 'c' ? 'two' : 'one';
  await write(free, `calls/${remaining}`, {status: 'cancelled', endedBy: free, endedAt: now});
  await dial(free, 'busy', 'voice');
  const busy = await get('calls/busy');
  assert.equal(busy.status, 'busy');
  assert.ok(busy.endedAt);
});

test('caller cancellation, receiver decline and duplicate terminal updates preserve the winning outcome', async t => {
  const {db, dial, answer, write, get} = await setup(t);
  await dial('a', 'cancel');
  const cancel = {status: 'cancelled', endedBy: 'a', endedAt: now};
  await denied(write('b', 'calls/cancel', cancel));
  await write('a', 'calls/cancel', cancel);
  const first = await get('calls/cancel');
  await denied(answer('cancel'));
  await denied(write('b', 'calls/cancel', {status: 'declined'}));
  await denied(write('a', 'calls/cancel', cancel));
  await expireCalls(db, Date.now() + 60000);
  assert.equal(first.status, 'cancelled');
  assert.equal(first.endedBy, 'a');
  assert.equal(first.answeredAt, undefined);
  assert.deepEqual(await get('calls/cancel'), first);
  await dial('a', 'decline');
  await denied(write('a', 'calls/decline', {status: 'declined'}));
  await write('b', 'calls/decline', {status: 'declined'});
  await denied(write('a', 'calls/decline', cancel));
  const declined = await get('calls/decline');
  assert.equal(declined.status, 'declined');
  assert.equal(declined.endedBy, 'b');
});

test('only a ringing recipient can acknowledge delivery, without answering or extending the deadline', async t => {
  const {db, dial, write, get, answer} = await setup(t);
  const path = 'calls/alert';
  await dial('a', 'alert');
  const created = (await get(path)).createdAt;
  await denied(write('a', path, {calleeSeen: now}));
  await denied(write('a', path, {callerSeen: now}));
  await denied(write('c', path, {calleeSeen: now}));
  await write('b', path, {calleeSeen: now});
  const row = await get(path);
  assert.ok(row.calleeSeen);
  assert.deepEqual(row.createdAt, created);
  assert.equal(row.status, 'ringing');
  assert.equal(row.answeredAt, undefined);
  await denied(write('b', path, {calleeSeen: now}));
  await answer('alert');
  assert.equal((await get(path)).calleeSeen, undefined);
  await write('b', path, {calleeSeen: now});
  await write('a', path, {status: 'ended', endedBy: 'a', endedAt: now});
  await denied(write('b', path, {calleeSeen: now}));
  await dial('a', 'expired');
  await db.doc('calls/expired').update({createdAt: Timestamp.fromMillis(Date.now() - 46000)});
  await denied(write('b', 'calls/expired', {calleeSeen: now}));
});

test('one of two receiver devices answers and stale decline cannot end the other device', async t => {
  const {dial, answer, get, write} = await setup(t);
  await dial('a', 'devices');
  const race = await Promise.allSettled([answer('devices'), answer('devices')]);
  assert.equal(race.filter(result => result.status === 'fulfilled').length, 1);
  const path = 'calls/devices';
  await write('b', path, {calleeCameraOn: false});
  await denied(write('b', path, {status: 'declined'}));
  await denied(write('a', path, {status: 'cancelled', endedBy: 'a', endedAt: now}));
  assert.equal((await get(path)).status, 'ongoing');
  assert.equal((await get(path)).calleeCameraOn, false);
  await write('a', path, {status: 'ended', endedBy: 'a', endedAt: now});
  await denied(write('b', path, {calleeCameraOn: true}));
  assert.equal((await get(path)).status, 'ended');
});

test('expired ring cannot answer, and restart revisions enforce offer/answer order and candidate generation', async t => {
  const {db, dial, write, answer, get} = await setup(t);
  await dial('a', 'stale');
  await db.doc('calls/stale').update({createdAt: Timestamp.fromMillis(Date.now() - 120000)});
  await denied(answer('stale'));
  const path = 'calls/current';
  await dial('a', 'current');
  await answer('current');
  const began = (await get(path)).answeredAt;
  await denied(write('a', path, {restartRequested: 1}));
  await write('b', path, {restartRequested: 1});
  const offer = {offerRevision: 1, offer: sdp('offer', 'restart')};
  await denied(write('b', path, offer));
  await write('a', path, offer);
  await denied(write('a', path, {...offer, offerRevision: 2}));
  const candidate = {candidate: 'candidate:1', sdpMid: '0', sdpMLineIndex: 0};
  const ice = `${path}/callerCandidates/ice`;
  await denied(write('a', ice, candidate, 'set'));
  await write('a', ice, {...candidate, revision: 1}, 'set');
  assert.equal((await get(ice)).revision, 1);
  await denied(write('b', path, {answerRevision: 2, answer: sdp('answer', 'wrong')}));
  await write('b', path, {answerRevision: 1, answer: sdp('answer', 'accepted')});
  await denied(write('b', path, {callerMuted: true}));
  await denied(write('b', path, {calleeSharing: true}));
  await db.doc('entitlements/b').set({tierId: 'premium', lifetime: true});
  await write('b', path, {calleeSharing: true});
  await write('a', path, {callerMuted: true});
  const latest = await get(path);
  assert.equal(latest.answerRevision, 1);
  assert.equal(latest.offerRevision, 1);
  assert.equal(latest.calleeSharing, true);
  await db.doc('entitlements/b').delete();
  await write('b', path, {calleeSharing: false});
  await denied(write('b', path, {calleeSharing: true}));
  assert.equal(latest.callerMuted, true);
  assert.deepEqual(latest.answeredAt, began);
  await write('a', path, {status: 'ended', endedBy: 'a', endedAt: now});
  await denied(write('b', path, {restartRequested: 2}));
  const ended = await get(path);
  assert.equal(ended.offer, undefined);
  assert.equal(ended.answer, undefined);
  assert.deepEqual(ended.answeredAt, began);
});

test('expiry preserves fresh media sessions and historical times; terminal cleanup is idempotent', async t => {
  const {db, dial, get, write} = await setup(t);
  const time = Date.now();
  await dial('a', 'abandoned');
  await write('a', 'calls/abandoned/callerCandidates/a', {candidate: 'ice', sdpMid: '0', sdpMLineIndex: 0}, 'set');
  const live = {callerId: 'c', calleeId: 'b', participants: ['c', 'b'], status: 'ongoing',
    type: 'voice', answeredAt: Timestamp.fromMillis(time - 240000), callerSeen: Timestamp.fromMillis(time + 50000)};
  await db.doc('calls/live').set(live);
  const old = Timestamp.fromMillis(time - 180000);
  await db.doc('calls/orphan').set({...live, callerSeen: old});
  await expireCalls(db, time + 60000);
  await expireCalls(db, time + 60000);
  const missed = await get('calls/abandoned');
  assert.equal(missed.status, 'missed');
  assert.equal(missed.offer, undefined);
  assert.equal((await db.doc('calls/abandoned/callerCandidates/a').get()).exists, false);
  assert.equal((await get('calls/live')).status, 'ongoing');
  const ended = await db.doc('calls/orphan').get();
  assert.equal(ended.get('status'), 'ended');
  assert.equal(ended.get('endedAt').toMillis(), old.toMillis());
});
