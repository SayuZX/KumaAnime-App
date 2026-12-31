'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const {openStore} = require('./nova-store.cjs');
const {readData, commitData, lookupEmail} = require('./nova-access.cjs');
const {Timestamp} = require('./nova-access-common.cjs');

const claims = uid => ({uid, email: `${uid}@example.test`, firebase: {sign_in_provider: 'password'}});
const alice = claims('alice');
const bob = claims('bob');
const visitor = {...claims('visitor'), firebase: {sign_in_provider: 'anonymous'}};
const now = {$op: 'now'};
const time = {$time: [1700000000, 123456000]};
const set = (path, data) => ({op: 'set', path, data});
const merge = (path, data) => ({...set(path, data), merge: true});
const update = (path, data) => ({op: 'update', path, data});
const remove = path => ({op: 'delete', path});
const denied = promise => assert.rejects(promise, {code: 'permission-denied'});
const guest = uid => ({uid, anonymous: true, role: 'guest', edition: 'Guest', status: 'Unverified', email: '', username: '',
  badge: '', badges: [], permissions: [], createdAt: now, updatedAt: now, nickname: 'Otaku', avatarDecorationId: 'none',
  profileEffect: {seconds: 3, intensity: 1, reducedMotion: false, parallax: true, keepFrame: true}});
const claim = (uid, username) => set(`usernames/${username}`, {uid, username, createdAt: now});
const upgrade = (actor, username) => update(`users/${actor.uid}`, {anonymous: false, role: 'member', edition: 'Member',
  email: actor.email, provider: 'password', badges: ['MEMBER'], username, updatedAt: now});
const member = (uid, data = {}) => ({role: 'member', anonymous: false, nickname: uid, uid, ...data});
const room = {kind: 'direct', participants: ['alice', 'bob'], lastMessage: '', lastMessageType: '', lastSenderId: '',
  lastMessageAt: now, unread: {alice: 0, bob: 0}, pinnedMessageIds: [], hiddenFor: []};

function setup(t) {
  const dir = mkdtempSync(join(tmpdir(), 'nova-access-'));
  const db = openStore(join(dir, 'test.sqlite'));
  t.after(async () => {
    await db.terminate();
    rmSync(dir, {recursive: true, force: true});
  });
  const seed = (path, data) => db.doc(path).set(data);
  const read = (path, query = {}, actor = alice) => readData(db, actor, {path, ...query});
  const get = async (path, actor = alice) => (await read(path, {}, actor)).docs[0];
  const commit = (actor, writes, reads) => commitData(db, actor, reads ? {writes, reads} : {writes});
  return {db, seed, read, get, commit};
}

test('profile timing syncs to visitors without allowing an effect grant in the profile', async t => {
  const {seed, get, commit} = setup(t);
  await seed('users/alice', member('alice'));
  await seed('users/bob', member('bob'));
  const profileEffect = {seconds: 6, intensity: 0.6, reducedMotion: false, parallax: true, keepFrame: false};
  const save = value => commit(alice, [update('users/alice', {profileEffect: value})]);
  await save(profileEffect);
  assert.deepEqual((await get('users/alice', bob)).data.profileEffect, profileEffect);
  for (const changes of [{seconds: 7}, {seconds: 0}, {effectId: 'effect_unowned'}]) {
    await assert.rejects(save({...profileEffect, ...changes}), {code: 'invalid-argument'});
  }
});

test('guest registration, claim ownership, private login and atomic cooldown-protected rename', async t => {
  const {db, seed, get, commit} = setup(t);
  const guestAlice = {...visitor, uid: 'alice'};
  await seed('social_users/alice', {nickname: 'Alice', orbs: 100, verified: true, role: 'founder'});
  await denied(commit(guestAlice, [set('users/alice', {...guest('alice'), orbs: 1})]));
  await commit(guestAlice, [set('users/alice', guest('alice'))], [{path: 'users/alice', version: null}]);
  const profile = (await get('users/alice')).data;
  assert.equal(profile.nickname, 'Alice');
  assert.equal(profile.role, 'guest');
  assert.equal(profile.orbs, undefined);
  await denied(commit(guestAlice, [claim('alice', 'adm1n')]));
  await commit(guestAlice, [claim('alice', 'otaku_a')]);
  await denied(commit(guestAlice, [claim('alice', 'otaku_b')]));
  await denied(commit(guestAlice, [upgrade(alice, 'otaku_a')]));
  await denied(commit(alice, [upgrade({...alice, email: bob.email}, 'otaku_a')]));
  await denied(commit(alice, [upgrade(alice, 'missing')]));
  await commit(alice, [upgrade(alice, 'otaku_a')]);
  await assert.rejects(get('users/alice', guestAlice), {code: 'unauthenticated'});
  await assert.rejects(commit(guestAlice, [update('users/alice', {nickname: 'guest'})]), {code: 'unauthenticated'});
  await denied(commit(alice, [remove('usernames/otaku_a')]));
  await denied(commit(alice, [claim('alice', 'otaku_b'), update('users/alice', {username: 'otaku_b', usernameChangedAt: now})]));
  await denied(commit(bob, [remove('usernames/otaku_a')]));
  await denied(lookupEmail(db, bob, 'otaku_a'));
  assert.deepEqual(await lookupEmail(db, visitor, 'OTAKU_A'), {email: alice.email});
  await commit(alice, [remove('usernames/otaku_a'), claim('alice', 'otaku_b'),
    update('users/alice', {username: 'otaku_b', usernameChangedAt: now})]);
  await denied(commit(alice, [remove('usernames/otaku_b'), claim('alice', 'otaku_c'),
    update('users/alice', {username: 'otaku_c', usernameChangedAt: now})]));
  assert.equal(await get('usernames/otaku_c'), undefined);
  assert.deepEqual(await lookupEmail(db, visitor, 'otaku_a'), {email: null});
  assert.deepEqual(await lookupEmail(db, visitor, 'otaku_b'), {email: alice.email});
  await denied(commit(alice, [update('users/alice', {usernameChangedAt: now})]));
});

