'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const root = mkdtempSync(join(tmpdir(), 'nova-moderated-content-'));
process.env.NOVA_DATABASE = join(root, 'chat.sqlite');
process.env.NODE_ENV = 'test';
process.env.GCLOUD_PROJECT = 'demo-nova-nchat';
process.env.FIRESTORE_EMULATOR_HOST = '127.0.0.1:1';
process.env.NOVA_NCHAT_OUTBOX = '1';
const {db} = require('../functions/lib/src/core/firebase.js');
const {nchatSpace} = require('../functions/lib/src/nchat/callables.js');
const {Timestamp} = require('./nova-access-common.cjs');
const {readData} = require('./nova-access.cjs');
const {runProfile} = require('./social-profile.cjs');
const {createStanding} = require('./nchat-standing.cjs');
const {messageEvidence, reportEvidence, applyContent, publicPosts} = require('./moderated-content.cjs');

const token = uid => ({uid, firebase: {sign_in_provider: 'password'}});
const report = (uid, id, fields = {}) => nchatSpace.run({auth: {uid, token: token(uid)},
  data: {owner: uid, id, reason: 'Review this', action: 'report', ...fields}});
const records = async uid => (await db.collection('reports').where('reporterId', '==', uid).get()).docs.map(doc => doc.data());
const denied = promise => assert.rejects(promise, {code: 'permission-denied'});
const read = async path => (await db.doc(path).get()).data();
const create = (path, data) => db.doc(path).create(data);
const at = 1700000000000;
const createdAt = Timestamp.fromMillis(at);
const user = (uid, fields = {}) => create(`users/${uid}`, {uid, username: uid, role: 'member', anonymous: false, ...fields});
const inScope = (uid, handler, actor = 'staff') => db.runTransaction(async tx => handler({
  db, tx, actor, uid, now: Date.now(), profile: (await tx.get(db.doc(`users/${uid}`))).data(),
}));
const evidence = row => inScope(row.target || 'staff', ctx => reportEvidence(ctx, row));
const chatAction = (roomId, operation, actor = 'staff', uid = 'author', messageId = 'current') => inScope(uid, async ctx => {
  const data = {roomId, messageId, operation};
  const source = await messageEvidence(ctx, data);
  return applyContent(ctx, data, source);
}, actor);
const room = {kind: 'group', participants: ['author', 'staff', 'reader'], moderators: ['staff'], visibility: 'private'};
const message = {senderId: 'author', type: 'text', text: 'Reported text', createdAt};

test.before(async () => {
  await user('staff', {role: 'moderator'});
  await user('author');
  await user('reader');
});
test.after(async () => {
  await db.terminate();
  rmSync(root, {recursive: true, force: true});
});

test('a DM report freezes just the participant-visible message, not the reply, file URL, voters or client-supplied identity', async () => {
  const id = 'author_reader';
  const path = `chats/${id}/messages/original`;
  await create(`chats/${id}`, {kind: 'direct', participants: ['author', 'reader']});
  await create(path, {...message, type: 'image', replyPreview: 'unreported body', mediaUrl: 'https://cdn.example/private',
    reactions: {like: ['other']}, pollVotes: {other: ['1']}, forwardedFrom: 'someone'});
  await denied(report('staff', id, {msgId: 'original'}));
  await denied(report('reader', id, {owner: 'staff', msgId: 'original'}));
  await denied(report('reader', id, {target: 'staff', msgId: 'original'}));
  await denied(report('author', id, {msgId: 'original'}));
  await denied(chatAction(id, 'deleteEveryone', 'staff', 'author', 'original'));
  const revision = (await read('nchat_meta/moderation'))?.revision ?? 0;
  await report('reader', id, {msgId: 'original', reporterId: 'staff', source: {text: 'forged'}, status: 'resolved'});
  const [row] = await records('reader');
  assert.equal(row.target, 'author');
  assert.equal(row.status, 'pending');
  assert.equal(row.createdAt instanceof Timestamp, true);
  assert.equal((await read('nchat_meta/moderation')).revision, revision + 1);
  assert.deepEqual(row.source, {type: 'message', roomId: id, messageId: 'original', text: '[image]\nReported text', createdAt: at});
  const {source, ...legacy} = row;
  assert.deepEqual(await evidence(legacy), source);
  for (const override of [{target: 'staff'}, {reporterId: 'staff'}, {convId: 'wrong'}, {msgId: '../../users/staff'}]) {
    assert.equal(await evidence({...legacy, ...override}), null);
  }
  await db.doc(path).update({text: 'replaced after reporting', edited: true});
  assert.equal(await evidence({...legacy, createdAt}), null);
  await db.doc(path).update({hiddenFor: ['reader']});
  await denied(report('reader', id, {msgId: 'original'}));
  assert.equal(await evidence(legacy), null);
  await db.doc(path).delete();
  assert.deepEqual(await evidence(row), source);
  assert.equal(await evidence({...row, msgId: 'different'}), null);
  await denied(readData(db, token('reader'), {path: 'reports'}));
});

