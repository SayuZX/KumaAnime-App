'use strict';

const {test, after} = require('node:test');
const assert = require('node:assert/strict');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const {openStore} = require('./nova-store.cjs');
const dir = mkdtempSync(join(tmpdir(), 'nova-friends-'));
const path = join(dir, 'friends.sqlite');
process.env.NOVA_DATABASE = path;
const {runProfile} = require('./social-profile.cjs');
const {commitData} = require('./nova-access.cjs');
const {db} = require('../functions/lib/src/core/firebase.js');
const {friendshipChange, friendshipDiscover} = require('../functions/lib/src/friends/callables.js');

after(async () => {
  await db.terminate();
  rmSync(dir, {recursive: true, force: true});
});

const request = (uid, fields) => ({auth: {uid, token: {firebase: {sign_in_provider: 'password'}}}, data: {owner: uid, ...fields}});
const change = (uid, peer, action) => friendshipChange.run(request(uid, {peer, action}));
const discover = async (uid, mode, fields = {}) => (await friendshipDiscover.run(request(uid, {mode, ...fields}))).items;
const seed = (...ids) => Promise.all(ids.map(uid => db.doc(`users/${uid}`).set({
  uid, displayName: uid, username: uid.toLowerCase(), role: 'member', anonymous: false, avatar: `https://example.org/${uid}`,
})));

test('crossed invitations settle once, survive a fresh SQLite reader and disappear on block', async () => {
  await seed('Alice', 'Bob');
  await assert.rejects(change('Alice', 'Alice', 'send'), /invalid_friend/);
  const race = await Promise.allSettled([change('Alice', 'Bob', 'send'), change('Bob', 'Alice', 'send')]);
  assert.equal(race.filter(row => row.status === 'fulfilled').length, 1);
  const [sender, recipient] = race[0].status === 'fulfilled' ? ['Alice', 'Bob'] : ['Bob', 'Alice'];
  await change(recipient, sender, 'accept');
  const revision = async uid => (await db.doc(`users/${uid}`).get()).get('socialRevision');
  const accepted = await revision(sender);
  assert.ok(accepted);
  assert.deepEqual(await revision(recipient), accepted);
  const reopened = openStore(path);
  try {
    for (const [owner, peer] of [['Alice', 'Bob'], ['Bob', 'Alice']]) {
      assert.equal((await reopened.doc(`users/${owner}/friends/${peer}`).get()).get('status'), 'accepted');
    }
  } finally {
    await reopened.terminate();
  }
  assert.equal((await discover('Bob', 'search', {query: '@alice'}))[0].status, 'accepted');
  await change('Alice', 'Bob', 'block');
  assert.notDeepEqual(await revision(sender), accepted);
  assert.deepEqual(await revision(sender), await revision(recipient));
  for (const [owner, peer] of [['Alice', 'Bob'], ['Bob', 'Alice']]) {
    assert.equal((await db.doc(`users/${owner}/friends/${peer}`).get()).exists, false);
    assert.deepEqual(await discover(owner, 'search', {query: peer}), []);
    await assert.rejects(change(owner, peer, 'send'), /friend_unavailable/);
  }
  await change('Alice', 'Bob', 'unblock');
  await assert.rejects(change(sender, recipient, 'send'), /friend_cooldown/);
});

test('suggestions respect both friend lists, invitation opt-out and changed mutual avatar visibility', async () => {
  await seed('Dara', 'Eka', 'Fira');
  await change('Dara', 'Eka', 'send');
  await change('Eka', 'Dara', 'accept');
  await change('Fira', 'Eka', 'send');
  await change('Eka', 'Fira', 'accept');
  const suggest = async () => (await discover('Dara', 'suggest')).find(row => row.uid === 'Fira');
  const set = (uid, values) => db.doc(`users/${uid}/nchatSettings/account`).set({values});
  assert.equal((await suggest()).knownBy, 'Eka');
  await db.doc('users/Eka').update({displayName: 'Eka Rose'});
  assert.equal((await suggest()).knownBy, 'Eka Rose');
  await set('Eka', {friendsPrivacy: 'nobody', avatarPrivacy: 'nobody'});
  assert.equal((await suggest()).knownBy, '');
  const [mutual] = await discover('Dara', 'mutual', {peer: 'Fira'});
  assert.equal(mutual.uid, 'Eka');
  assert.equal(mutual.avatar, '');
  await set('Eka', {});
  await set('Fira', {friendsPrivacy: 'nobody'});
  assert.equal((await suggest()).knownBy, '');
  assert.deepEqual(await discover('Dara', 'mutual', {peer: 'Fira'}), []);
  await set('Fira', {friendPrivacy: 'nobody'});
  assert.equal(await suggest(), undefined);
  await assert.rejects(change('Dara', 'Fira', 'send'), /friend_unavailable/);
});

test('profile and discovery drop stale reverse edges, revoked access and concurrently removed contacts', async () => {
  const [viewer, peer, contact, replacement] = ['Wren', 'Nora', 'Jade', 'Kai'];
  await seed(viewer, peer, contact, replacement);
  const connect = async (sender, receiver) => {
    await change(sender, receiver, 'send');
    await change(receiver, sender, 'accept');
  };
  const claims = uid => ({uid, firebase: {sign_in_provider: 'password'}});
  const profile = async store => (await runProfile(store, claims(viewer), {
    owner: viewer, uid: peer, action: 'mutual',
  })).items;
  const discovery = async () => (await discover(viewer, 'mutual', {peer})).map(item => item.uid);
  const privacy = (revision, friendsPrivacy) => commitData(db, claims(peer), {writes: [{op: 'set',
    path: `users/${peer}/nchatSettings/account`, data: {version: 1, revision, values: {friendsPrivacy}}}]});
  await connect(contact, viewer);
  await connect(peer, contact);
  await connect(viewer, replacement);
  assert.deepEqual(await profile(db), [contact]);
  assert.deepEqual(await discovery(), [contact]);
  const reverse = db.doc(`users/${contact}/friends/${viewer}`);
  const original = (await reverse.get()).data();
  await reverse.delete();
  assert.deepEqual(await profile(db), []);
  assert.deepEqual(await discovery(), []);
  await reverse.set(original);
  await Promise.all([change(peer, contact, 'remove'), privacy(1, 'nobody'), connect(replacement, peer)]);
  await assert.rejects(profile(db), {code: 'permission-denied'});
  assert.deepEqual(await discovery(), []);
  await privacy(2, 'everyone');
  const reopened = openStore(path);
  try {
    assert.deepEqual(await profile(reopened), [replacement]);
    assert.deepEqual(await discovery(), [replacement]);
    await change(replacement, viewer, 'block');
    assert.deepEqual(await profile(reopened), []);
    assert.deepEqual(await discovery(), []);
  } finally {
    await reopened.terminate();
  }
});