test('registration resumes on the same verified UID, cannot skip privacy or disclose setup to other users', async t => {
  const {get, commit} = setup(t);
  const guestAlice = {...visitor, uid: alice.uid};
  const verified = {...alice, email_verified: true};
  const step = (actor, nchatSetup, extra) => commit(actor, [update('users/alice', {nchatSetup, ...extra})]);
  await commit(guestAlice, [set('users/alice', guest('alice'))]);
  await denied(step(guestAlice, 'complete'));
  await denied(step(guestAlice, 'linking', {nchatSetupHandle: 'admin'}));
  await step(guestAlice, 'linking', {nchatSetupHandle: 'sky_reader', nchatSetupName: 'Ayu'});
  await commit(guestAlice, [claim('alice', 'sky_reader')]);
  await assert.rejects(commit(alice, [upgrade(alice, 'sky_reader')]), {code: 'failed-precondition'});
  await commit(verified, [upgrade(verified, 'sky_reader')]);
  assert.equal((await get('users/alice')).data.nchatSetupHandle, 'sky_reader');
  const external = (await get('users/alice', bob)).data;
  assert.equal(external.nchatSetup, undefined);
  assert.equal(external.nchatSetupHandle, undefined);
  assert.equal(external.nchatSetupName, undefined);
  await denied(step(bob, 'profile'));
  await denied(step(alice, 'profile'));
  await denied(step({...verified, email: bob.email}, 'profile'));
  await denied(step(verified, 'privacy'));
  await step(verified, 'profile');
  assert.equal((await get('users/alice')).data.nchatSetupHandle, undefined);
  assert.equal((await get('users/alice')).data.nchatSetupName, undefined);
  await denied(step(verified, 'privacy'));
  await commit(verified, [merge('users/alice', {chatPolicyVersion: 2, chatPolicyAcceptedAt: now})]);
  await denied(step(verified, 'restore'));
  for (const stage of ['privacy', 'restore', 'permissions', 'welcome', 'complete']) await step(verified, stage);
  await step(verified, 'complete');
  await denied(step(verified, 'profile'));
  assert.equal((await get('users/alice')).data.nchatSetup, 'complete');
});

test('existing Nova members do not need a second email verification; accepting policy is not onboarding', async t => {
  const {seed, get, commit} = setup(t);
  await seed('users/alice', member('alice', {username: 'sky_reader'}));
  await commit(alice, [merge('users/alice', {chatPolicyVersion: 2, chatPolicyAcceptedAt: now})]);
  assert.equal((await get('users/alice')).data.nchatSetup, 'profile');
  await denied(commit(alice, [update('users/alice', {nchatSetup: 'complete'})]));
  await commit(alice, [update('users/alice', {nchatSetup: 'privacy'})]);
  assert.equal((await get('users/alice')).data.nchatSetup, 'privacy');
  await denied(commit(alice, [update('users/alice', {nchatSetup: 'restore'})]));
  const {registrationPrivacyDefaults} = require('./nchat-settings.cjs');
  await seed('users/alice/nchatSettings/account', {version: 1, revision: 1, values: registrationPrivacyDefaults});
  await commit(alice, [update('users/alice', {nchatSetup: 'restore'})]);
});

test('mixed-case legacy names are protected and orphan reservations never identify an unrelated profile', async t => {
  const {db, seed, commit, read} = setup(t);
  await seed('users/alice', member('alice', {username: 'OldName', email: alice.email}));
  await seed('usernames/unused', {uid: 'alice', username: 'unused'});
  assert.equal((await lookupEmail(db, visitor, 'unused')).email, null);
  assert.equal((await lookupEmail(db, visitor, 'oldname')).email, alice.email);
  assert.equal((await read('users', {where: [['username', '==', 'oldname']], limit: 2}, bob)).docs[0].path, 'users/alice');
  await assert.rejects(commit(bob, [claim('bob', 'oldname')]), {code: 'already-exists'});
  await seed('users/bob', member('bob', {username: 'oldname', email: bob.email}));
  assert.equal((await lookupEmail(db, visitor, 'oldname')).email, null);
  await lookupEmail(db, visitor, 'unknown');
  await lookupEmail(db, visitor, 'absent');
  await assert.rejects(lookupEmail(db, visitor, 'anything'), {code: 'resource-exhausted'});
});