test('room scope requires local authority over this author now; stale visibility, rank, clans and forged IDs fail', async () => {
  const ref = db.doc('chats/restricted');
  const msg = ref.collection('messages').doc('current');
  await ref.create(room);
  await msg.create(message);
  await denied(chatAction(ref.id, 'deleteEveryone', 'reader'));
  await denied(chatAction(ref.id, 'deleteEveryone', 'staff', 'reader'));
  await denied(chatAction(ref.id, 'deleteMessage', 'staff', 'staff'));
  await assert.rejects(chatAction(ref.id, 'deleteMessage', 'staff', 'author', 'bad/segment'), {code: 'invalid-argument'});
  for (const patch of [
    {participants: ['author', 'reader']}, {participants: ['reader', 'staff']}, {clanId: 'clan'}, {admins: ['author']},
    {moderators: ['author', 'staff']}, {mutedMembers: ['staff']}, {clearedAt: {staff: createdAt}},
    {kind: 'direct'}, {kind: 'support'}, {deletedAt: createdAt},
  ]) {
    await ref.set({...room, ...patch});
    await denied(chatAction(ref.id, 'removeMember'));
  }
  await ref.set(room);
  for (const patch of [{deleted: true}, {hiddenFor: ['staff']}, {expiresAt: createdAt}]) {
    await msg.set({...message, ...patch});
    await denied(chatAction(ref.id, 'deleteMessage'));
    await denied(report('staff', ref.id, {msgId: 'current'}));
  }
  await msg.set(message);
  await ref.update({clearedAt: {reader: createdAt}});
  await denied(report('reader', ref.id, {msgId: 'current'}));
  await denied(inScope('author', ctx => applyContent(ctx, {operation: 'deleteEveryone', roomId: ref.id, messageId: msg.id},
    {type: 'message', roomId: ref.id, messageId: msg.id})));
  assert.equal((await msg.get()).get('text'), message.text);
});

test('hide only affects the moderator preview and unread count; delete for everyone clears shared state and blocks replay', async () => {
  for (const operation of ['deleteMessage', 'deleteEveryone']) {
    const ref = db.doc(`chats/${operation}`);
    const msg = ref.collection('messages').doc('current');
    const origin = ref.collection('forwardOrigins').doc(msg.id);
    await ref.create({...room, lastMessageId: msg.id, lastMessage: message.text, lastMessageAt: createdAt,
      pinnedMessageIds: ['other', msg.id], lastMentions: ['reader'], unread: {staff: 1, reader: 2}});
    await msg.create({...message, clientMessageId: 'origin', forwardedFrom: 'old'});
    await origin.create({source: 'private'});
    assert.deepEqual(await chatAction(ref.id, operation), {type: 'message', roomId: ref.id, messageId: msg.id,
      text: message.text, createdAt: at});
    const updated = (await ref.get()).data();
    const view = async uid => (await readData(db, token(uid), {path: ref.path})).docs[0].data.lastMessage;
    assert.equal(await view('staff'), '');
    if (operation === 'deleteMessage') {
      assert.deepEqual((await msg.get()).get('hiddenFor'), ['staff']);
      assert.deepEqual(updated.unread, {staff: 0, reader: 2});
      assert.equal(await view('reader'), message.text);
      assert.equal((await origin.get()).exists, true);
    } else {
      assert.equal((await msg.get()).exists, false);
      assert.equal((await origin.get()).exists, false);
      assert.equal((await ref.collection('removedMessages').doc(msg.id).get()).exists, true);
      assert.equal(await view('reader'), '');
      assert.deepEqual(updated.unread, {staff: 0, reader: 1});
      assert.deepEqual(updated.pinnedMessageIds, ['other']);
      assert.deepEqual(updated.lastMentions, []);
    }
  }
});

