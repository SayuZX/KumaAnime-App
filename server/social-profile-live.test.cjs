'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {once, on} = require('node:events');
const {randomUUID} = require('node:crypto');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join, resolve} = require('node:path');
const {createRequire} = require('node:module');
const {DatabaseSync} = require('node:sqlite');
const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
const WS = sdk('faye-websocket');
const emulator = process.env.FIREBASE_AUTH_EMULATOR_HOST;
const isolated = /^127\.0\.0\.1:\d+$/.test(emulator) && process.env.GCLOUD_PROJECT === 'demo-nova-nchat';
const local = {skip: !isolated, timeout: 8000};
const directory = mkdtempSync(join(tmpdir(), 'nova-profile-live-'));
process.env.NOVA_DATABASE = join(directory, 'social.sqlite');
const {db, auth} = sdk('./lib/src/core/firebase.js');
const {gateway} = require('./nchat.cjs');
const {startMembership} = require('./nova-membership.cjs');
const {readData, commitData} = require('./nova-access.cjs');
const {nchatSpace} = sdk('./lib/src/nchat/callables.js');

test.after(async () => {
  await db.terminate();
  rmSync(directory, {recursive: true, force: true});
});

async function member(t) {
  const response = await fetch(`http://${emulator}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo`, {
    method: 'POST', headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({returnSecureToken: true, email: `${randomUUID()}@example.test`, password: randomUUID()}),
  });
  assert.equal(response.status, 200);
  const {idToken, localId: uid} = await response.json();
  t.after(() => auth.deleteUser(uid));
  await db.doc(`users/${uid}`).create({uid, role: 'member', anonymous: false});
  const token = await auth.verifyIdToken(idToken);
  return {uid, idToken, token};
}

async function watch(t, viewer, specs) {
  const {server, stopLive} = gateway({mode: 'active'});
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const ws = new WS.Client(`ws://127.0.0.1:${server.address().port}/v2/live`, null,
    {headers: {Authorization: `Bearer ${viewer.idToken}`}});
  const frames = on(ws, 'message');
  t.after(async () => {
    await frames.return();
    ws.close();
    stopLive();
    await new Promise(resolve => server.close(resolve));
  });
  await once(ws, 'open');
  for (const [index, watch] of specs.entries()) ws.send(JSON.stringify({id: index + 1, watch}));
  const latest = [];
  return async predicate => {
    do {
      const {value: [event]} = await frames.next();
      const frame = JSON.parse(event.data);
      assert.ifError(frame.error);
      latest[frame.id - 1] = frame.result.docs.map(doc => doc.data);
    } while (!predicate(...latest));
    return latest;
  };
}

test('live profile privacy and group, community and channel membership converge after concurrent changes', local, async t => {
  const [owner, viewer] = await Promise.all([member(t), member(t)]);
  const space = (user, action, data) => nchatSpace.run({auth: {uid: user.uid, token: user.token},
    data: {owner: user.uid, action, ...data}});
  const create = kind => space(owner, 'create', {kind, name: `Room ${kind}`, visibility: 'invite'});
  const join = room => space(viewer, 'join', {id: room.id, token: room.privateToken});
  const leave = room => space(viewer, 'leave', {id: room.id});
  const profile = {path: `users/${owner.uid}`};
  const rooms = {path: 'chats', where: [['participants', 'array-contains', viewer.uid]]};
  const privacy = (revision, friendsPrivacy) => commitData(db, owner.token, {writes: [{op: 'set',
    path: `${profile.path}/nchatSettings/account`, data: {version: 1, revision, values: {friendsPrivacy}}}]});
  const [group, community, channel] = await Promise.all(['group', 'community', 'channel'].map(create));
  await Promise.all([join(group), join(community)]);
  const receive = await watch(t, viewer, [profile, rooms]);
  const state = (visible, kinds) => (users, items) => users?.[0]?.profileAccess.friendsPrivacy === visible &&
    items?.length === kinds.length && kinds.every(kind => items.some(item => item.kind === kind &&
      item.participants.includes(owner.uid) && item.participants.includes(viewer.uid)));
  await receive(state(true, ['group', 'community']));
  await Promise.all([leave(group), leave(community), join(channel), privacy(1, 'nobody')]);
  await receive(state(false, ['channel']));
  await assert.rejects(readData(db, viewer.token, {path: `chats/${group.id}`}), {code: 'permission-denied'});
  await Promise.all([join(community), privacy(2, 'everyone')]);
  await receive(state(true, ['channel', 'community']));
  const fresh = await readData(db, viewer.token, rooms);
  assert.deepEqual(fresh.docs.map(doc => doc.path).sort(), [channel, community].map(r => `chats/${r.id}`).sort());
});