test('profile privacy, path and query guards also apply to counts, missing rows, and CAS reads', async t => {
  const {db, seed, get, read, commit} = setup(t);
  await seed('users/alice', member('alice', {email: alice.email, username: 'otaku', orbs: 42, permissions: ['admin'],
    showStatus: false, customStatus: '', showSocialLinks: false, socialLinks: [], online: true, lastSeen: Timestamp.now(),
    nchatPrefs: {showOnline: false, messagePreview: false}, ownedCosmetics: ['neon']}));
  await commit(alice, [update('users/alice', {bio: 'Hello', avatarFrameId: 'neon'}),
    merge('users/alice/private/profile', {customStatus: 'private', socialLinks: ['https://example.test/u']})]);
  assert.equal((await get('users/alice/private/profile')).data.customStatus, 'private');
  const view = await read('users', {where: [['__name__', 'in', ['alice']]]}, bob);
  assert.equal(view.docs[0].data.bio, 'Hello');
  for (const key of ['email', 'permissions', 'orbs', 'ownedCosmetics', 'nchatPrefs', 'online', 'lastSeen', 'customStatus', 'socialLinks']) {
    assert.equal(view.docs[0].data[key], undefined, key);
  }
  for (const path of ['users/alice/private/profile', 'users/alice/devices', 'users/alice/friends', 'orb_wallets/alice',
    'orb_wallets/bob/ledger', 'avatar_decoration_choices/bob', 'nchat_limits/bob', 'usernames', 'users/bob/private']) await denied(read(path, {}, bob));
  await denied(read('users', {where: [['email', '==', 'unknown']], limit: 1}, bob));
  await denied(read('users', {count: true, order: [['orbs', 'desc']], limit: 1}, bob));
  await denied(commit(bob, [], [{path: 'users/alice/private/profile', version: null}]));
  await assert.rejects(readData(db, {}, {path: 'users/alice'}), {code: 'unauthenticated'});
  for (const path of ['/users', 'users//friends', 'users/../blocks', 'users/__proto__', 'users/constructor', 'users/alice/']) {
    await assert.rejects(read(path), {code: 'invalid-argument'});
  }
  for (const spec of [{limit: 0}, {limit: 99999}, {order: [['username', 'bad']]}, {where: [['username', '>=', {$time: [0, 1e9]}]], limit: 1},
    {where: [['__name__', 'in', ['bad/path']]]}, {order: [['nickname', 'asc']], startAt: ['a', 'b'], limit: 2}]) {
    await assert.rejects(read('users', spec), {code: 'invalid-argument'});
  }
  for (const patch of [{role: 'founder'}, {xp: 30}, {standing: 'all_good'}, {verified: true}, {uid: 'bob'}, {provider: 'password'},
    {subscriptionActive: true}, {'roles.admin': true}, {orbs: {$op: 'increment', value: 5}}, {chatPolicyAcceptedAt: now}]) {
    await assert.rejects(commit(alice, [update('users/alice', patch)]));
  }
  await denied(commit(bob, [merge('users/alice', {nickname: 'no'})]));
  await denied(commit(alice, [set('users/alice', {bio: 'erase'})]));
  await commit(alice, [merge('users/alice', {nchatPrefs: {showLastSeen: false, showOnline: true}, online: true, lastSeen: now})]);
  const online = (await get('users/alice', bob)).data;
  assert.equal(online.lastSeen, undefined);
  assert.ok(online.onlineUntil.$time);
  await assert.rejects(commit(alice, [update('users/alice', {avatarFrameId: 'ember'})]));
  await assert.rejects(commit(alice, [update('users/alice', {customStatus: 'published'})]));
  assert.equal((await get('users/alice')).data.orbs, 42);
});

test('connection cards preserve both schemas and honor visibility without exporting private account data', async t => {
  const {seed, get, commit} = setup(t);
  const legacy = {platform: 'forum', handle: 'reader', url: 'https://example.test/reader', verified: true};
  await seed('users/alice', member('alice', {connections: [{...legacy, privateNote: 'not public'}]}));
  assert.deepEqual((await get('users/alice', bob)).data.connections, [legacy]);
  const current = {type: 'forum', label: 'reader', url: 'https://example.test/reader', verified: false};
  await commit(alice, [merge('users/alice', {connections: [{...current, verified: true}]})]);
  await assert.rejects(commit(alice, [merge('users/alice', {connections: [{...current, label: 'other', verified: true}]})]), {code: 'invalid-argument'});
  await commit(alice, [merge('users/alice', {connections: [current]})]);
  assert.deepEqual((await get('users/alice', bob)).data.connections, [current]);
  await assert.rejects(commit(alice, [merge('users/alice', {connections: [{...current, verified: true}]})]), {code: 'invalid-argument'});
  await commit(alice, [update('users/alice', {showSocialLinks: false})]);
  assert.equal((await get('users/alice', bob)).data.connections, undefined);
});

test('optimistic versions distinguish create, change and deletion; bad batches roll back atomically', async t => {
  const {seed, get, commit} = setup(t);
  await seed('users/alice', member('alice'));
  const path = 'users/alice/mutedChats/one';
  const absent = {path, version: null};
  const mute = set(path, {muted: true});
  await commit(alice, [mute], [absent]);
  await assert.rejects(commit(alice, [mute], [absent]), {code: 'aborted'});
  const {version} = await get(path);
  await commit(alice, [remove(path)], [{path, version}]);
  await assert.rejects(commit(alice, [update('users/alice', {bio: 'bad'})], [{path, version}]), {code: 'aborted'});
  const before = await get('users/alice');
  const checks = [{path: before.path, version: before.version}];
  const results = await Promise.allSettled(['one', 'two'].map(bio => commit(alice, [update('users/alice', {bio})], checks)));
  assert.equal(results.filter(r => r.status === 'fulfilled').length, 1);
  assert.equal(results.find(r => r.status === 'rejected').reason.code, 'aborted');
  await denied(commit(alice, [mute, update('users/alice', {level: 99})]));
  await assert.rejects(commit(alice, [mute, remove(path)]), {code: 'invalid-argument'});
  assert.equal(await get(path), undefined);
});