test('a locally granted moderator removes a real channel member, role state and stale invitation without dropping legacy audience', async () => {
  const ref = db.doc('chats/channel');
  const invite = db.doc('users/author/spaceInvites/channel');
  await ref.create({...room, kind: 'channel', name: 'News', visibility: 'public', subscriberCount: 5000, moderators: [],
    memberRoles: {author: 'viewer', staff: 'helper'}, customRoles: {helper: {permissions: ['moderate']}},
    restrictedUntil: {author: 9}, unread: {author: 5, reader: 3}, typing: {author: true}});
  await ref.collection('messages').doc('current').create(message);
  await invite.create({uid: 'author'});
  await chatAction(ref.id, 'removeMember');
  const after = (await ref.get()).data();
  assert.deepEqual(after.participants, ['staff', 'reader']);
  assert.deepEqual(after.memberRoles, {staff: 'helper'});
  assert.deepEqual(after.unread, {reader: 3});
  assert.deepEqual(after.restrictedUntil, {});
  assert.equal(after.subscriberCount, 4999);
  assert.equal((await read('nchat_directory/channel')).subscriberCount, 4999);
  assert.equal((await invite.get()).exists, false);
  await denied(readData(db, token('author'), {path: ref.path}));
});

test('community Board reports bind the actual post or comment and only a matching post can be removed', async () => {
  await user('boardReader');
  const id = 'community';
  const postId = 'p'.repeat(20);
  const commentId = 'c'.repeat(20);
  const parent = `chats/${id}/board/${postId}`;
  const child = `${parent}/comments/${commentId}`;
  await create(`chats/${id}`, {kind: 'community', visibility: 'private', participants: ['author', 'reader', 'boardReader']});
  await create(parent, {kind: 'post', uid: 'author', body: 'parent content', createdAt});
  await create(child, {uid: 'reader', body: 'reply content', createdAt});
  await create(`${parent}/responses/reader`, {reaction: 'like'});
  await create(`${child}/responses/author`, {reaction: 'like'});
  await denied(report('staff', id, {postId, commentId}));
  await denied(report('boardReader', id, {postId, commentId, target: 'author'}));
  await denied(report('boardReader', id, {postId, commentId: 'missing'}));
  await report('boardReader', id, {postId});
  await report('boardReader', id, {postId, commentId});
  const rows = await records('boardReader');
  const post = rows.find(row => row.type === 'board_post');
  const comment = rows.find(row => row.type === 'board_comment');
  assert.equal(post.target, 'author');
  assert.equal(comment.target, 'reader');
  assert.deepEqual(await evidence(comment), {type: 'board_comment', roomId: id, postId, text: 'reply content', createdAt: at});
  const legacy = {type: 'member', target: 'reader', reporterId: 'boardReader', convId: id, msgId: '',
    reason: `board/${postId}/${commentId}: spam`, createdAt};
  assert.deepEqual(await evidence(legacy), comment.source);
  assert.equal(await evidence({...legacy, target: 'author'}), null);
  const erase = (row, target, item = postId) => inScope(target, async ctx => applyContent(ctx,
    {operation: 'removePost', reportId: 'claimed', postId: item}, await reportEvidence(ctx, row)));
  await denied(erase(comment, 'reader'));
  await denied(erase(post, 'reader'));
  await denied(erase(post, 'author', 'unrelated'));
  assert.deepEqual(await erase(post, 'author'), post.source);
  for (const path of [parent, child, `${parent}/responses/reader`, `${child}/responses/author`]) assert.equal(await read(path), undefined);
  assert.deepEqual(await evidence(comment), comment.source);
  await denied(erase(post, 'author'));
});