test('one profile transaction updates another device and a visitor; privacy reprojects all three slots', local, async t => {
  const [owner, visitor] = await Promise.all([member(t), member(t)]);
  const path = `users/${owner.uid}`;
  const selection = {path: `avatar_decorations/${owner.uid}`};
  await db.doc('app_config/avatar_decorations').set({items: {
    nameplate_ocean: {access: 'free'}, nameplate_sun: {access: 'premium'}, effect_wave: {access: 'free'},
  }});
  const [second, peer] = await Promise.all([watch(t, owner, [selection]), watch(t, visitor, [selection])]);
  const save = profileSelections => commitData(db, owner.token, {writes: [
    {op: 'update', path, data: {profileSelections}},
  ]});
  await save({avatar: 'cat', effect: 'effect_wave', nameplate: 'nameplate_ocean'});
  const visible = rows => rows[0]?.nameplateId === 'nameplate_ocean' && rows[0]?.effectId === 'effect_wave';
  const [mine, theirs] = await Promise.all([second(visible), peer(visible)]);
  assert.deepEqual(mine, theirs);
  await assert.rejects(save({avatar: 'none', nameplate: 'nameplate_sun'}), {code: 'permission-denied'});
  await db.doc(`${path}/blocks/${visitor.uid}`).set({createdAt: Date.now()});
  await peer(rows => rows[0] && !Object.keys(rows[0]).length);
  await db.doc(`${path}/blocks/${visitor.uid}`).delete();
  await peer(visible);
  await save({nameplate: 'none'});
  const cleared = rows => rows[0]?.id === 'cat' && !rows[0].nameplateId && rows[0].effectId === 'effect_wave';
  await Promise.all([second(cleared), peer(cleared)]);
});

test('suspending and deleting the only mutual contact reauthorizes existing profile, frame and message streams', local, async t => {
  const [owner, viewer, contact] = await Promise.all([member(t), member(t), member(t)]);
  const profile = `users/${owner.uid}`;
  const friend = db.doc(`users/${contact.uid}`);
  for (const uid of [owner.uid, viewer.uid]) {
    await db.doc(`users/${uid}/friends/${contact.uid}`).set({status: 'accepted'});
    await friend.collection('friends').doc(uid).set({status: 'accepted'});
  }
  await db.doc(profile).update({avatar: 'picture'});
  await db.doc(`${profile}/nchatSettings/account`).set({values: {avatarPrivacy: 'mutual', friendsPrivacy: 'mutual'}});
  const decoration = `avatar_decorations/${owner.uid}`;
  await db.doc(decoration).set({id: 'cat'});
  const chat = `chats/${owner.uid}_${viewer.uid}`;
  await db.doc(chat).set({kind: 'direct', participants: [owner.uid, viewer.uid]});
  await db.doc(`${chat}/messages/one`).set({senderId: owner.uid, senderAvatar: 'picture', type: 'text', text: 'Hello'});
  const receive = await watch(t, viewer, [{path: profile}, {path: decoration}, {path: `${chat}/messages`}]);
  const state = visible => (profiles, frames, messages) => profiles && frames && messages &&
    profiles[0].profileAccess.friendsPrivacy === visible && profiles[0].avatar === (visible ? 'picture' : undefined) &&
    frames[0].id === (visible ? 'cat' : undefined) && messages[0].senderAvatar === (visible ? 'picture' : undefined);
  await receive(state(true));
  await friend.update({standing: 'suspended'});
  await receive(state(false));
  await friend.update({standing: 'active'});
  await receive(state(true));
  await friend.delete();
  await receive(state(false));
});

test('membership worker retires expiring benefits on an open visitor stream without a profile edit', local, async t => {
  const [owner, viewer] = await Promise.all([member(t), member(t)]);
  const uid = owner.uid;
  const profile = {path: `users/${uid}`};
  const source = join(directory, 'rewards.sqlite');
  const sql = new DatabaseSync(source);
  t.after(() => sql.close());
  sql.exec('CREATE TABLE memberships(uid TEXT PRIMARY KEY, grant_json TEXT NOT NULL)');
  await db.doc(profile.path).update({badges: ['TRANSLATOR']});
  await db.doc('app_config/avatar_decorations').set({membershipSource: 'nova-api'});
  const receive = await watch(t, viewer, [profile]);
  await receive(rows => rows[0].badges.includes('TRANSLATOR'));
  const start = Date.now();
  t.mock.timers.enable({apis: ['Date', 'setTimeout'], now: start});
  sql.prepare('INSERT INTO memberships VALUES(?, ?)').run(uid, JSON.stringify({tierId: 'monthly',
    subscriberRole: 'premium', badgeIds: ['PREMIUM', 'EARLY_ACCESS'], activeUntil: start + 30000,
    featureIds: ['extra'], watchQuotaLimit: 15}));
  const stop = await startMembership(source);
  try {
    const [[active]] = await receive(rows => rows[0].subscriptionActive === true);
    assert.deepEqual(active.subscriptionBadgeIds, ['PREMIUM', 'EARLY_ACCESS']);
    assert.equal(active.subscriberRole, 'premium');
    for (const key of ['subscriptionActiveUntil', 'subscriptionFeatureIds', 'subscriptionWatchQuotaLimit']) {
      assert.equal(active[key], undefined);
    }
    const apply = avatar => commitData(db, owner.token, {writes: [{op: 'update', path: profile.path,
      data: {profileSelections: {avatar}}}]});
    await apply('fire');
    const decoration = db.doc(`avatar_decorations/${uid}`);
    assert.equal((await decoration.get()).get('validUntil').toMillis(), start + 30000);
    t.mock.timers.tick(30000);
    const [[expired]] = await receive(rows => !rows[0].subscriptionActive);
    assert.deepEqual(expired.badges, ['TRANSLATOR']);
    assert.equal(expired.subscriberRole, undefined);
    assert.equal(expired.subscriptionBadgeIds, undefined);
    assert.deepEqual((await db.doc(profile.path).get()).get('subscriptionBadgeIds'), []);
    assert.equal((await decoration.get()).get('id'), 'none');
    await assert.rejects(apply('pearl'), {code: 'permission-denied'});
  } finally {
    stop();
    t.mock.timers.reset();
  }
});