test('room roles, board responses, directory projection, query pagination and removal of membership', async t => {
  const {seed, get, read, commit} = setup(t);
  await seed('users/alice', member('alice'));
  await seed('users/bob', member('bob'));
  const shared = {participants: ['alice', 'bob'], name: 'Readers', kind: 'community', visibility: 'public',
    ownerId: 'bob', privateTokenHash: 'private', privateToken: 'invite', unread: {alice: 1, bob: 3}};
  await seed('chats/community', shared);
  await seed('nchat_directory/community', shared);
  await seed('chats/community/access/link', {token: 'invite'});
  await seed('chats/community/board/post', {body: 'test', feedAt: Timestamp.now()});
  await seed('chats/community/board/post/responses/alice', {option: 2});
  await denied(read('chats'));
  await assert.rejects(read('chats', {where: [['participants', 'array-contains', 'alice'], ['participants', 'array-contains-any', ['bob']]]}),
    {code: 'invalid-argument'});
  await assert.rejects(read('chats/community/messages', {order: [['createdAt', 'desc']], startAt: ['yesterday']}), {code: 'invalid-argument'});
  await denied(read('nchat_directory'));
  const result = await read('nchat_directory', {where: [['visibility', '==', 'public']], order: [['name', 'asc']], startAt: ['R'], endAt: ['R\uf8ff']});
  assert.deepEqual(result.docs[0].data, {kind: 'community', name: 'Readers', visibility: 'public'});
  const chat = (await read('chats', {where: [['participants', 'array-contains', 'alice']]})).docs[0];
  assert.equal(chat.data.privateTokenHash, undefined);
  assert.equal(chat.data.privateToken, undefined);
  assert.deepEqual(chat.data.unread, {alice: 1});
  await seed('nchat_slugs/readers', {communityId: 'community'});
  await seed('chats/community', {...shared, publicSlug: 'readers'});
  const folder = set('nchat_folder_invites/readers123', {ownerId: 'alice', folderName: 'Fiction', folderEmoji: '', folderColor: 'teal',
    chats: [{name: 'Readers', kind: 'community', slug: 'readers'}], createdAt: now});
  await commit(alice, [folder]);
  assert.equal((await get(folder.path, bob)).data.chats[0].slug, 'readers');
  await denied(read('nchat_folder_invites'));
  await denied(commit(bob, [folder]));
  await denied(read('chats/community/access/link'));
  assert.equal((await get('chats/community/access/link', bob)).data.token, 'invite');
  await denied(read('chats/community/requests'));
  await seed('chats/community', {...shared, memberRoles: {alice: 'helper'}, customRoles: {helper: {permissions: ['moderate']}}});
  assert.deepEqual((await read('chats/community/requests')).docs, []);
  assert.equal((await get('chats/community/board/post/responses/alice')).data.option, 2);
  await denied(get('chats/community/board/post/responses/alice', bob));
  await denied(read('chats/community/board/post/responses'));
  const path = 'chats/community/messages';
  for (const key of ['a', 'b', 'c']) await seed(`${path}/${key}`, {senderId: 'bob', text: key, createdAt: new Timestamp(...time.$time)});
  const page = await read(path, {order: [['createdAt', 'desc'], ['__name__', 'desc']], startAfter: [time, 'c'], limit: 1});
  assert.equal(page.docs[0].data.text, 'b');
  assert.deepEqual(page.docs[0].data.createdAt, time);
  await commit(alice, [update(`${path}/b`, {hiddenFor: {$op: 'union', value: ['alice']}})]);
  assert.deepEqual((await get(`${path}/b`)).data.hiddenFor, ['alice']);
  await denied(commit(alice, [update(`${path}/b`, {hiddenFor: {$op: 'union', value: ['bob']}})]));
  await denied(commit(alice, [set(`${path}/fake`, {senderId: 'alice', text: 'forged'})]));
  await seed('chats/community', {...shared, participants: ['bob']});
  await denied(read(path));
  await denied(read('chats/community/board/post'));
});

test('direct rooms require real peers, both block checks, self-only typing and monotonic receipts', async t => {
  const {seed, get, commit} = setup(t);
  await seed('users/alice', member('alice'));
  await seed('users/bob', member('bob'));
  const path = 'chats/alice_bob';
  await seed('users/bob/blocks/alice', {createdAt: Timestamp.now()});
  await denied(commit(alice, [set(path, room)]));
  await denied(commit(alice, [set('chats/alice_alice', {...room, participants: ['alice', 'alice']})]));
  await seed('users/charlie', member('charlie'));
  const open = 'chats/alice_charlie';
  assert.equal(await get(open), undefined);
  await commit(alice, [set(open, {...room, participants: ['alice', 'charlie'], unread: {alice: 0, charlie: 0}})]);
  await commit(alice, [update(open, {'typing.alice': now, 'lastDelivered.alice': time})]);
  assert.ok((await get(open)).data.typing.alice.$time);
  await commit(alice, [update(open, {'typing.alice': {$op: 'delete'}, 'unread.alice': 0})]);
  await denied(commit(alice, [update(open, {'lastDelivered.alice': {$time: [1, 0]}})]));
  await denied(commit(alice, [update(open, {'typing.charlie': now})]));
  await denied(commit(alice, [update(open, {admins: ['alice']})]));
  await denied(commit(alice, [update(open, {lastMessage: 'fake'})]));
  await denied(get(open, bob));
});