test('profile comments never attach the parent; immutable reported posts survive privacy changes without exposing edits', async () => {
  await user('writer');
  await user('visitor');
  const invoke = (owner, action, data) => runProfile(db, token(owner), {uid: 'writer', action, owner, ...data});
  const draft = {privacy: 'public', body: 'Original post', shared: null, media: {kind: 'image', url: 'https://ucarecdn.com/photo'}, pinned: false};
  const entry = await invoke('writer', 'savePost', draft);
  const {id} = entry;
  const comment = await invoke('visitor', 'comment', {id, body: 'Just this reply'});
  const input = {id, target: 'unrelated', reason: 'Report text'};
  await invoke('writer', 'reportComment', {...input, commentId: comment.id});
  await invoke('visitor', 'reportPost', input);
  const revision = (await read('nchat_meta/moderation')).revision;
  await invoke('visitor', 'reportPost', input);
  assert.equal((await read('nchat_meta/moderation')).revision, revision);
  const [reported] = await records('visitor');
  const [reply] = await records('writer');
  assert.equal(reported.target, 'writer');
  assert.equal(reply.target, 'visitor');
  assert.equal((await evidence(reply)).text, 'Just this reply');
  assert.equal(reported.source.text, '[image]\nOriginal post');
  const {source, ...legacy} = reported;
  assert.deepEqual(await evidence(legacy), source);
  await invoke('writer', 'savePost', {...entry, ...draft, body: 'Hidden update', privacy: 'private'});
  await denied(invoke('visitor', 'reportPost', input));
  assert.equal(await evidence(legacy), null);
  assert.deepEqual(await evidence(reported), source);
  const remove = {operation: 'removePost', postId: id};
  await denied(inScope('writer', ctx => applyContent(ctx, remove, null)));
  const erase = () => inScope('writer', ctx => applyContent(ctx, {...remove, reportId: 'reported'}, source));
  assert.deepEqual(await erase(), source);
  assert.equal(await read(`users/writer/profileBoard/${id}/comments/${comment.id}`), undefined);
  await create(`users/writer/profileBoard/${id}`, {createdAt: at, body: 'Replacement', privacy: 'private'});
  await denied(erase());
});

test('public-post pages use a stable tie-breaker, respect account privacy and never expose a private or unrelated post', async () => {
  await user('publisher');
  const path = 'users/publisher/profileBoard';
  const batch = db.batch();
  for (let i = 0; i < 28; i++) batch.create(db.doc(`${path}/${String(i).padStart(20, '0')}`),
    {createdAt: at, body: `entry-${i}`, privacy: i === 0 ? 'friends' : 'public'});
  await batch.commit();
  const list = cursor => inScope('publisher', ctx => publicPosts(ctx, {cursor}));
  const first = await list();
  assert.ok(first.next);
  const postId = first.rows.at(-1).id;
  await inScope('publisher', ctx => applyContent(ctx, {operation: 'removePost', postId}, null));
  const second = await list(first.next);
  assert.equal(second.next, null);
  const names = [...first.rows, ...second.rows].map(row => row.text);
  assert.deepEqual(names, Array.from({length: 27}, (_, i) => `entry-${27 - i}`));
  await assert.rejects(list('../private/board'), {code: 'invalid-argument'});
  const settings = db.doc('users/publisher/nchatSettings/account');
  await settings.create({values: {boardPrivacy: 'friends', alwaysAllow: ['staff']}});
  assert.deepEqual(await list(), {rows: [], next: null});
  await denied(inScope('publisher', ctx => applyContent(ctx, {operation: 'removePost', postId: first.rows[0].id}, null)));
  await settings.delete();
  await create('users/staff/blocks/publisher', {});
  assert.deepEqual(await list(), {rows: [], next: null});
});

