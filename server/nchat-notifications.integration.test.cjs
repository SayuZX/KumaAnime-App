'use strict';

const {test, after, beforeEach} = require('node:test');
const assert = require('node:assert/strict');
const {randomBytes, randomUUID, createHash} = require('node:crypto');
const {once} = require('node:events');
const {mkdtempSync, rmSync} = require('node:fs');
const {createRequire} = require('node:module');
const {tmpdir} = require('node:os');
const {join, resolve} = require('node:path');

const dir = mkdtempSync(join(tmpdir(), 'nchat-push-'));
const emulator = process.env.FIREBASE_AUTH_EMULATOR_HOST;
const localAuth = /^127\.0\.0\.1:\d+$/.test(emulator) && process.env.GCLOUD_PROJECT === 'demo-nova-nchat';
process.env.NOVA_DATABASE = join(dir, 'alerts.sqlite');
process.env.NODE_ENV = 'test';
process.env.NOVA_NCHAT_OUTBOX = '1';
process.env.GCLOUD_PROJECT = 'demo-nova-nchat';
process.env.GOOGLE_CLOUD_PROJECT = 'demo-nova-nchat';
const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
const {auth, db, messaging} = sdk('./lib/src/core/firebase.js');
const {Timestamp, FieldValue} = sdk('firebase-admin/firestore');
const {dispatchCall, dispatchChatMessage, targetsFor} = sdk('./lib/src/notifications/messageNotifications.js');
const {startOutbox} = sdk('./lib/src/nchat/outbox.js');
const {projectRelease} = require('./content_engine/schedulers/releases.cjs');
const {nchatSecurity, bindSession} = require('./nchat-security.cjs');
const {readData, commitData} = require('./nova-access.cjs');
const queue = db.collection('nchat_outbox');
const pushes = [];
let respond;

// Keep Admin SDK multicast expansion, validation, platform serialization and
// response decoding. Intercept before its HTTP client can request credentials.
messaging.enableLegacyHttpTransport();
messaging.messagingRequestHandler.httpClient.send = async request => {
  assert.equal(request.url, 'https://fcm.googleapis.com/v1/projects/demo-nova-nchat/messages:send');
  const {message} = request.data;
  pushes.push(message);
  const status = await respond?.(message);
  return status ? {status: status === 'UNREGISTERED' ? 404 : 503, isJson: () => true,
    data: {error: {status, message: 'local provider failure'}}} :
    {status: 200, data: {name: `projects/demo-nova-nchat/messages/${pushes.length}`}};
};
// The emulator guard is redundant only inside this process: the DB above is
// SQLite and the entire HTTP boundary has already been replaced.
delete process.env.FIRESTORE_EMULATOR_HOST;
beforeEach(() => { pushes.length = 0; respond = null; });
after(async () => { await db.terminate(); rmSync(dir, {recursive: true, force: true}); });

const device = (uid, id) => db.doc(`users/${uid}/devices/${id}`);
const details = {model: 'Phone', os: 'Android', platform: 'android', version: '1'};
const registration = (token, options) => ({platform: 'android', locale: 'en', notificationsAllowed: true,
  fcmToken: token, ...options});
const owner = async (uid, role = 'member', extra) => {
  await db.doc(`users/${uid}`).create({uid, role, anonymous: false, ...extra});
  await device(uid, 'phone').set(registration(`${uid}-phone`));
};
const session = (uid, age = 0) => {
  const token = {uid, auth_time: Math.floor(Date.now() / 1000) - age, firebase: {sign_in_provider: 'password'}};
  bindSession(token, randomBytes(32).toString('base64url') + '=');
  return (action, data) => nchatSecurity.run({auth: {uid, token}, data: {action, owner: uid, ...data}});
};
async function drain(done = snapshot => snapshot.empty) {
  const stop = startOutbox();
  let unsubscribe, timer;
  try {
    return await new Promise((resolve, reject) => {
      timer = setTimeout(() => reject(new Error('Notification worker did not drain')), 3000);
      unsubscribe = queue.onSnapshot(snapshot => { if (done(snapshot)) resolve(snapshot); }, reject);
    });
  } finally { clearTimeout(timer); unsubscribe(); stop(); }
}