function supportRoom() {
  return {participants: ['alice'], requesterId: 'alice', requesterName: 'Alice', ownerId: '', kind: 'support', name: 'Nova Support',
    description: '', avatar: '', visibility: 'private', admins: [], moderators: [], roleNames: {alice: 'member'}, subscriberCount: 1,
    verified: true, hiddenFor: [], pinnedMessageIds: [], unread: {alice: 0}, lastRead: {}, lastMessage: '', lastMessageType: 'text',
    lastSenderId: '', lastMessageAt: time, waitingForStaff: false, createdAt: time, updatedAt: time};
}
function sendSupport(actor, key, staff = false, media) {
  const path = 'chats/support_alice';
  const type = media?.kind ?? 'text';
  const message = {senderId: actor.uid, senderName: 'not-trusted', senderAvatar: 'not-trusted', senderRole: 'founder',
    clientMessageId: key, type, text: 'help', mediaUrl: media?.mediaUrl ?? '', fileName: media?.fileName ?? '', fileSize: media?.fileSize ?? 0,
    replyToId: '', replyPreview: '', replySenderId: '', replySenderName: '', reactions: {}, edited: false, deleted: false,
    hiddenFor: [], suppressNotification: false, createdAt: time};
  return [update(path, {lastMessage: 'help', lastMessageType: type, lastSenderId: actor.uid, lastMessageAt: time, updatedAt: time,
    waitingForStaff: !staff, unread: {alice: staff ? 1 : 0}}), set(`${path}/messages/${key}`, message)];
}

test('support rooms cannot bypass message, media or suspended access restrictions', async t => {
  const {db, seed, commit, read} = setup(t);
  const path = 'chats/support_alice';
  await seed('users/alice', member('alice', {standing: 'limited'}));
  await commit(alice, [set(path, supportRoom())]);
  await commit(alice, sendSupport(alice, 'allowed'));
  const upload = {ownerUid: 'alice', conversationId: 'support_alice', clientUploadId: 'f', kind: 'image', fileName: 'a.jpg',
    mediaUrl: `https://firebasestorage.googleapis.com/v0/b/${process.env.GCLOUD_PROJECT ?? 'example'}.appspot.com/o/chat_media%2Fsupport_alice%2Fimg%2Falice_f_a.jpg`,
    fileSize: 123, mimeType: 'image/jpeg', used: false, createdAt: time};
  await denied(commit(alice, [set(`${path}/uploads/u_alice_f`, upload)]));
  await db.doc('users/alice').update({standing: 'at_risk'});
  await denied(commit(alice, sendSupport(alice, 'blocked')));
  assert.equal((await read(`${path}/messages`)).docs.length, 1);
  await db.doc('users/alice').update({standing: 'suspended'});
  await denied(read(`${path}/messages`));
  await denied(read(path));
  await denied(commit(alice, [update(path, {'unread.alice': 0, 'lastRead.alice': time})]));
});

test('support commits derive the sender, bind each preview and attachment, and queue only committed messages', async t => {
  const {db, seed, commit, read, get} = setup(t);
  const env = process.env.NOVA_NCHAT_OUTBOX;
  process.env.NOVA_NCHAT_OUTBOX = '1';
  t.after(() => { if (env == null) delete process.env.NOVA_NCHAT_OUTBOX; else process.env.NOVA_NCHAT_OUTBOX = env; });
  const path = 'chats/support_alice';
  await seed('users/alice', member('alice', {photoURL: '', avatarUrl: 'https://example.org/member.webp'}));
  await seed('users/bob', member('bob'));
  assert.equal(await get(path), undefined);
  await denied(commit(bob, [set(path, supportRoom())]));
  await commit(alice, [set(path, supportRoom())]);
  const send = sendSupport(alice, 'msg1');
  await denied(commit(alice, [send[0]]));
  await denied(commit(alice, [send[1]]));
  await denied(commit(alice, [send[0], set(send[1].path, {...send[1].data, senderId: 'bob'})]));
  await denied(commit(bob, sendSupport(bob, 'msg2')));
  await commit(alice, send);
  const msg = (await get(`${path}/messages/msg1`)).data;
  assert.equal(msg.senderRole, 'member');
  assert.equal(msg.senderName, 'alice');
  assert.equal(msg.senderAvatar, 'https://example.org/member.webp');
  assert.notDeepEqual(msg.createdAt, time);
  assert.equal((await get(path)).data.waitingForStaff, true);
  await denied(commit(alice, send));
  const queued = (await db.collection('nchat_outbox').get()).docs;
  assert.deepEqual(queued.map(d => d.get('source').path), [`${path}/messages/msg1`]);
  await denied(read('chats', {where: [['kind', '==', 'support']]}, bob));
  await seed('users/bob', member('bob', {role: 'moderator'}));
  assert.equal((await read('chats', {where: [['kind', '==', 'support']]}, bob)).docs[0].path, path);
  await commit({...bob, picture: 'https://example.org/private.webp'}, sendSupport(bob, 'msg2', true));
  assert.equal((await get(`${path}/messages/msg2`)).data.senderAvatar, '');
  assert.equal((await get(path)).data.unread.alice, 1);
  await commit(alice, [update(path, {'unread.alice': 0, 'lastRead.alice': time})]);
  const upload = {ownerUid: 'alice', conversationId: 'support_alice', clientUploadId: 'f', kind: 'image', fileName: 'a.jpg',
    mediaUrl: `https://firebasestorage.googleapis.com/v0/b/${process.env.GCLOUD_PROJECT ?? 'example'}.appspot.com/o/chat_media%2Fsupport_alice%2Fimg%2Falice_f_a.jpg`,
    fileSize: 123, mimeType: 'image/jpeg', used: false, createdAt: time};
  const attachment = `${path}/uploads/u_alice_f`;
  await commit(alice, [set(attachment, upload)]);
  const use = update(attachment, {used: true, usedByMessageId: 'msg3', usedAt: time});
  await denied(commit(alice, [use]));
  const withImage = sendSupport(alice, 'msg3', false, upload);
  await denied(commit(alice, withImage));
  await commit(alice, [...withImage, use]);
  assert.equal((await get(attachment)).data.used, true);
  await denied(commit(alice, [...sendSupport(alice, 'msg4', false, upload), update(attachment, {...use.data, usedByMessageId: 'msg4'})]));
});

