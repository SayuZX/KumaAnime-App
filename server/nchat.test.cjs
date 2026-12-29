'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {once} = require('node:events');
const {randomUUID} = require('node:crypto');
const {createRequire} = require('node:module');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join, resolve} = require('node:path');
const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
const WS = sdk('faye-websocket');
const {openStore} = require('./nova-store.cjs');
const dir = mkdtempSync(join(tmpdir(), 'nchat-gateway-'));
process.env.NOVA_DATABASE = join(dir, 'nchat.sqlite');
const {gateway} = require('./nchat.cjs');
const {db, auth} = sdk('./lib/src/core/firebase.js');
const emulator = process.env.FIREBASE_AUTH_EMULATOR_HOST;
const isolated = /^127\.0\.0\.1:\d+$/.test(emulator) && process.env.GCLOUD_PROJECT === 'demo-nova-nchat';

async function listen(t, mode) {
  const {server, stopLive} = gateway({mode});
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => new Promise(resolve => { stopLive(); server.close(resolve); }));
  const address = `127.0.0.1:${server.address().port}`;
  const post = async (route, payload, user) => {
    const response = await fetch(`http://${address}/v2/${route}`, {
      method: 'POST', headers: {'Content-Type': 'application/json', ...(user && {Authorization: `Bearer ${user.idToken}`})},
      body: typeof payload === 'string' ? payload : JSON.stringify(payload),
    });
    assert.match(response.headers.get('cache-control'), /no-store/);
    return {status: response.status, ...await response.json()};
  };
  return {post, address};
}

async function register(t, guest = false) {
  const response = await fetch(`http://${emulator}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo`, {
    method: 'POST', headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({returnSecureToken: true, ...(!guest && {email: `${randomUUID()}@example.test`, password: randomUUID()})}),
  });
  assert.equal(response.status, 200);
  const {idToken, localId: uid} = await response.json();
  await db.doc(`users/${uid}`).create({uid, role: guest ? 'guest' : 'member', anonymous: guest});
  t.after(() => auth.deleteUser(uid));
  return {idToken, uid};
}

test('member and data endpoints require login and enforce payload boundaries', async t => {
  const {post, address} = await listen(t, 'staged');
  const health = await (await fetch(`http://${address}/health`)).json();
  assert.equal(health.mode, 'staged');
  assert.equal(health.database, 'sqlite');
  for (const name of ['data', 'nchatMessage', 'nchatSpace', 'nchatGuild', 'nchatClan', 'nchatBoard', 'worldSync',
    'worldPresence', 'friendshipChange', 'contentRequestChange', 'avatarDecorationApply', 'verifiedClaim',
    'nchatSecurity', 'nchatSearch', 'nchatCallRoom', 'socialProfile', 'novaLeaderboard', 'novaContent']) {
    const reply = await post(name, {owner: 'unverified'});
    assert.equal(reply.status, 401, name);
    assert.equal(reply.error.code, 'unauthenticated');
  }
  assert.equal((await post('nchatSpace', [])).status, 400);
  assert.equal((await post('nchatClan', '{')).status, 400);
  assert.equal((await post('nchatMessage', {text: 'a'.repeat(132000)})).status, 413);
  assert.equal((await post('worldSync', {snapshot: 'a'.repeat(262144)})).status, 401);
  assert.equal((await post('subscriptionCheckout', {})).status, 404);
});

test('authenticated socialProfile HTTP requests use the member envelope for both reads and writes',
  {skip: !isolated, timeout: 10000}, async t => {
    const {post} = await listen(t, 'active');
    const [owner, visitor, guest] = await Promise.all([register(t), register(t), register(t, true)]);
    const call = (account, action, body = {}) => post('socialProfile', {
      owner: account.uid, uid: owner.uid, action, ...body,
    }, account);
    assert.equal((await call(guest, 'board')).status, 403);
    assert.equal((await call(visitor, 'wishlist', {owner: owner.uid})).status, 403);
    assert.deepEqual((await call(owner, 'board')).result, {items: [], next: null});
    const saved = await call(owner, 'savePost', {
      privacy: 'public', body: 'Berbagi film', pinned: false, media: null, shared: null,
    });
    assert.equal(saved.status, 200);
    assert.equal((await call(visitor, 'board')).result.items[0].id, saved.result.id);
    const wish = await call(owner, 'saveWish', {
      privacy: 'private', favorite: true, collection: '', progress: 3, total: 12,
      shared: {type: 'anime', ref: '11', title: 'River', poster: '', source: 'anilist', url: ''},
    });
    assert.equal(wish.status, 200);
    assert.equal((await call(owner, 'wishlist', {favorite: true})).result.items[0].id, wish.result.id);
    assert.deepEqual((await call(visitor, 'wishlist', {favorite: true})).result.items, []);
    assert.equal((await call(visitor, 'deletePost', saved.result)).error.code, 'permission-denied');
    assert.equal((await call(owner, 'deletePost', saved.result)).status, 200);
    assert.deepEqual((await call(owner, 'board')).result.items, []);
  });