test('standing alerts reach suspended members without sending severity, details, or duplicate sibling pushes', async () => {
  const {nchatStanding} = require('./nchat-standing.cjs');
  const uid = 'standing-recipient';
  await owner(uid);
  await owner('standing-admin', 'administrator');
  await device(uid, 'tablet').set(registration('standing-tablet', {platform: 'ios', locale: 'id-ID'}));
  const auth = {uid: 'standing-admin', token: {uid: 'standing-admin', firebase: {sign_in_provider: 'password'}}};
  const data = {owner: auth.uid, action: 'issue', targetUid: uid, requestId: 'a'.repeat(32),
    level: 'suspended', durationMinutes: 0, reason: 'Private reason'};
  await nchatStanding.run({auth, data});
  await nchatStanding.run({auth, data});
  respond = item => item.token === 'standing-tablet' ? 'UNAVAILABLE' : null;
  const deferred = await drain(snap => snap.size === 1 && snap.docs[0].get('attempts') === 1 &&
    snap.docs[0].get('dueAt').toMillis() < Date.now() + 10000);
  assert.deepEqual(pushes.map(p => p.token).sort(), ['standing-recipient-phone', 'standing-tablet']);
  for (const push of pushes) {
    assert.equal(push.data.kind, 'standing');
    assert.equal(push.data.title, 'Nova Moderation');
    assert.equal(push.data.recipientUid, uid);
    assert.doesNotMatch(JSON.stringify(push), /suspended|Private reason|standing-admin/);
    assert.equal((await db.doc(`users/${uid}/notifications/${push.data.updateId}`).get()).get('payload.status'), 'suspended');
  }
  respond = null;
  await deferred.docs[0].ref.update({dueAt: Timestamp.fromMillis(0)});
  await drain();
  assert.deepEqual(pushes.slice(2).map(p => p.token), ['standing-tablet']);
});

test('two actual sign-ins through the active gateway alert the older installation only; opt-out survives new activity',
  {skip: !localAuth}, async t => {
    const {gateway} = require('./nchat.cjs');
    const {server, stopLive} = gateway({mode: 'active'});
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    t.after(() => new Promise(resolve => { stopLive(); server.close(resolve); }));
    const email = `${randomUUID()}@example.test`, password = randomUUID();
    const login = async method => {
      const result = await fetch(`http://${emulator}/identitytoolkit.googleapis.com/v1/accounts:${method}?key=demo`, {
        method: 'POST', headers: {'content-type': 'application/json'},
        body: JSON.stringify({email, password, returnSecureToken: true}),
      });
      assert.equal(result.status, 200);
      const {localId: uid, idToken} = await result.json();
      const headers = {'content-type': 'application/json', authorization: `Bearer ${idToken}`,
        'x-nova-session': randomBytes(32).toString('base64url') + '='};
      const post = async (name, body, status = 200) => {
        const response = await fetch(`http://127.0.0.1:${server.address().port}/v2/${name}`,
          {method: 'POST', headers, body: JSON.stringify(body)});
        assert.equal(response.status, status);
        return (await response.json()).result;
      };
      return {uid, action: (action, data, status) => post('nchatSecurity', {action, owner: uid, ...data}, status),
        install: (id, options) => post('data', {writes: [{op: 'set', merge: true, path: device(uid, id).path,
          data: registration(`${id}-token`, {updatedAt: {$op: 'now'}, ...options})}]})};
    };
    const a = await login('signUp');
    t.after(() => auth.deleteUser(a.uid));
    await db.doc(`users/${a.uid}`).create({uid: a.uid, role: 'member', anonymous: false});
    await a.install('first', {locale: 'id-ID'});
    await a.action('register', {...details, push: 'first'});
    const b = await login('signInWithPassword');
    assert.equal(a.uid, b.uid);
    await b.install('second');
    await b.action('register', {...details, push: 'first'}, 403);
    const state = await b.action('register', {...details, model: 'Tablet', push: 'second'});
    await b.action('register', {...details, model: 'Tablet', push: 'second'});
    assert.deepEqual(state.activity.map(item => item.device), ['Tablet', 'Phone']);
    assert.doesNotMatch(JSON.stringify(state), /token|"push"|"key"/);
    await drain();
    assert.deepEqual(pushes.map(p => p.token), ['first-token']);
    const {data, android, notification} = pushes[0];
    assert.equal(data.kind, 'security');
    assert.equal(data.recipientUid, a.uid);
    assert.match(data.updateId, /^[0-9a-f]{64}$/);
    assert.match(data.body, /Periksa perangkat/);
    assert.equal(android.priority, 'high');
    assert.equal(notification, undefined);
    await a.action('alerts', {enabled: false}, 412);
    await a.action('resume', await a.action('begin'));
    await a.action('alerts', {enabled: false});
    const c = await login('signInWithPassword');
    const quiet = await c.action('register', {...details, model: 'Laptop'});
    assert.equal(quiet.alerts, false);
    assert.equal(quiet.activity[0].device, 'Laptop');
    assert.equal((await queue.get()).empty, true);
    await c.action('register', {...details, owner: 'another'}, 403);
  });