test('support greetings accept only built-in stickers with matching previews and no upload metadata', async t => {
  const {seed, commit, get} = setup(t);
  const room = 'chats/support_alice';
  await seed('users/alice', member('alice'));
  await seed('users/bob', member('bob', {role: 'moderator'}));
  await commit(alice, [set(room, supportRoom())]);
  const greeting = (override, id = 'greeting') => {
    const writes = sendSupport(alice, id, false, {kind: 'sticker', mediaUrl: 'nova:greeting/heart'});
    writes[0].data.lastMessage = 'sticker';
    Object.assign(writes[1].data, {text: ''}, override);
    return writes;
  };
  for (const mediaUrl of ['nova:greeting/broken', 'tg:photo', 'https://example.test/sticker.webp']) {
    await assert.rejects(commit(alice, greeting({mediaUrl})), {code: 'invalid-argument'});
  }
  await denied(commit(alice, greeting({fileName: 'secret.webp', fileSize: 73})));
  await commit(alice, greeting());
  const received = (await get(`${room}/messages/greeting`, bob)).data;
  assert.deepEqual([received.type, received.mediaUrl, received.text], ['sticker', 'nova:greeting/heart', '']);
  assert.equal((await get(room, bob)).data.lastMessageType, 'sticker');
  await commit(alice, greeting({mediaUrl: 'nchat.bunny.jump.v1'}, 'bunny'));
  const animated = (await get(`${room}/messages/bunny`, bob)).data;
  assert.deepEqual([animated.type, animated.mediaUrl, animated.fileSize], ['sticker', 'nchat.bunny.jump.v1', 0]);
});

test('support preserves voice metadata only on a matching audio upload', async t => {
  const {seed, commit, get} = setup(t);
  const path = 'chats/support_alice';
  const attachment = `${path}/uploads/u_alice_note`;
  await seed('users/alice', member('alice'));
  await commit(alice, [set(path, supportRoom())]);
  const upload = {ownerUid: 'alice', conversationId: 'support_alice', clientUploadId: 'note', kind: 'audio', fileName: 'note.m4a',
    mediaUrl: `https://firebasestorage.googleapis.com/v0/b/${process.env.GCLOUD_PROJECT ?? 'example'}.appspot.com/o/chat_media%2Fsupport_alice%2Faud%2Falice_note_note.m4a`,
    fileSize: 32000, mimeType: 'audio/mp4', used: false, createdAt: time};
  await commit(alice, [set(attachment, upload)]);
  const metadata = {subtype: 'voice', duration: 4, waveform: [0, 22, 86, 255]};
  const [preview, row] = sendSupport(alice, 'voice', false, upload);
  const send = extra => commit(alice, [preview, set(row.path, {...row.data, ...metadata, ...extra}),
    update(attachment, {used: true, usedByMessageId: 'voice', usedAt: time})]);
  await denied(send({type: 'image'}));
  for (const invalid of [{duration: 0}, {duration: 3601}, {waveform: [256]}, {waveform: [0.5]}, {waveform: Array(1025).fill(3)}]) {
    await assert.rejects(send(invalid), {code: 'invalid-argument'});
  }
  assert.equal((await get(attachment)).data.used, false);
  await send({});
  const saved = (await get(row.path)).data;
  assert.equal(saved.subtype, 'voice');
  assert.equal(saved.duration, 4);
  assert.deepEqual(saved.waveform, metadata.waveform);
  assert.equal((await get(attachment)).data.used, true);
});
test('calls bind peers to the direct room, protect candidate ownership, and disallow invalid status transitions', async t => {
  const {db, seed, commit, read, get} = setup(t);
  const env = process.env.NOVA_NCHAT_OUTBOX;
  process.env.NOVA_NCHAT_OUTBOX = '1';
  t.after(() => { if (env == null) delete process.env.NOVA_NCHAT_OUTBOX; else process.env.NOVA_NCHAT_OUTBOX = env; });
  await seed('users/alice', member('alice'));
  await seed('users/bob', member('bob'));
  await commit(alice, [set('chats/alice_bob', room)]);
  const path = 'calls/one';
  const call = {callerId: 'alice', calleeId: 'bob', participants: ['alice', 'bob'], type: 'voice',
    chatId: 'alice_bob', status: 'ringing', offer: {sdp: 'v=0\r\n', type: 'offer'}, createdAt: now};
  await denied(commit(alice, [set(path, {...call, chatId: 'other'})]));
  await commit(alice, [set(path, call)]);
  const candidate = set(`${path}/callerCandidates/c`, {candidate: 'candidate', sdpMid: '1', sdpMLineIndex: 0});
  await denied(commit(bob, [candidate]));
  await commit(alice, [candidate]);
  assert.equal((await get(candidate.path, bob)).data.candidate, 'candidate');
  await denied(get(candidate.path, visitor));
  await denied(read('calls', {where: [['calleeId', '==', 'bob']]}));
  const incoming = await read('calls', {where: [['calleeId', '==', 'bob'], ['status', '==', 'ringing']]}, bob);
  assert.equal(incoming.docs[0].path, path);
  assert.deepEqual(incoming.docs[0].data.offer, call.offer);
  const history = await read('calls', {where: [['callerId', '==', 'alice']]});
  assert.equal(history.docs[0].data.offer, undefined);
  assert.equal(history.docs[0].data.chatId, 'alice_bob');
  const answer = update(path, {status: 'ongoing', answeredAt: now, answer: {sdp: 'v=0\r\n', type: 'answer'}});
  await denied(commit(alice, [answer]));
  await commit(bob, [answer]);
  await denied(commit(alice, [update(path, {status: 'missed', endedAt: now})]));
  await commit(alice, [update(path, {status: 'ended', endedAt: now, endedBy: 'alice'})]);
  await denied(commit(bob, [answer]));
  await commit(bob, [remove(candidate.path)]);
  await commit(alice, [set('calls/two', call)]);
  await commit(alice, [update('calls/two', {status: 'cancelled', endedBy: 'alice', endedAt: now})]);
  const jobs = (await db.collection('nchat_outbox').get()).docs.map(d => d.get('source').path).sort();
  assert.deepEqual(jobs, ['calls/one', 'calls/one', 'calls/one', 'calls/two', 'calls/two']);
});

