'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {once} = require('node:events');
const {createServer} = require('node:http');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const directory = mkdtempSync(join(tmpdir(), 'nova-locations-'));
process.env.NOVA_DATABASE = join(directory, 'test.sqlite');
process.env.GCLOUD_PROJECT = 'demo-nova-nchat';
process.env.FIRESTORE_EMULATOR_HOST = '127.0.0.1:1';
process.env.NODE_ENV = 'test';
const {db} = require('../functions/lib/src/core/firebase.js');
const {nchatMessage} = require('../functions/lib/src/nchat/messages.js');
const {createLocations} = require('./nchat-location.cjs');
const {readData, commitData} = require('./nova-access.cjs');
const {mountLive} = require('./nova-live.cjs');
const {FieldValue} = require('./nova-access-common.cjs');
const token = uid => ({uid, firebase: {sign_in_provider: 'password'}, auth_time: 1234, sessionKey: `key-${uid}`,
  exp: Math.floor(Date.now() / 1000) + 120});
const denied = promise => assert.rejects(promise, {code: 'permission-denied'});
const fix = {lat: -6.22453, lng: 106.8095, accuracy: 12};
const moved = {lat: -6.22412, lng: 106.807, accuracy: 15};

test.before(async () => {
  for (const uid of ['anna', 'bob', 'cy', 'late']) await db.doc(`users/${uid}`).set({uid, role: 'member'});
});
test.after(async () => { await db.terminate(); rmSync(directory, {recursive: true}); });

async function fixture(room, direct = false) {
  let now = Date.now();
  const service = createLocations(db, () => now);
  const recipients = direct ? ['bob'] : ['bob', 'cy'];
  const chat = db.doc(`chats/${room}`);
  await chat.set({kind: direct ? 'direct' : 'group', participants: ['anna', ...recipients]});
  const id = room.padEnd(20, 'a');
  const path = `nchat_locations/${id}`;
  const run = (uid, action, data = {}, claims = token(uid)) => service.run({auth: {uid, token: claims}, data: {owner:uid, action, id, ...data}});
  const start = data => run('anna', 'start', {room, recipients, minutes: 15, point: fix, ...data});
  const read = async uid => (await readData(db, token(uid), {path})).docs[0]?.data;
  return {chat, path, run, start, read, expire: service.expire, advance: ms => { now += ms; }};
}

test('live pins never enter message history, forwards, generic writes, or late joiners’ views', async () => {
  const {start, path, read, chat, run, advance} = await fixture('members');
  await assert.rejects(start({recipients: ['cy']}), /recipients_changed/);
  for (const minutes of [0, 481, 1.2]) await assert.rejects(start({minutes}), /invalid_data/);
  for (const point of [{...fix, lat: 91}, {...fix, lng: 'x'}, {...fix, accuracy: -1}]) await assert.rejects(start({point}), /invalid_data/);
  const sent = await start();
  assert.deepEqual(await start(), sent);
  const message = chat.collection('messages').doc(sent.messageId);
  assert.equal((await chat.get()).get('unread.bob'), 1);
  assert.equal((await message.get()).get('location.lat'), undefined);
  assert.equal((await message.get()).get('noForward'), true);
  assert.equal(JSON.stringify((await chat.get()).data()).includes(String(fix.lat)), false);
  await denied(nchatMessage.run({auth:{uid:'anna', token: token('anna')}, data:{action:'send', owner:'anna', id: chat.id,
    clientMessageId:'forward', forward:{conversationId:chat.id, messageId:sent.messageId}}}));
  await denied(readData(db, token('bob'), {path: 'nchat_locations'}));
  await denied(commitData(db, token('anna'), {writes:[{path, op:'update', data:{point: moved}}]}));
  assert.deepEqual((await read('bob')).point, fix);
  assert.equal((await read('bob')).recipients, undefined);
  await chat.update({participants:['anna', 'bob', 'cy', 'late']});
  await denied(read('late'));
  await denied(run('bob', 'stop'));
  advance(5000);
  await denied(run('anna', 'update', {sequence:1, point:moved}, {...token('anna'),sessionKey:'another'}));
  await run('anna', 'update', {sequence:2, point:moved});
  await run('anna', 'update', {sequence:1, point:fix});
  assert.deepEqual((await read('bob')).point, moved);
  assert.equal(JSON.stringify((await db.doc(path).get()).data()).includes(String(fix.lat)), false);
  await run('anna', 'revoke', {recipient:'bob'});
  await denied(read('bob'));
  assert.deepEqual((await read('cy')).point, moved);
  await run('anna', 'stop');
  assert.equal(await read('cy'), undefined);
  assert.deepEqual((await message.get()).get('location'), {ended:true});
  await assert.rejects(start({recipients:['bob','cy','late']}), /location_ended/);
});