test('security retries only the failed sibling, cancels on revocation, and never targets a token shared with the login', async () => {
  const uid = 'retry';
  await owner(uid);
  const phone = session(uid, 60), tablet = session(uid, 30), laptop = session(uid);
  await phone('register', {...details, push: 'phone'});
  await device(uid, 'tablet').set(registration('retry-tablet', {platform: 'ios'}));
  await tablet('register', {...details, push: 'tablet'});
  await drain();
  pushes.length = 0;
  respond = msg => msg.token === 'retry-phone' ? 'UNAVAILABLE' : null;
  const login = await laptop('register', details);
  const deferred = await drain(snap => snap.size === 1 && snap.docs[0].get('attempts') === 1 &&
    snap.docs[0].get('dueAt').toMillis() < Date.now() + 10000);
  assert.deepEqual(pushes.map(m => m.token).sort(), ['retry-phone', 'retry-tablet']);
  const ios = pushes.find(m => m.token === 'retry-tablet');
  assert.equal(ios.apns.payload.aps.alert.body, 'Review connected devices if this wasn’t you.');
  assert.equal(ios.apns.headers['apns-push-type'], 'alert');
  await deferred.docs[0].ref.update({dueAt: Timestamp.fromMillis(0)});
  const retried = await drain(snap => snap.size === 1 && snap.docs[0].get('attempts') === 2 &&
    snap.docs[0].get('dueAt').toMillis() < Date.now() + 15000);
  assert.deepEqual(pushes.slice(2).map(m => m.token), ['retry-phone']);
  assert.equal(pushes[2].data.updateId, ios.data.updateId);
  respond = null;
  await laptop('resume', await laptop('begin'));
  await laptop('revoke', {handle: login.rows[0].handle});
  assert.equal((await device(uid, 'phone').get()).exists, false);
  await retried.docs[0].ref.update({dueAt: Timestamp.fromMillis(0)});
  await drain();
  assert.equal(pushes.length, 3);
  await device(uid, 'duplicate').set(registration('retry-tablet'));
  await session(uid)('register', {...details, push: 'duplicate'});
  await drain();
  assert.equal(pushes.length, 3);
  await session(uid)('register', details);
  await laptop('alerts', {enabled: false});
  await drain();
  assert.equal(pushes.length, 3);
});

test('login alerts follow the current installation binding, silence DND, and recheck permission before delivery', async () => {
  const uid = 'rebound';
  await owner(uid);
  await session(uid, 90)('register', {...details, push: 'phone'});
  const current = session(uid, 60);
  await current('register', {...details, push: 'phone'});
  const row = (await db.doc(`nchat_security/${uid}`).get()).get('rows').at(-1);
  await device(uid, 'phone').update({installation: row.key, platform: 'ios'});
  await db.doc(`users/${uid}/nchatSettings/account`).set({values: {doNotDisturb: true, badge: false}});
  await session(uid, 30)('register', details);
  await drain();
  assert.deepEqual(pushes.map(m => m.token), [`${uid}-phone`]);
  const {data, apns} = pushes[0];
  assert.equal(data.kind, 'security');
  assert.equal(data.sound, 'false');
  assert.equal(data.vibration, 'false');
  assert.equal(apns.payload.aps.sound, undefined);
  assert.equal(apns.payload.aps.badge, 0);
  assert.ok(!JSON.stringify(data).includes(row.key));
  await session(uid)('register', details);
  await device(uid, 'phone').update({notificationsAllowed: false});
  await drain();
  assert.equal(pushes.length, 1);
});

