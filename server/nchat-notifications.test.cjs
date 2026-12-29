'use strict';

const assert = require('node:assert/strict');
const {createRequire} = require('node:module');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join, resolve} = require('node:path');
const {test} = require('node:test');

// A real SQLite store with no device targets. There is no FCM transport or
// external project access in this test, even when run outside the emulator.
test('VPS projects replies, reactions and mentions once; private previews and revoked invitations stay out of the inbox', async t => {
  const dir = mkdtempSync(join(tmpdir(), 'nchat-alerts-'));
  process.env.NOVA_DATABASE = join(dir, 'notifications.sqlite');
  process.env.FIRESTORE_EMULATOR_HOST = '127.0.0.1:1';
  process.env.GCLOUD_PROJECT = 'demo-nova-nchat';
  process.env.NODE_ENV = 'test';
  const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
  const {db} = sdk('./lib/src/core/firebase.js');
  t.after(async () => { await db.terminate(); rmSync(dir, {recursive: true}); });
  const {FieldValue} = sdk('firebase-admin/firestore');
  const {dispatchChatMessage, dispatchReaction} = sdk('./lib/src/notifications/messageNotifications.js');
  const {dispatchFriend} = sdk('./lib/src/nchat/notifications.js');
  const {unreadBadge} = sdk('./lib/src/notifications/center.js');
  const owner = db.doc('users/owner');
  const inbox = owner.collection('notifications');
  const room = db.doc('chats/reader');
  const messages = room.collection('messages');
  const time = FieldValue.serverTimestamp();
  await owner.create({username: 'reader', nchatPrefs: {messagePreview: false}});
  await db.doc('users/actor').create({nickname: 'Someone'});
  await room.create({participants: ['owner', 'actor'], unread: {owner: 2}, kind: 'group', name: 'Private'});
  const reply = messages.doc('reply');
  await reply.create({senderId: 'actor', replyToId: 'prior', replySenderId: 'owner', text: 'Private body', createdAt: time});
  await dispatchChatMessage(await reply.get());
  const notice = (await inbox.get()).docs[0];
  assert.equal(notice.get('kind'), 'reply');
  assert.equal(notice.get('payload').messageId, 'reply');
  assert.ok(!JSON.stringify(notice.data()).includes('Private'));
  await notice.ref.update({read: true});
  await dispatchChatMessage(await reply.get());
  assert.equal((await notice.ref.get()).get('read'), true);
  assert.equal(await unreadBadge('owner', true), 2);
  assert.equal(await unreadBadge('owner', false), 0);

  const mention = messages.doc('mention');
  await mention.create({senderId: 'actor', text: 'Hello @READER.', createdAt: time});
  await dispatchChatMessage(await mention.get());
  const reacted = messages.doc('prior');
  await reacted.create({senderId: 'owner', createdAt: time});
  await reacted.update({reactions: {like: ['actor']}});
  const snap = await reacted.get();
  await dispatchReaction(snap, snap.updateTime, 'actor');
  await dispatchReaction(snap, snap.updateTime, 'actor');
  const friendship = owner.collection('friends').doc('actor');
  await friendship.create({status: 'incoming'});
  const invite = await friendship.get();
  await friendship.update({status: 'accepted'});
  await dispatchFriend(friendship, invite.updateTime);
  await owner.collection('blocks').doc('actor').create({createdAt: time});
  const blocked = messages.doc('blocked');
  await blocked.create({senderId: 'actor', text: '@reader', createdAt: time});
  await dispatchChatMessage(await blocked.get());
  assert.deepEqual((await inbox.get()).docs.map(d => d.get('kind')).sort(), ['mention', 'reaction', 'reply']);
});