test('a global moderator can act on a claimed report without joining the room; a local room owner cannot use the staff API', async () => {
  const standing = createStanding(() => Date.now());
  const call = (uid, action, fields) => standing.run({auth: {uid, token: token(uid)}, data: {owner: uid, action, ...fields}});
  const roomId = 'reportedCommunity';
  const postId = 'reviewable';
  const path = `chats/${roomId}/board/${postId}`;
  await user('owner');
  await user('poster');
  await create(`chats/${roomId}`, {kind: 'community', ownerId: 'owner', participants: ['owner', 'poster']});
  await create(path, {kind: 'post', uid: 'poster', body: 'Reported post', createdAt});
  await report('owner', roomId, {postId});
  const input = {operation: 'removePost', targetUid: 'poster', reason: 'spam', postId, requestId: 'a'.repeat(32)};
  await denied(call('owner', 'work', {queue: 'pending'}));
  await denied(call('owner', 'moderate', input));
  const queue = await call('staff', 'work', {queue: 'pending', targetUid: 'poster'});
  assert.equal(queue.rows[0].source.text, 'Reported post');
  const id = queue.rows[0].id;
  const action = {...input, reportId: id};
  await denied(call('staff', 'moderate', action));
  await call('staff', 'decide', {decision: 'claim', id, reason: 'Reviewing the reported item'});
  const result = await call('staff', 'moderate', action);
  assert.deepEqual(await call('staff', 'moderate', action), result);
  assert.equal(await read(path), undefined);
  const item = await read(`reports/${id}`);
  assert.equal(item.status, 'resolved');
  assert.equal(item.source.text, 'Reported post');
  const history = await call('staff', 'work', {queue: 'history', targetUid: 'poster'});
  assert.deepEqual(history.rows.find(row => row.operation === 'removePost').source, item.source);
});

test('profile cleanup clears canonical and legacy aliases, preserves the handle and refreshes rank cards', async () => {
  const original = {photoURL: 'old', avatarUrl: 'old', avatar: 'old', bannerUrl: 'old', banner: 'old', bannerSeed: 15,
    displayName: 'old', nickname: 'old', bio: 'old', aboutMe: 'old', countryCode: 'ID'};
  await user('profile', original);
  for (const operation of ['resetAvatar', 'resetName', 'resetBanner', 'removeBio']) {
    await inScope('profile', ctx => applyContent(ctx, {operation}, null));
  }
  const after = await read('users/profile');
  for (const key of ['photoURL', 'avatarUrl', 'avatar', 'bannerUrl', 'banner', 'bio', 'aboutMe']) assert.equal(after[key], '');
  assert.equal(after.bannerSeed, 0);
  assert.equal(after.username, 'profile');
  assert.equal(after.displayName, after.username);
  assert.equal(after.nickname, after.username);
  assert.equal(after.countryCode, 'ID');
  assert.ok((await read('nchat_meta/rank_user')).updatedAt instanceof Timestamp);
});

test('clan, room and member reports contain public identity only and never attribute a clan to a forged user', async () => {
  await user('bystander');
  await create('clans/guild', {name: 'Public name', motto: 'Public motto', privateToken: 'secret', createdAt});
  await create('chats/reportable', {kind: 'group', name: 'Space', lastMessage: 'Private conversation',
    participants: ['bystander', 'author'], createdAt});
  await assert.rejects(report('bystander', 'guild', {action: 'reportClan', target: 'author'}),
    {code: 'invalid-argument', message: 'invalid_report'});
  await report('bystander', 'guild', {action: 'reportClan', details: 'only a description'});
  await report('bystander', 'reportable');
  await report('bystander', 'author_bystander', {msgId: 'user_author'});
  await denied(report('bystander', 'wrong', {msgId: 'user_author'}));
  const rows = await records('bystander');
  const clan = rows.find(row => row.type === 'clan');
  assert.equal(clan.target, '');
  assert.deepEqual(await evidence(clan), {type: 'clan', text: 'Public name\nPublic motto', createdAt: at});
  assert.deepEqual(await evidence(rows.find(row => row.type === 'room')), {type: 'room', roomId: 'reportable', text: 'Space', createdAt: at});
  assert.equal((await evidence(rows.find(row => row.type === 'member'))).text, 'author');
});