test('registration transfers a token across accounts, redacts it from metadata and rejects sibling writes', async () => {
  function actor(uid) {
    const claims = {uid, auth_time: Math.floor(Date.now() / 1000), firebase: {sign_in_provider: 'password'}};
    bindSession(claims, randomBytes(32).toString('base64url') + '=');
    return claims;
  }
  const a = actor('original'), sibling = actor(a.uid), b = actor('next');
  const put = (user, token, id = 'client') => commitData(db, user, {writes: [{
    path: device(user.uid, id).path, op: 'set', merge: true,
    data: registration(token, {updatedAt: {$op: 'now'}}),
  }]});
  const remove = user => commitData(db, user, {writes: [{path: device(user.uid, 'client').path, op: 'delete'}]});
  const link = token => nchatSecurity.run({auth: {uid: token.uid, token},
    data: {...details, owner: token.uid, action: 'register', push: 'client'}});
  await put(a, 'shared');
  assert.deepEqual(await targetsFor(a.uid), []);
  await link(a);
  const view = await readData(db, sibling, {path: `users/${a.uid}/devices`});
  assert.equal(view.docs[0].data.platform, 'android');
  assert.doesNotMatch(JSON.stringify(view), /shared|installation|fcmToken/);
  await assert.rejects(put(sibling, 'different'), {code: 'permission-denied'});
  await assert.rejects(remove(sibling), {code: 'permission-denied'});
  assert.deepEqual((await targetsFor(a.uid)).map(t => t.token), ['shared']);
  await put(b, 'shared');
  await link(b);
  assert.deepEqual(await targetsFor(a.uid), []);
  assert.equal((await device(a.uid, 'client').get()).exists, false);
  await remove(a);
  assert.deepEqual((await targetsFor(b.uid)).map(t => t.token), ['shared']);
  await put(b, 'new');
  await put(a, 'shared');
  assert.deepEqual((await targetsFor(b.uid)).map(t => t.token), ['new']);
  await remove(b);
  assert.deepEqual(await targetsFor(b.uid), []);
  await drain();
});

test('VPS excludes stale, disabled, detached and expired installations, but a pre-registry client still receives messages', async () => {
  const uid = 'rotating';
  await owner(uid);
  assert.deepEqual((await targetsFor(uid)).map(target => target.token), ['rotating-phone']);
  const phone = session(uid);
  await phone('register', {...details, push: 'phone'});
  await device(uid, 'new').set(registration('fresh'));
  await phone('register', {...details, push: 'new'});
  assert.equal((await device(uid, 'phone').get()).exists, false);
  await device(uid, 'orphan').set(registration('detached'));
  assert.deepEqual((await targetsFor(uid)).map(target => target.token), ['fresh']);
  await device(uid, 'new').update({notificationsAllowed: false});
  assert.deepEqual(await targetsFor(uid), []);
  await device(uid, 'new').update({notificationsAllowed: true});
  const registry = db.doc(`nchat_security/${uid}`);
  const rows = (await registry.get()).get('rows');
  rows[0].lastActive = Date.now() - 31 * 86400000;
  await registry.update({rows});
  assert.deepEqual(await targetsFor(uid), []);
});

async function send(room, senderId, text = 'Private text') {
  const message = room.collection('messages').doc();
  await message.create({senderId, text, createdAt: FieldValue.serverTimestamp()});
  await dispatchChatMessage(await message.get());
}