test('expiry and lost sender leases erase the last fix and delayed updates cannot resurrect it', async () => {
  for (const minutes of [1, 480]) {
    const {start, advance, expire, path, run} = await fixture(`expiry${minutes}`);
    await start({minutes});
    advance((minutes === 1 ? 60 : 120) * 1000);
    await denied(run('anna', 'update', {sequence:1, point:moved}));
    await expire();
    assert.equal((await db.doc(path).get()).exists, false);
    await denied(run('anna', 'update', {sequence:2, point:moved}));
  }
});

test('deleted pins, leaving and rejoining, bans and blocks invalidate access', async () => {
  const {chat, start, read} = await fixture('remove');
  const {messageId} = await start();
  await chat.collection('bans').doc('bob').set({at:1});
  await denied(read('bob'));
  await chat.collection('bans').doc('bob').delete();
  await chat.update({participants:['anna','cy']});
  await denied(read('bob'));
  await chat.collection('activity').add({createdAt:FieldValue.serverTimestamp(), action:'kick', target:'bob'});
  await chat.update({participants:['anna','bob','cy']});
  await denied(read('bob'));
  await chat.collection('messages').doc(messageId).delete();
  await denied(read('cy'));
  const direct = await fixture('blocked', true);
  await direct.start();
  await db.doc('users/anna/blocks/bob').set({createdAt:FieldValue.serverTimestamp()});
  await denied(direct.read('bob'));
  await db.doc('users/anna/blocks/bob').delete();
});

test('revoking a sending installation invalidates its last fix, without preventing account-wide stop', async () => {
  const {start, read, run, advance} = await fixture('retired');
  await start();
  const security = db.doc('nchat_security/anna');
  await security.set({retired: [token('anna').sessionKey]});
  await denied(read('bob'));
  await denied(start());
  advance(5000);
  await denied(run('anna', 'update', {sequence:1, point:moved}));
  await run('anna', 'stop', {}, {...token('anna'), sessionKey:'another'});
  assert.equal(await read('bob'), undefined);
  await security.delete();
});

test('WebSocket reconnect gets the latest position and immediately revokes a removed viewer', {timeout: 5000}, async t => {
  const {start, path, run, advance} = await fixture('reconnect');
  await start();
  const server = createServer();
  const close = mountLive(server, db, async () => token('bob'), err => ({error:{code:err.code}}), () => true, 'active');
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => { close(); server.close(); });
  async function watch() {
    const ws = new WebSocket(`ws://127.0.0.1:${server.address().port}/v2/live`);
    await once(ws, 'open');
    ws.send(JSON.stringify({id:1, watch:{path}}));
    return ws;
  }
  const next = async ws => JSON.parse((await once(ws, 'message'))[0].data);
  const first = await watch();
  assert.deepEqual((await next(first)).result.docs[0].data.point, fix);
  first.close();
  advance(6000);
  await run('anna','update',{sequence:1, point:moved});
  const second = await watch();
  assert.deepEqual((await next(second)).result.docs[0].data.point, moved);
  const blocked = next(second);
  await db.doc('users/bob/blocks/anna').set({createdAt:FieldValue.serverTimestamp()});
  assert.equal((await blocked).error.code, 'permission-denied');
  second.close();
});
