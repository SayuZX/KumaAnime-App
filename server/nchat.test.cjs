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
      method: 'POST', headers: {'Content-Type': 'application/json', ...(user && {Authorization: `Bearer ${user.idToken}`}),
        ...(user?.session && {'X-Nova-Session':user.session})},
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
  for (const name of ['data', 'nchatMessage', 'nchatLocation', 'nchatSpace', 'nchatGuild', 'nchatClan', 'nchatBoard', 'worldSync',
    'worldPresence', 'friendshipChange', 'contentRequestChange', 'avatarDecorationApply', 'verifiedClaim',
    'nchatStanding',
    'nchatSecurity', 'nchatSearch', 'nchatCallRoom', 'socialProfile', 'novaLeaderboard', 'novaProgression', 'novaContent']) {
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

test('billing watch authorization honors the Firebase subject, denies proxies, and refreshes standing without a device header',
  {skip: !isolated, timeout: 10000}, async t => {
    const {post, address} = await listen(t, 'active');
    const [admin, account, guest] = await Promise.all([register(t), register(t), register(t, true)]);
    const watch = async (user, headers = {}, body) => {
      const response = await fetch(`http://${address}/internal/watch`, {method: 'POST', body,
        headers: {...(user && {Authorization: `Bearer ${user.idToken}`}), ...headers}});
      return {status: response.status, ...await response.json()};
    };
    const allowed = uid => ({status: 200, uid, allowed: true});
    const restricted = {status: 403, error: {code: 'permission-denied', message: 'standing_restricted'}};
    const action = (actor, command, fields = {}) => post('nchatStanding', {owner: actor.uid, action: command, ...fields}, actor);
    assert.equal((await watch()).status, 401);
    assert.equal((await watch(account, {'x-forwarded-for': '127.0.0.1'})).status, 403);
    assert.equal((await watch(account, {}, JSON.stringify({uid: admin.uid}))).status, 400);
    assert.equal((await post('internal/watch', {}, account)).status, 404);
    const member = {...account, session: 'w'.repeat(43) + '='};
    const registerSession = await post('nchatSecurity', {owner: member.uid, action: 'register',
      platform: 'android', model: 'Phone', os: 'Android', version: '1'}, member);
    assert.equal(registerSession.status, 200);
    assert.deepEqual(await watch(account), allowed(member.uid));
    const sanction = {targetUid: member.uid, level: 'limited', durationMinutes: 1, reason: 'Internal test', requestId: 'a'.repeat(32)};
    assert.equal((await action(admin, 'issue', sanction)).status, 403);
    await db.doc(`users/${admin.uid}`).update({role: 'administrator'});
    const issued = await action(admin, 'issue', sanction);
    assert.equal(issued.status, 200);
    assert.deepEqual(await watch(account), restricted);
    assert.equal((await action(member, 'get')).result.standing, 'limited');
    assert.equal((await action(member, 'appeal', {...issued.result, text: 'Review'})).status, 200);
    const reviewer = await register(t);
    await db.doc(`users/${reviewer.uid}`).update({role: 'administrator'});
    assert.equal((await action(admin, 'review', {...issued.result, decision: 'approved', reason: 'Restored'})).status, 403);
    assert.equal((await action(reviewer, 'review', {...issued.result, decision: 'approved', reason: 'Restored'})).status, 200);
    assert.deepEqual(await watch(account), allowed(member.uid));
    const {createStanding} = require('./nchat-standing.cjs');
    const past = createStanding(() => Date.now() - 120000);
    await past.run({auth: {uid: admin.uid, token: await auth.verifyIdToken(admin.idToken)},
      data: {owner: admin.uid, action: 'issue', ...sanction, requestId: 'b'.repeat(32)}});
    assert.equal((await db.doc(`users/${member.uid}`).get()).get('standing'), 'limited');
    assert.deepEqual(await watch(account), allowed(member.uid));
    assert.equal((await db.doc(`users/${member.uid}`).get()).get('standing'), 'all_good');
    const profile = db.doc(`users/${member.uid}`);
    await profile.update({standing: 'invalid'});
    assert.deepEqual(await watch(account), restricted);
    await profile.update({standing: 'active', deletedAt: Date.now()});
    assert.deepEqual(await watch(account), restricted);
    await profile.delete();
    assert.deepEqual(await watch(account), restricted);
    const anonymous = db.doc(`users/${guest.uid}`);
    assert.deepEqual(await watch(guest), allowed(guest.uid));
    await anonymous.delete();
    assert.deepEqual(await watch(guest), allowed(guest.uid));
    await anonymous.create({role: 'member', anonymous: false});
    assert.deepEqual(await watch(guest), restricted);
  });

test('progression HTTP claims are owner-bound and cross-device replay cannot award XP twice',
  {skip: !isolated, timeout: 10000}, async t => {
    const {post} = await listen(t, 'active');
    const [owner, guest] = await Promise.all([register(t), register(t, true)]);
    const invoke = (action, data = {}, caller = owner) => post('novaProgression', {owner: caller.uid, action, ...data}, caller);
    assert.equal((await invoke('state', {}, guest)).status, 403);
    assert.equal((await invoke('state', {owner: guest.uid})).status, 403);
    assert.equal((await invoke('login')).result.streak, 1);
    const unverified = await invoke('state');
    assert.equal(unverified.result.achievements.find(item => item.id === 'start').claimable, false);
    await db.doc(`users/${owner.uid}`).update({emailVerified: true});
    const first = await invoke('state');
    assert.equal(first.status, 200);
    const welcome = first.result.achievements.find(item => item.id === 'start');
    const take = () => invoke('claim', {key: welcome.key});
    const [left, right] = await Promise.all([take(), take()]);
    assert.equal(left.result.xp, first.result.xp + welcome.reward.xp);
    assert.equal(right.result.xp, left.result.xp);
    assert.equal((await invoke('state')).result.claims.length, 1);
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

test('gateway separates device proofs and cuts the revoked live stream, reads and member calls',
  {skip: !isolated, timeout: 15000}, async t => {
    const {post, address} = await listen(t, 'active');
    const [account, stranger] = await Promise.all([register(t), register(t)]);
    const phone = {...account, session: 'a'.repeat(43) + '='};
    const tablet = {...account, session: 'b'.repeat(43) + '='};
    const owner = account.uid;
    const action = (user, command, data = {}) => post('nchatSecurity', {owner, action:command, ...data}, user);
    const details = {platform:'android', model:'Phone', os:'Android', version:'1'};
    const first = await action(phone, 'register', details);
    assert.equal(first.status, 200);
    const second = await action(tablet, 'register', {...details, model:'Tablet'});
    assert.equal(second.result.rows.length, 2);
    const path = `nchat_security/${owner}`;
    assert.equal((await post('data', {path}, stranger)).status, 403);
    const ws = new WS.Client(`ws://${address}/v2/live`, null, {headers:{Authorization:`Bearer ${tablet.idToken}`, 'X-Nova-Session':tablet.session}});
    t.after(() => ws.close());
    await once(ws, 'open');
    ws.send(JSON.stringify({id:1,watch:{path}}));
    const snapshot = JSON.parse((await once(ws, 'message'))[0].data);
    const handle = snapshot.result.docs[0].data.rows.find(row => row.current).handle;
    assert.notEqual(handle, first.result.rows[0].handle);
    assert.equal((await action(phone, 'revoke', {handle})).status, 412);
    const {result} = await action(phone, 'begin');
    assert.equal((await action(phone, 'resume', result)).status, 200);
    const closed = once(ws, 'close');
    assert.equal((await action(phone, 'revoke', {handle})).status, 200);
    await closed;
    assert.equal((await post('data', {path:`users/${owner}`}, phone)).status, 200);
    for (const user of [tablet, account]) {
      assert.equal((await post('data', {path:`users/${owner}`}, user)).status, 401);
      assert.equal((await post('socialProfile', {owner, uid:owner, action:'board'}, user)).status, 401);
      assert.equal((await action(user, 'register', details)).error.message, 'session_revoked');
    }
  });

test('a privacy-only change reprojects open profile, friend and decoration queries',
  {skip: !isolated, timeout: 15000}, async t => {
    const {post, address} = await listen(t, 'active');
    const [owner, viewer] = await Promise.all([register(t), register(t)]);
    const uid = owner.uid;
    await db.doc(`users/${uid}`).update({nickname:'Current',avatar:'portrait',bannerUrl:'cover'});
    await db.doc(`users/${viewer.uid}/friends/${uid}`).set({uid,status:'accepted',nickname:'Old',avatar:'old'});
    await db.doc(`avatar_decorations/${uid}`).set({id:'frame',validUntil:null});
    const ws = new WS.Client(`ws://${address}/v2/live`, null, {headers:{Authorization:`Bearer ${viewer.idToken}`}});
    t.after(() => ws.close());
    await once(ws,'open');
    const seen = new Map();
    const frames = require('node:events').on(ws,'message');
    t.after(() => frames.return());
    const watches = [{path:'users',where:[['__name__','in',[uid]]]}, {path:`users/${viewer.uid}/friends`}, {path:`avatar_decorations/${uid}`}];
    for (const [id, watch] of watches.entries()) ws.send(JSON.stringify({id:id+1,watch}));
    async function receiveAll() {
      seen.clear();
      while (seen.size < watches.length) {
        const {value:[event]} = await frames.next();
        const frame = JSON.parse(event.data);
        assert.ok(!frame.error, JSON.stringify(frame.error));
        seen.set(frame.id, frame.result.docs[0].data);
      }
    }
    await receiveAll();
    assert.equal(seen.get(1).bannerUrl, 'cover');
    assert.equal(seen.get(2).nickname, 'Current');
    assert.equal(seen.get(2).avatar, 'portrait');
    assert.equal(seen.get(3).id, 'frame');
    const update = await post('data', {writes:[{op:'set',path:`users/${uid}/nchatSettings/account`,data:{
      version:1, revision:1, values:{avatarPrivacy:'nobody',bannerPrivacy:'nobody'},
    }}]}, owner);
    assert.equal(update.status, 200);
    await receiveAll();
    assert.equal(seen.get(1).bannerUrl, undefined);
    assert.equal(seen.get(1).avatar, undefined);
    assert.equal(seen.get(2).avatar, undefined);
    assert.equal(seen.get(3).id, undefined);
    assert.equal(seen.get(3).validUntil, undefined);
  });

test('opt-in chat deltas carry only changed rows and never reuse a hidden projection',
  {timeout: 15000}, async t => {
    const {mountLive} = require('./nova-live.cjs');
    const server = require('node:http').createServer();
    const uid = randomUUID();
    const a = {uid, idToken: randomUUID()};
    const b = {uid: randomUUID()};
    for (const member of [a,b]) await db.doc(`users/${member.uid}`).create({uid:member.uid,role:'member',anonymous:false});
    const stop = mountLive(server, db, req => {
      assert.equal(req.headers.authorization, `Bearer ${a.idToken}`);
      return {uid,firebase:{sign_in_provider:'custom'},exp:Math.floor(Date.now()/1000)+60};
    }, error => ({error:{code:error.code}}), () => true, 'active');
    server.listen(0,'127.0.0.1');
    await once(server,'listening');
    t.after(() => new Promise(resolve => {stop(); server.close(resolve);}));
    const address = `127.0.0.1:${server.address().port}`;
    const room = db.doc(`chats/${randomUUID()}`);
    await room.create({kind: 'group', participants: [a.uid, b.uid], ownerId: b.uid});
    const rows = room.collection('messages');
    const batch = db.batch();
    for (const id of ['a','b','c']) batch.create(rows.doc(id), {senderId: b.uid, type: 'text', text: id});
    await batch.commit();
    const ws = new WS.Client(`ws://${address}/v2/live`, null, {headers: {Authorization: `Bearer ${a.idToken}`}});
    t.after(() => ws.close());
    await once(ws, 'open');
    const receive = async () => JSON.parse((await once(ws, 'message'))[0].data);
    const spec = {id: 1, watch: {path: rows.path, order: [['__name__', 'desc']], limit: 3}, delta: true};
    ws.send(JSON.stringify(spec));
    assert.deepEqual((await receive()).result.docs.map(r => r.data.text), ['c','b','a']);
    let reading = receive();
    await rows.doc('d').create({senderId: b.uid, type: 'text', text: 'd'});
    const {delta} = await reading;
    assert.equal(delta[0].data.text, 'd');
    assert.deepEqual(delta.slice(1), [0, 1]);
    reading = receive();
    await rows.doc('c').update({hiddenFor: [a.uid]});
    const hidden = await reading;
    assert.equal(hidden.delta[1].data.deleted, true);
    assert.equal(hidden.delta[1].data.text, undefined);
    ws.send(JSON.stringify({id: 1, cancel: true}));
    ws.send(JSON.stringify(spec));
    assert.deepEqual((await receive()).result.docs.map(r => r.data.text), ['d', undefined, 'b']);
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