test('real DM/group/support delivery filters role, blocks, category, DND and duplicate tokens; preserves rotations on invalid responses', async () => {
  await owner('writer');
  await owner('reader', 'member', {username: 'reader'});
  await owner('staff', 'Moderator');
  await owner('demoted', 'member');
  await owner('suspended', 'founder', {standing: 'suspended'});
  await owner('guest', 'moderator', {anonymous: true});
  const support = db.doc('chats/support_writer');
  await support.create({kind: 'support', requesterId: 'writer', participants: ['writer', 'demoted']});
  await send(support, 'writer');
  await send(support, 'demoted');
  await send(support, 'suspended');
  await send(support, 'staff');
  assert.deepEqual(pushes.map(msg => msg.token), ['staff-phone', 'writer-phone']);
  pushes.length = 0;
  const room = db.doc('chats/inbox');
  await room.create({kind: 'direct', participants: ['writer', 'reader'], unread: {reader: 4}});
  const settings = db.doc('users/reader/nchatSettings/account');
  await settings.set({values: {directNotifications: false, groupNotifications: false}});
  await send(room, 'writer');
  await room.update({kind: 'group'});
  await send(room, 'writer');
  await db.doc('users/reader/nchatSettings/room_inbox').set({values: {notifications: true, chatPreview: true, hidePreview: false}});
  await settings.set({values: {doNotDisturb: true}});
  await send(room, 'writer', '@reader');
  await settings.set({values: {mentionsOnly: true, hidePreview: true, sound: false, vibration: false}});
  await send(room, 'writer');
  assert.equal(pushes.length, 0);
  await device('reader', 'alias').set(registration('reader-phone'));
  await send(room, 'writer', '@reader private');
  assert.equal(pushes.length, 1);
  const {data} = pushes[0];
  assert.equal(data.recipientUid, 'reader');
  assert.equal(data.event, 'mention');
  assert.equal(data.badge, '4');
  assert.equal(data.sound, 'false');
  assert.equal(data.vibration, 'false');
  assert.doesNotMatch(JSON.stringify(data), /private/);
  await room.update({kind: 'direct'});
  await settings.set({values: {badge: false}});
  await db.doc('users/writer/blocks/reader').create({});
  await send(room, 'writer');
  assert.equal(pushes.length, 1);
  await db.doc('users/writer/blocks/reader').delete();
  respond = async () => {
    await device('reader', 'phone').update({fcmToken: 'rotated'});
    return 'UNREGISTERED';
  };
  await send(room, 'writer');
  assert.equal(pushes.at(-1).data.body, 'Private text');
  assert.equal(pushes.at(-1).data.badge, '0');
  assert.equal((await device('reader', 'alias').get()).exists, false);
  assert.equal((await device('reader', 'phone').get()).get('fcmToken'), 'rotated');
});

test('voice/video, quiet hours at opposite UTC offsets, lock-screen redaction and silent cleanup use the serialized APNs payload', async () => {
  await owner('caller', 'member', {nickname: 'Secret Caller'});
  await owner('callee');
  await device('callee', 'phone').update({platform: 'ios'});
  const settings = db.doc('users/callee/nchatSettings/account');
  const room = db.doc('users/callee/nchatSettings/room_voice');
  const call = async type => {
    const ref = db.collection('calls').doc();
    const write = await ref.create({callerId: 'caller', calleeId: 'callee', participants: ['caller', 'callee'],
      status: 'ringing', chatId: 'voice', type});
    await dispatchCall(ref, write.writeTime);
    return ref;
  };
  await settings.set({values: {videoCallNotifications: false}});
  await call('video');
  for (const timezoneOffset of [-480, 345]) {
    const now = new Date(Date.now() + timezoneOffset * 60000);
    const local = now.getUTCHours() * 60 + now.getUTCMinutes();
    await settings.set({values: {quietHours: true, timezoneOffset, quietStart: (local + 1438) % 1440, quietEnd: (local + 2) % 1440}});
    await call('voice');
  }
  assert.equal(pushes.length, 0);
  await settings.set({values: {messagePreview: false, sound: false}});
  await room.set({values: {chatPreview: true}});
  const ref = await call('video');
  assert.equal(pushes[0].data.preview, 'false');
  assert.equal(pushes[0].apns.payload.aps.alert.body, 'NChat');
  assert.equal(pushes[0].apns.payload.aps.sound, undefined);
  assert.doesNotMatch(JSON.stringify(pushes), /Secret Caller/);
  await settings.set({values: {doNotDisturb: true}});
  const update = await ref.update({status: 'cancelled'});
  await dispatchCall(ref, update.writeTime);
  assert.equal(pushes[1].data.kind, 'call_cancel');
  assert.deepEqual(Object.keys(pushes[1].data).sort(), ['callId', 'kind', 'locale', 'recipientUid']);
  assert.equal(pushes[1].apns.headers['apns-push-type'], 'background');
  assert.equal(pushes[1].apns.payload.aps.alert, undefined);
  await settings.set({values: {}});
  await call('voice');
  assert.equal(pushes[2].apns.payload.aps.alert.body, 'Secret Caller');
});