test('clan state, ranks and request subcollections do not grant unrelated account or wallet access', async t => {
  const {seed, get, read, commit} = setup(t);
  await seed('clans/g/members/alice', {role: 'officer', xp: 3, supplies: 5});
  await seed('clans/g/requests/bob', {uid: 'bob'});
  await seed('clans/g/world/state', {treasury: 1});
  await seed('clans/g/guild/hall', {stage: 1});
  assert.equal((await get('clans/g/world/state')).data.treasury, 1);
  assert.equal((await get('clans/g/guild/hall')).data.stage, 1);
  assert.equal((await get('clans/g/members/alice', bob)).data.supplies, undefined);
  assert.equal((await read('clans/g/requests')).docs[0].path, 'clans/g/requests/bob');
  await denied(read('clans/g/requests', {}, bob));
  await denied(get('clans/g/world/state', bob));
  await denied(commit(alice, [update('clans/g/members/alice', {role: 'leader'})]));
  await seed('users/alice/friends/bob', {status: 'accepted'});
  await seed('users/alice/friends/c', {status: 'incoming'});
  assert.deepEqual(await read('users/alice/friends', {where: [['status', '==', 'accepted']], count: true}), {docs: [], count: 1});
  await seed('content_requests/r', {title: 'Episode', feedKeys: ['*:*:*'], votes: 3, duplicateKey: 'private'});
  const items = await read('content_requests', {where: [['feedKeys', 'array-contains', '*:*:*']], order: [['votes', 'desc']], limit: 10});
  assert.deepEqual(items.docs[0].data, {title: 'Episode', votes: 3});
  await denied(read('content_requests/r/votes'));
  await denied(get('content_requests/r/comments/c/likes/bob'));
  await denied(commit(alice, [update('content_requests/r', {votes: 100})]));
  await seed('users/alice/request_updates/r', {read: false});
  await commit(alice, [update('users/alice/request_updates/r', {read: true})]);
  await denied(commit(alice, [update('users/alice/request_updates/r', {read: false})]));
});

const sticker = {file_id: 'full_file-1', file_unique_id: 's1', thumbnail_file_id: 'thumb',
  emoji: '', is_animated: false, is_video: true};
const pack = (name, stickers = [sticker]) => set(`users/alice/stickerPacks/${name}`,
  {source: 'telegram', name, title: 'Sticker', stickers, updatedAt: now});

test('sticker packs stay private, reject malformed media and require a member', async t => {
  const {get, commit} = setup(t);
  const first = pack('Nova');
  await denied(commit({...visitor, uid: 'alice'}, [first]));
  await denied(commit(bob, [first]));
  for (const stickers of [[], [{...sticker, file_id: '../file'}], [{...sticker, thumbnail_file_id: 'https://invalid'}],
    [{...sticker, is_animated: true}], [{...sticker, file_unique_id: ''}], [sticker, sticker]]) {
    await assert.rejects(commit(alice, [pack('Nova', stickers)]), {code: 'invalid-argument'});
  }
  await commit(alice, [first]);
  await denied(get(first.path, bob));
  await denied(commit(bob, [remove(first.path)]));
  assert.deepEqual((await get(first.path)).data.stickers, [sticker]);
});

