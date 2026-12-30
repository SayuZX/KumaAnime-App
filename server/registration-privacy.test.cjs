'use strict';

const {test} = require('node:test');
const assert = require('node:assert/strict');
const {mkdtempSync, rmSync} = require('node:fs');
const {join} = require('node:path');
const {tmpdir} = require('node:os');
const {openStore} = require('./nova-store.cjs');
const {commitData, readData} = require('./nova-access.cjs');
const {mayAccess} = require('./nchat-privacy.cjs');
const {registrationPrivacyDefaults} = require('./nchat-settings.cjs');

async function fixture(t) {
  const directory = mkdtempSync(join(tmpdir(), 'nova-registration-privacy-'));
  const db = openStore(join(directory, 'test.sqlite'));
  t.after(async () => {
    await db.terminate();
    rmSync(directory, {recursive: true, force: true});
  });
  const owner = {uid: 'nova', email: 'nova@example.test', firebase: {sign_in_provider: 'password'}};
  const viewer = {uid: 'reader', firebase: {sign_in_provider: 'password'}};
  const profile = db.doc('users/nova');
  const settings = db.doc('users/nova/nchatSettings/account');
  await profile.set({uid: owner.uid, role: 'guest', anonymous: true, edition: 'Guest', status: 'Unverified',
    permissions: [], badges: [], avatar: 'private-photo', bio: 'private-bio', online: true});
  await db.doc('users/reader').set({uid: viewer.uid, role: 'member', anonymous: false});
  const upgrade = (data = {}) => commitData(db, owner, {writes: [{op: 'update', path: profile.path,
    data: {anonymous: false, role: 'member', edition: 'Member', email: owner.email, provider: 'password',
      badges: ['MEMBER'], ...data}}]});
  const view = async () => (await readData(db, viewer, {path: profile.path})).docs[0].data;
  const permitted = key => db.runTransaction(tx => mayAccess(tx, db, owner.uid, viewer.uid, key));
  return {db, owner, profile, settings, upgrade, view, permitted};
}

test('upgrading a guest publishes one private profile and no partial defaults on failed validation', async t => {
  const {db, owner, profile, settings, upgrade, view, permitted} = await fixture(t);
  await assert.rejects(upgrade({username: 'not_reserved'}));
  assert.equal((await settings.get()).exists, false);
  assert.equal((await profile.get()).get('anonymous'), true);
  await upgrade();
  const saved = (await settings.get()).data();
  assert.equal(saved.values.sendReadReceipts, false);
  assert.equal((await profile.get()).get('nchatPrefs.sendReadReceipts'), false);
  assert.equal(await permitted('messagePrivacy'), false);
  assert.equal(await permitted('friendPrivacy'), false);
  const stranger = await view();
  for (const field of ['avatar', 'bio', 'online', 'lastSeen']) assert.equal(stranger[field], undefined);
  await db.doc('users/nova/friends/reader').set({status: 'accepted'});
  assert.equal(await permitted('messagePrivacy'), true);
  assert.equal((await view()).bio, 'private-bio');
  assert.equal((await view()).online, undefined);
  await commitData(db, owner, {writes: [{op: 'set', path: settings.path,
    data: {version: 1, revision: saved.revision + 1, values: {
      messagePrivacy: 'nobody', friendPrivacy: 'everyone', bioPrivacy: 'nobody', sendReadReceipts: true,
    }}}]});
  assert.equal(await permitted('messagePrivacy'), false);
  assert.equal(await permitted('friendPrivacy'), true);
  assert.equal((await view()).bio, undefined);
  assert.equal((await profile.get()).get('nchatPrefs.sendReadReceipts'), true);
});

test('onboarding cannot skip privacy or replace the record while confirming it', async t => {
  const {db, owner, profile, settings, upgrade} = await fixture(t);
  await upgrade();
  await profile.update({username: 'nova_reader', chatPolicyVersion: 2, nchatSetup: 'privacy'});
  await settings.set({version: 1, revision: 1, values: {sendReadReceipts: false}});
  const advance = {op: 'update', path: profile.path, data: {nchatSetup: 'restore'}};
  const save = {op: 'set', path: settings.path, data: {
    version: 1, revision: 2, values: {...registrationPrivacyDefaults, friendPrivacy: 'nobody'},
  }};
  await assert.rejects(commitData(db, owner, {writes: [advance]}), {code: 'permission-denied'});
  await assert.rejects(commitData(db, owner, {writes: [save, advance]}), {code: 'permission-denied'});
  assert.equal((await profile.get()).get('nchatSetup'), 'privacy');
  await commitData(db, owner, {writes: [save]});
  await commitData(db, owner, {writes: [advance]});
  assert.equal((await profile.get()).get('nchatSetup'), 'restore');
  assert.equal((await settings.get()).get('values.friendPrivacy'), 'nobody');
});

test('inline activation requires prior acceptance, preserves legacy choices and is safe to retry', async t => {
  const {db, owner, profile, settings, upgrade} = await fixture(t);
  await upgrade();
  const activate = (patch = {}) => commitData(db, owner, {writes: [{op: 'update', path: profile.path,
    data: {activateChat: true, nchatSetup: 'complete', ...patch}}]});
  await profile.update({username: 'nova_reader', nchatSetup: 'profile'});
  await assert.rejects(activate(), {code: 'permission-denied'});
  await profile.update({chatPolicyVersion: 2, username: ''});
  await assert.rejects(activate(), {code: 'permission-denied'});
  await profile.update({username: 'nova_reader'});
  await assert.rejects(activate({role: 'owner'}), {code: 'permission-denied'});
  await settings.set({version: 1, revision: 7, values: {avatarPrivacy: 'nobody', neverAllow: ['blocked']}});
  await activate();
  await activate();
  const saved = (await settings.get()).data();
  assert.equal(saved.revision, 8);
  assert.deepEqual(saved.values, {...registrationPrivacyDefaults, avatarPrivacy: 'nobody', neverAllow: ['blocked']});
  assert.equal((await profile.get()).get('nchatSetup'), 'complete');
  assert.equal((await profile.get()).get('activateChat'), undefined);
  await profile.update({nchatSetup: 'privacy'});
  await assert.rejects(activate(), {code: 'permission-denied'});
});

test('an interrupted upgrade cannot replace an existing privacy revision or exception list', async t => {
  const {settings, upgrade, permitted} = await fixture(t);
  const previous = {version: 1, revision: 12, values: {
    avatarPrivacy: 'selected', selected: ['reader'], messagePrivacy: 'nobody',
    sendReadReceipts: false, neverAllow: ['blocked'],
  }};
  await settings.set(previous);
  await upgrade();
  assert.deepEqual((await settings.get()).data(), previous);
  assert.equal(await permitted('avatarPrivacy'), true);
  assert.equal(await permitted('messagePrivacy'), false);
});