test('two Auth sessions: invitation, message retry, realtime delivery, receipt, push queue, revocation and World',
  {skip: !isolated, timeout: 15000}, async t => {
    const {post, address} = await listen(t, 'active');
    const stage = await listen(t, 'staged');
    const [a, b, outsider, guest] = await Promise.all([register(t), register(t), register(t), register(t, true)]);
    assert.equal((await stage.post('catalog',{action:'search'})).status,503);
    assert.equal((await post('catalog',{action:'detail',id:'missing:01'})).status,404);
    assert.equal((await post('catalog',{action:'admin.configure'})).status,400);
    assert.equal((await post('novaContent',{action:'admin.providers',owner:a.uid},a)).status,403);
    assert.equal((await post('novaContent',{action:'admin.access',owner:b.uid},a)).status,403);
    await db.doc(`users/${outsider.uid}`).update({role:'admin'});
    const dashboard=await post('novaContent',{action:'admin.providers',owner:outsider.uid},outsider);
    assert.equal(dashboard.status,200);
    assert.ok(dashboard.result.providers.some(p=>p.id==='tvmaze'&&p.scheduled));
    await db.doc(`users/${outsider.uid}`).update({role:'member'});
    const create = {action: 'create', kind: 'group', name: 'Readers', visibility: 'invite', owner: a.uid};
    assert.equal((await stage.post('nchatSpace', create, a)).status, 503);
    assert.equal((await post('nchatSpace', create, b)).error.message, 'account_changed');
    assert.equal((await post('nchatSpace', {...create, owner: guest.uid}, guest)).error.message, 'account_required');
    const room = await post('nchatSpace', create, a);
    assert.equal(room.status, 200, JSON.stringify(room.error));
    const {id, privateToken} = room.result;
    const path = `chats/${id}/messages`;
    assert.equal((await post('data', {path}, outsider)).status, 403);
    const join = await post('nchatSpace', {owner: b.uid, action: 'join', id, token: privateToken}, b);
    assert.equal(join.result.status, 'joined');
    const ws = new WS.Client(`ws://${address}/v2/live`, null, {headers: {Authorization: `Bearer ${a.idToken}`}});
    t.after(() => ws.close());
    await once(ws, 'open');
    const receive = async () => JSON.parse((await once(ws, 'message'))[0].data);
    ws.send(JSON.stringify({id: 1, watch: {path, order: [['createdAt', 'desc'], ['__name__', 'desc']], limit: 30}}));
    assert.deepEqual((await receive()).result.docs, []);
    const next = receive();
    process.env.NOVA_NCHAT_OUTBOX = '1';
    const body = {id, action: 'send', message: {type: 'text', text: 'Chapter twelve', senderId: a.uid},
      owner: b.uid, clientMessageId: randomUUID()};
    const [first, retry] = await Promise.all([post('nchatMessage', body, b), post('nchatMessage', body, b)]);
    assert.equal(first.status, 200, JSON.stringify(first.error));
    assert.equal(first.result.id, retry.result.id);
    const pushed = await next;
    const [message] = pushed.result.docs;
    assert.equal(message.path, `${path}/${first.result.id}`);
    assert.equal(message.data.senderId, b.uid);
    assert.equal(message.data.text, 'Chapter twelve');
    const reader = openStore(process.env.NOVA_DATABASE);
    t.after(() => reader.terminate());
    assert.equal((await reader.doc(`chats/${id}`).get()).get('unread')[a.uid], 1);
    const queue = await reader.collection('nchat_outbox').get();
    assert.equal(queue.size, 1);
    assert.equal(queue.docs[0].get('source').path, message.path);
    assert.equal((await post('data', {path: queue.docs[0].ref.path}, a)).status, 403);
    const receipt = {writes: [{op: 'update', path: `chats/${id}`, data: {
      [`lastDelivered.${a.uid}`]: message.data.createdAt, [`lastRead.${a.uid}`]: message.data.createdAt, [`unread.${a.uid}`]: 0,
    }}]};
    assert.equal((await post('data', receipt, b)).status, 403);
    assert.equal((await post('data', receipt, a)).status, 200);
    const view = await post('data', {path: `chats/${id}`}, b);
    assert.deepEqual(view.result.docs[0].data.lastRead[a.uid], message.data.createdAt);
    assert.equal((await post('data', {writes: [{op: 'set', path: message.path, data: {text: 'rewrite'}}]}, b)).status, 403);
    const world = await post('worldSync', {owner: b.uid, revision: 0}, b);
    assert.equal(world.result.clan, null);
    assert.ok(world.result.calendar.seasonId);
    const revoked = receive();
    await reader.doc(`chats/${id}`).update({participants: [b.uid]});
    assert.equal((await revoked).error.code, 'permission-denied');
    assert.equal((await post('data', {path: message.path}, a)).status, 403);
  });

test.after(async () => {
  await db.terminate();
  rmSync(dir, {recursive: true, force: true});
});