test('free pack limit includes a batch and concurrent inserts; replacement and paid expiry keep saved packs', async t => {
  const {read, commit, seed} = setup(t);
  const list = async () => (await read('users/alice/stickerPacks')).docs.map(d => d.data.name).sort();
  const limit = {code: 'failed-precondition', message: 'sticker_pack_limit'};
  await assert.rejects(commit(alice, ['a','b','c','d'].map(id => pack(id))), limit);
  assert.deepEqual(await list(), []);
  await commit(alice, [pack('a'), pack('b')]);
  const results = await Promise.allSettled([commit(alice, [pack('c')]), commit(alice, [pack('d')])]);
  assert.equal(results.filter(r => r.status === 'fulfilled').length, 1);
  assert.equal(results.find(r => r.status === 'rejected').reason.message, limit.message);
  await commit(alice, [pack('e'), remove(pack('b').path), pack('a', [{...sticker, file_id: 'new'}])]);
  assert.equal((await list()).length, 3);
  await seed('users/alice', member('alice', {subscriptionActiveUntil: Timestamp.fromMillis(Date.now() + 60000)}));
  await commit(alice, [pack('paid')]);
  await seed('users/alice', member('alice', {subscriptionActiveUntil: Timestamp.fromMillis(0)}));
  await assert.rejects(commit(alice, [pack('extra')]), limit);
  await commit(alice, [pack('a')]);
  assert.equal((await list()).length, 4);
  await commit(alice, [remove(pack('paid').path)]);
  assert.equal((await list()).includes('paid'), false);
});

test('avatar, notification, anime social and report writes enforce ownership and authoritative counters', async t => {
  const {seed, get, read, commit} = setup(t);
  const device = 'users/alice/devices/mobile';
  await commit(alice, [merge(device, {platform: 'android', locale: 'id', notificationsAllowed: true, fcmToken: 'test-device', updatedAt: time})]);
  await denied(get(device, bob));
  await denied(commit(bob, [remove(device)]));
  assert.notDeepEqual((await get(device)).data.updatedAt, time);
  await commit(alice, [remove(device)]);
  await seed('avatar_decorations/bob', {id: 'test', validUntil: null, other: 'private'});
  assert.deepEqual((await get('avatar_decorations/bob')).data, {id: 'test', validUntil: null});
  const fav = 'avatar_favorites/alice';
  await commit(alice, [merge(fav, {ids: {$op: 'union', value: ['test']}})]);
  await commit(alice, [merge(fav, {ids: {$op: 'remove', value: ['test']}})]);
  assert.deepEqual((await get(fav)).data.ids, []);
  await denied(get(fav, bob));
  await seed('app_config/clans', {createCost: 5});
  await seed('app_config/server', {worker: 'private'});
  await denied(get('app_config/server'));
  await denied(read('app_config'));
  await denied(read('app_config', {where: [['__name__', 'in', ['clans', 'server']]]}));
  const config = await read('app_config', {where: [['__name__', 'in', ['clans', 'avatar_decorations']]]});
  assert.deepEqual(config.docs.map(doc => doc.data), [{createCost: 5}]);
  await seed('content_access/episode', {earlyAccess: true, adminNotes: 'private'});
  assert.deepEqual((await get('content_access/episode', visitor)).data, {earlyAccess: true});
  await denied(read('content_access'));
  await denied(commit(alice, [set('avatar_decorations/alice', {id: 'free'})]));
  const item = 'anime_social/one';
  const increment = value => ({$op: 'increment', value});
  const vote = set(`${item}/votes/alice`, {value: 1});
  const like = merge(item, {likes: increment(1), dislikes: increment(0)});
  await denied(commit(alice, [like]));
  await denied(commit(alice, [vote]));
  await commit(alice, [vote, like]);
  await denied(commit(alice, [vote, like]));
  assert.deepEqual((await get(item)).data, {likes: 1, dislikes: 0});
  await commit(alice, [merge(item, {likes: increment(-1), dislikes: increment(0)}), remove(vote.path)]);
  assert.equal((await get(item)).data.likes, 0);
  const report = set('reports/r', {reporterId: 'alice', type: 'anime_metadata_correction', title: 'Show', category: 'Other',
    details: 'Episode', status: 'pending', animeId: 1, createdAt: now});
  await denied(commit(bob, [report]));
  await commit(alice, [report]);
  await denied(get(report.path, bob));
});

test('official announcements and public catalog reads do not grant administrative writes', async t => {
  const {seed, get, read, commit} = setup(t);
  await seed('users/alice', member('alice', {role: 'moderator'}));
  await seed('users/bob', member('bob'));
  const path = 'nchat_channels/official/posts/intro';
  const post = set(path, {text: 'Hello', authorId: 'alice', createdAt: now});
  await denied(commit(bob, [set(path, {...post.data, authorId: 'bob'})]));
  await denied(commit(alice, [set(path, {...post.data, authorId: 'bob'})]));
  await commit(alice, [post]);
  const posts = await read('nchat_channels/official/posts', {order: [['createdAt', 'desc']], limit: 100}, bob);
  assert.equal(posts.docs[0].data.text, 'Hello');
  await denied(commit(bob, [remove(path)]));
  await commit(alice, [remove(path)]);
  assert.equal(await get(path), undefined);
  await seed('stickerCatalog/cats', {name: 'cats', title: 'Cats', stickers: [{url: 'https://example.test/cat', uploadToken: 'private'}]});
  assert.deepEqual((await read('stickerCatalog', {}, visitor)).docs[0].data.stickers, [{url: 'https://example.test/cat'}]);
  await denied(commit(alice, [remove('stickerCatalog/cats')]));
  await denied(commit(alice, [set('quest_states/alice', {complete: true})]));
  await denied(commit(alice, [set('users/alice/friends/bob', {status: 'accepted'})]));
  await denied(commit(alice, [set('users/alice/blocks/bob', {createdAt: now})]));
  await denied(commit(alice, [set('entitlements/alice', {active: true})]));
  await denied(commit(alice, [set('billing_avatar_memberships/alice', {active: true})]));
  await denied(read('users/alice/devices', {where: [['fcmToken', '==', 'token']]}, bob));
  await denied(get('users/alice/private/profile', bob));
});