test('release retries omit successful siblings and apply the latest privacy policy before resending', async () => {
  const id = 'local:retry', uid = 'partial-release';
  const root = db.doc(`nova_follows/${createHash('sha256').update(id).digest('hex')}`);
  await root.create({contentId: id, state: {count: 1, aired: 0}});
  await owner(uid);
  await device(uid, 'tablet').set(registration('tablet-retry', {platform: 'ios'}));
  await root.collection('members').doc(uid).create({enabled: true, contentId: id});
  respond = msg => msg.token === 'tablet-retry' ? 'UNAVAILABLE' : null;
  await projectRelease(db, root, {id, title: 'Private show', kind: 'anime', episodeCount: 2}, Date.now());
  const deferred = await drain(snap => snap.size === 1 && snap.docs[0].get('attempts') === 1 &&
    snap.docs[0].get('dueAt').toMillis() < Date.now() + 10000);
  assert.deepEqual(pushes.map(m => m.token).sort(), [`${uid}-phone`, 'tablet-retry']);
  await db.doc(`users/${uid}/nchatSettings/account`).set({values: {hidePreview: true, sound: false}});
  respond = null;
  await deferred.docs[0].ref.update({dueAt: Timestamp.fromMillis(0)});
  await drain();
  assert.deepEqual(pushes.slice(2).map(m => m.token), ['tablet-retry']);
  assert.equal(pushes[2].apns.payload.aps.alert.body, 'New release');
  assert.equal(pushes[2].apns.payload.aps.sound, undefined);
  assert.doesNotMatch(JSON.stringify(pushes[2]), /Private show/);
});

test('release projection through the durable worker rechecks mute, follows and read status before dispatch', async () => {
  const id = 'local:episode', root = db.doc(`nova_follows/${createHash('sha256').update(id).digest('hex')}`);
  await root.create({contentId: id, state: {count: 1, aired: 0}});
  for (const uid of ['follower', 'unfollowed', 'read', 'quiet', 'disabled']) {
    await owner(uid);
    await root.collection('members').doc(uid).create({enabled: true, contentId: id});
  }
  await db.doc('users/disabled/nchatSettings/account').set({values: {contentReleaseNotifications: false}});
  await db.doc('users/quiet/nchatSettings/account').set({values: {doNotDisturb: true}});
  await session('follower')('register', {...details, push: 'phone', hidden: true});
  const item = {id, title: 'Secret title', kind: 'anime', episodeCount: 2};
  assert.equal(await projectRelease(db, root, item, Date.now()), 4);
  await root.collection('members').doc('unfollowed').update({enabled: false});
  const [notice] = (await db.collection('users/read/notifications').get()).docs;
  await notice.ref.update({read: true});
  await drain();
  assert.deepEqual(pushes.map(p => p.token), ['follower-phone']);
  const {data} = pushes[0];
  assert.equal(data.contentId, id);
  assert.equal(data.kind, 'contentRelease');
  assert.equal(data.preview, 'false');
  assert.equal(data.protected, 'true');
  assert.equal(data.body, 'New release');
  assert.equal(data.updateId, notice.id);
  assert.equal(await projectRelease(db, root, item, Date.now()), 0);
});
