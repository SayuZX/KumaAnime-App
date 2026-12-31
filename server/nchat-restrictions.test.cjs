'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {mkdtempSync, rmSync} = require('node:fs');
const {join} = require('node:path');
const {tmpdir} = require('node:os');
const root = mkdtempSync(join(tmpdir(), 'nova-restrictions-'));
process.env.NODE_ENV = 'test';
process.env.NOVA_DATABASE = join(root, 'gateway.sqlite');
process.env.FIRESTORE_EMULATOR_HOST = '127.0.0.1:1';
process.env.GCLOUD_PROJECT = 'demo-nova-nchat';
const {db} = require('../functions/lib/src/core/firebase.js');
const {standingBlocks, restrictions} = require('../functions/lib/src/nchat/standing.js');
const {nchatMessage} = require('../functions/lib/src/nchat/messages.js');
const {nchatSpace} = require('../functions/lib/src/nchat/callables.js');
const {nchatBoard} = require('../functions/lib/src/nchat/board.js');
const {friendshipChange} = require('../functions/lib/src/friends/callables.js');
const {avatarDecorationApply} = require('../functions/lib/src/avatarDecorations/callables.js');
const {nchatClan} = require('./clan-api.cjs');
const {novaProgression} = require('./progression.cjs');
const {createCallRooms} = require('./call-rooms.cjs');
const {contentService} = require('./content_engine/index.cjs');
const {createLocations} = require('./nchat-location.cjs');
const {createStanding} = require('./nchat-standing.cjs');
const {commitData, readData} = require('./nova-access.cjs');
const {runProfile} = require('./social-profile.cjs');
const {access} = require('./media/access.cjs');
const {registry} = require('./media/registry.cjs');

const denied = result => assert.rejects(result, {code: 'permission-denied'});
const claims = (uid, sessionKey = 'phone') => ({uid, firebase: {sign_in_provider: 'password'}, auth_time: 12345, sessionKey});
const request = (uid, action, data, device) => ({auth: {uid, token: claims(uid, device)}, data: {owner: uid, action, ...data}});
const user = uid => db.doc(`users/${uid}`);
const set = (uid, ...standingRestrictions) => user(uid).update({standing: 'at_risk', standingRestrictions});
const write = (uid, path, data, op = 'update') => commitData(db, claims(uid), {writes: [{path, op, data}]});
const profile = (uid, action, data) => runProfile(db, claims(uid), {owner: uid, uid, action, ...data});
const now = {$op: 'now'};
const photo = {type: 'image', mediaUrl: 'https://example.org/image.jpg'};
const gif = {type: 'gif', mediaUrl: 'https://example.org/image.gif'};
const sticker = {type: 'sticker', mediaUrl: 'nova:greeting/waving'};
const voice = {type: 'audio', subtype: 'voice', mediaUrl: 'https://example.org/note.m4a'};
const words = {type: 'text', text: 'hello'};
const post = {body: 'News', media: null, shared: null, privacy: 'public', pinned: false};
const features = ['messages', 'images', 'stickers', 'voice', 'calls', 'friends', 'createSpaces', 'profile', 'board', 'community', 'rooms', 'together'];

async function fixture(uid) {
  const peer = `${uid}Peer`, direct = `${uid}_${peer}`, team = `${uid}Team`;
  for (const id of [uid, peer]) {
    await user(id).create({uid: id, role: 'member', username: id.toLowerCase(), anonymous: false});
    await db.doc(`entitlements/${id}`).create({tierId: 'premium', lifetime: true});
  }
  await db.doc(`chats/${direct}`).create({kind: 'direct', participants: [uid, peer]});
  await db.doc(`chats/${team}`).create({kind: 'community', ownerId: peer, participants: [uid, peer], visibility: 'public'});
  let operation = 0;
  const send = (message, id = direct) => nchatMessage.run(request(uid, 'send', {message, id, clientMessageId: `send_${++operation}`}));
  return {uid, peer, direct, team, send};
}

test.after(async () => { await db.terminate(); rmSync(root, {recursive: true, force: true}); });

test('custom restrictions replace severity defaults but cannot override suspension, invalid data or a legacy restriction', () => {
  for (const feature of features) {
    for (const other of features) {
      assert.equal(standingBlocks({standing: 'at_risk', standingRestrictions: [feature]}, other), feature === other, `${feature}/${other}`);
    }
    assert.equal(standingBlocks({standing: 'very_limited', standingRestrictions: []}, feature), false);
    for (const invalid of [{standing: 'suspended', standingRestrictions: []}, {standing: 'unknown', standingRestrictions: []},
      {standingRestrictions: 'messages'}, {standingRestrictions: null}, {standingRestrictions: ['unrecognized']},
      {standingRestrictions: ['images', 'images']}]) {
      assert.equal(standingBlocks(invalid, feature), true);
    }
  }
  const legacy = {all_good: [], limited: ['watch', 'media'], very_limited: ['watch', 'media', 'calls', 'spaces'],
    at_risk: ['watch', 'media', 'calls', 'spaces', 'messages'], suspended: ['watch', 'media', 'calls', 'spaces', 'messages', 'nchat']};
  for (const [level, expected] of Object.entries(legacy)) {
    assert.deepEqual(restrictions(level), expected);
    for (const feature of [...features, 'media', 'spaces', 'watch', 'nchat']) {
      assert.equal(standingBlocks({standing: level}, feature), standingBlocks({standing: level, standingRestrictions: expected}, feature));
    }
  }
  assert.equal(standingBlocks({standing: 'at_risk', standingRestrictions: ['watch', 'media', 'friends']}, 'images'), true);
  assert.equal(standingBlocks({standing: 'at_risk', standingRestrictions: ['watch', 'media', 'friends']}, 'messages'), false);
});

test('moderator changes are applied to an existing member session and expire against server time', async () => {
  let clock = Date.now();
  const {uid, peer, send} = await fixture('sanctioned');
  const service = createStanding(() => clock);
  const measure = requestId => service.run(request(peer, 'moderate', {operation: 'restriction', targetUid: uid,
    reason: 'Repeated image flooding', features: ['images'], durationMinutes: 5, requestId}));
  await user(peer).update({badges: ['moderator']});
  await denied(measure('a'.repeat(32)));
  await user(peer).update({role: 'moderator'});
  await measure('b'.repeat(32));
  const get = () => service.run(request(uid, 'get', {}, 'tablet'));
  assert.deepEqual((await get()).restricted, ['images']);
  await denied(send(photo));
  await send(words);
  await send(sticker);
  assert.equal(await service.canWatch(uid, false), true);
  clock += 300000;
  await service.expire();
  assert.deepEqual((await get()).restricted, []);
  assert.ok((await send(photo)).id);
});

for (const [feature, payload, other] of [['images', photo, gif], ['stickers', sticker, voice], ['voice', voice, photo]]) {
  test(`${feature}: existing uploads, forwards and caption edits cannot bypass selective policy`, async t => {
    const {uid, peer, send, direct} = await fixture(feature);
    const source = await send(payload);
    const store = registry({root: join(root, feature)});
    t.after(() => store.close());
    const media = access(db, store);
    const upload = item => db.runTransaction(tx => media.check(tx, {room: direct, sender: uid, ...item}, peer, true), {readOnly: true});
    await upload(payload);
    await set(uid, feature);
    await denied(send(payload));
    await denied(upload(payload));
    await upload(other);
    await denied(nchatMessage.run(request(uid, 'send', {id: direct, clientMessageId: 'copy',
      forward: {conversationId: direct, messageId: source.id}}, 'tablet')));
    await denied(nchatMessage.run(request(uid, 'edit', {id: direct, msgId: source.id, text: 'new caption'})));
    if (feature === 'images') {
      await denied(send({type: 'video', mediaUrl: 'https://example.org/movie.mp4'}));
      await denied(send({...words, mediaUrl: photo.mediaUrl}));
      await denied(send({type: 'text', subtype: 'share', share: {kind: 'anime', refId: '1', title: 'Series', poster: photo.mediaUrl}}));
      await denied(upload({type: 'file', mime: 'video/mp4'}));
      await denied(profile(uid, 'savePost', {...post, media: {kind: 'image', url: 'https://ucarecdn.com/photo'}}));
    } else if (feature === 'stickers') {
      await denied(send(gif));
      await denied(send({type: 'image', mediaUrl: gif.mediaUrl}));
      await denied(send({type: 'sticker', mediaUrl: 'tg:sticker'}));
    } else {
      await denied(send({...words, subtype: 'voice'}));
      await denied(upload({type: 'audio'}));
      await denied(write(uid, `chats/${direct}`, {[`recording.${uid}`]: now}));
    }
    await send(words);
    await send(other);
    await set(uid);
    assert.ok((await send(payload)).id);
  });
}

test('message timeout follows the user across sessions without blocking safety actions, personal Board or unrelated privileges', async () => {
  const {uid, peer, direct, send} = await fixture('timeout');
  const {id} = await send(words);
  const location = createLocations(db);
  const live = 'live'.padEnd(20, 'a');
  const point = {lat: 2, lng: 3, accuracy: 10};
  await location.run(request(uid, 'start', {id: live, room: direct, point, recipients: [peer], minutes: 5}));
  await set(uid, 'messages');
  await denied(send(words));
  await denied(send(photo));
  await denied(nchatMessage.run(request(uid, 'edit', {id: direct, msgId: id, text: 'changed'}, 'tablet')));
  await denied(write(uid, `chats/${direct}`, {[`typing.${uid}`]: now}));
  await denied(location.run(request(uid, 'update', {id: live, point, sequence: 1})));
  await denied(readData(db, claims(peer), {path: `nchat_locations/${live}`}));
  await location.run(request(uid, 'stop', {id: live}));
  await write(uid, `chats/${direct}`, {[`typing.${uid}`]: {$op: 'delete'}});
  await write(uid, `chats/${direct}/messages/${id}`, {hiddenFor: {$op: 'union', value: [uid]}});
  assert.ok((await profile(uid, 'savePost', post)).id);
  assert.equal((await db.doc(`chats/${direct}/messages/${id}`).get()).get('text'), 'hello');
});

test('support uploads and sticker imports use their real content type and allow unrelated media', async () => {
  const {uid} = await fixture('supporter');
  const room = `support_${uid}`;
  await db.doc(`chats/${room}`).create({kind: 'support', requesterId: uid, participants: [uid]});
  const upload = (kind, folder, name, mimeType) => write(uid, `chats/${room}/uploads/u_${uid}_${kind}`, {
    ownerUid: uid, conversationId: room, clientUploadId: kind, kind, fileName: name, fileSize: 1024, mimeType,
    mediaUrl: `https://firebasestorage.googleapis.com/v0/b/demo-nova-nchat.appspot.com/o/chat_media%2F${room}%2F${folder}%2F${uid}_${kind}_${name}`,
    used: false, createdAt: now,
  }, 'set');
  const image = () => upload('image', 'img', 'photo.jpg', 'image/jpeg');
  const audio = () => upload('audio', 'aud', 'voice.m4a', 'audio/mp4');
  const pack = () => write(uid, `users/${uid}/stickerPacks/Nova`, {source: 'telegram', name: 'Nova', title: 'Sticker', updatedAt: now,
    stickers: [{file_id: 'full_file-1', file_unique_id: 's1', thumbnail_file_id: 'thumb', emoji: '', is_animated: false, is_video: true}]}, 'set');
  await set(uid, 'images', 'stickers');
  await denied(image());
  await denied(pack());
  await set(uid, 'voice');
  await denied(audio());
  await image();
  await pack();
  await set(uid, 'messages');
  await denied(audio());
  await set(uid, 'images');
  await audio();
});

test('friends blocks new outgoing requests, not accepting, blocking, removing or cancelling', async () => {
  const {uid, peer} = await fixture('friendly');
  const change = (id, action) => friendshipChange.run(request(id, action, {peer: id === uid ? peer : uid}));
  await set(uid, 'friends');
  await denied(change(uid, 'send'));
  await change(peer, 'send');
  await change(uid, 'accept');
  assert.equal((await db.doc(`users/${uid}/friends/${peer}`).get()).get('status'), 'accepted');
  await change(uid, 'remove');
  await set(uid, 'images');
  await change(uid, 'send');
  await set(uid, 'friends');
  await change(uid, 'cancel');
  await change(uid, 'block');
  assert.equal((await db.doc(`users/${uid}/blocks/${peer}`).get()).exists, true);
});

test('profile aliases, handles, private status and cosmetic writes are guarded, but device presence is not a profile edit', async () => {
  const {uid, peer} = await fixture('editor');
  const save = data => write(uid, `users/${uid}`, data);
  await set(uid, 'profile');
  for (const data of [{photoURL: 'photo'}, {avatar: 'avatar'}, {avatarUrl: 'url'}, {bannerUrl: 'url'}, {bannerSeed: 1},
    {bio: 'hello'}, {nickname: 'nickname'}, {displayName: 'display'}, {pronouns: 'they'}, {customStatus: 'hi'},
    {profileSelections: {avatar: 'cat'}}, {avatarFrameId: 'gold'}, {socialLinks: []}]) await denied(save(data));
  await denied(write(uid, `users/${uid}/private/profile`, {customStatus: 'test'}, 'set'));
  await denied(write(uid, 'usernames/skyblue', {uid, username: 'skyblue', createdAt: now}, 'set'));
  await denied(avatarDecorationApply.run(request(uid, 'apply', {id: 'cat'})));
  await denied(novaProgression.run(request(uid, 'equipBadges', {equipped: []})));
  await denied(novaProgression.run(request(uid, 'showcase', {pinned: [], privacy: 'everyone'})));
  await save({online: true, lastSeen: now});
  assert.equal((await user(uid).get()).get('online'), true);
  assert.equal((await readData(db, claims(peer), {path: `users/${uid}`})).docs[0].data.standingRestrictions, undefined);
  for (const data of [{standingRestrictions: []}, {standing: 'all_good'}, {role: 'moderator'}, {permissions: ['moderator']},
    {roles: ['founder']}, {badges: ['moderator']}]) await denied(save(data));
  await set(uid, 'images');
  await save({nickname: 'Shared name', avatarUrl: photo.mediaUrl});
  await avatarDecorationApply.run(request(uid, 'apply', {id: 'cat'}));
  assert.equal((await user(uid).get()).get('displayName'), 'Shared name');
  assert.equal((await db.doc(`avatar_decorations/${uid}`).get()).get('id'), 'cat');
});

test('creation is independent of joining and writing; community blocks roster changes even through a second participant', async () => {
  const {uid, peer, team, send} = await fixture('founder');
  const group = db.doc('chats/joinable');
  await group.create({kind: 'group', ownerId: peer, participants: [peer], visibility: 'public'});
  await db.doc('app_config/clans').set({createCost: 0});
  const create = () => nchatSpace.run(request(uid, 'create', {kind: 'group', name: 'Night Owls', avatar: photo.mediaUrl}));
  const clan = () => nchatClan.run(request(uid, 'clan.create', {name: 'Night Owls', tag: 'OWL', iconUrl: photo.mediaUrl}));
  const join = () => nchatSpace.run(request(uid, 'join', {id: group.id}));
  await set(uid, 'createSpaces');
  await denied(create());
  await denied(clan());
  assert.equal((await join()).status, 'joined');
  await send(words, team);
  await set(uid, 'community');
  await denied(send(words, team));
  await send(words);
  await nchatSpace.run(request(uid, 'leave', {id: group.id}));
  await denied(join());
  await assert.rejects(nchatSpace.run(request(peer, 'invite', {id: group.id, target: uid})), {code: 'not-found', message: 'user_unavailable'});
  await group.update({verification: true});
  await set(uid, 'profile');
  assert.equal((await join()).status, 'requested');
  await set(uid, 'community');
  const accept = () => nchatSpace.run(request(peer, 'review', {id: group.id, target: uid, accept: true}));
  await denied(accept());
  assert.deepEqual((await group.get()).get('participants'), [peer]);
  await set(uid, 'board');
  await accept();
  assert.ok((await create()).id);
  assert.ok((await clan()).clanId);
});

test('Board covers profile and community publishing including edits without disabling normal chat or post removal', async () => {
  const {uid, team, send} = await fixture('poster');
  const publish = () => nchatBoard.run(request(uid, 'publish', {id: team, kind: 'post', body: 'An update'}));
  const existing = await profile(uid, 'savePost', post);
  await set(uid, 'board');
  await denied(profile(uid, 'savePost', {...post, ...existing, body: 'Edited'}));
  await denied(profile(uid, 'savePost', post));
  await denied(profile(uid, 'savePost', {...post, media: {kind: 'video', url: 'https://ucarecdn.com/video'}}));
  await denied(publish());
  await send(words, team);
  await profile(uid, 'deletePost', existing);
  await set(uid, 'community');
  await denied(publish());
  assert.ok((await profile(uid, 'savePost', post)).id);
  await set(uid, 'messages');
  assert.ok((await publish()).key);
});

test('direct calling checks both participants and ongoing signaling without disabling voice rooms', async () => {
  const {uid, peer, direct, team} = await fixture('caller');
  const dial = (from, to) => write(from, 'calls/signal', {callerId: from, calleeId: to, participants: [from, to],
    chatId: direct, type: 'voice', status: 'ringing', offer: {type: 'offer', sdp: 'v=0'}, createdAt: now}, 'set');
  const calls = createCallRooms({db, env: {}});
  const list = convId => calls.run(request(uid, 'list', {convId}));
  await set(uid, 'calls');
  await denied(dial(uid, peer));
  await denied(dial(peer, uid));
  await denied(list(direct));
  assert.deepEqual((await list(team)).rooms, []);
  await set(uid, 'rooms');
  await denied(list(team));
  assert.deepEqual((await list(direct)).rooms, []);
  await dial(uid, peer);
  await set(uid, 'calls');
  await denied(write(peer, 'calls/signal/calleeCandidates/ice', {candidate: 'candidate', sdpMid: null, sdpMLineIndex: 0}, 'set'));
  const answer = () => write(peer, 'calls/signal', {status: 'ongoing', answer: {type: 'answer', sdp: 'v=0'}, answeredAt: now});
  await denied(answer());
  await set(uid, 'voice');
  await answer();
  assert.equal((await db.doc('calls/signal').get()).get('status'), 'ongoing');
});

test('existing room links, watch seeds and active party clocks recheck the host and joining participant independently', async () => {
  const {uid, peer, team} = await fixture('viewer');
  const calls = createCallRooms({db, env: {NOVA_ROOM_MAX_PARTICIPANTS: '4', NOVA_ROOM_MAX_QUALITY: '1', NOVA_ROOM_MAX_CONCURRENT: '1'}});
  const content = contentService(db);
  const watchSeed = {contentId: 'cinema:123', unitId: 'main'};
  const create = data => calls.run(request(uid, 'create', {convId: team, title: 'Room', video: false, channel: false, startsAt: 0, ...data}));
  const party = () => content.run(request(uid, 'partyCreate', {roomId: team, ...watchSeed}));
  const invite = await party();
  const state = () => content.run(request(peer, 'partyState', invite));
  const {id} = await create({watchSeed});
  const list = () => calls.run(request(uid, 'list', {convId: team}));
  assert.deepEqual((await list()).rooms[0].watchSeed, watchSeed);
  await set(uid, 'together');
  await denied(create({watchSeed}));
  await denied(party());
  const event = {id: team, kind: 'watch', title: 'Film night', start: Date.now(), minutes: 20, media: 'cinema:123'};
  const {key} = await nchatBoard.run(request(peer, 'publish', event));
  await denied(nchatBoard.run(request(uid, 'sync', {id: team, postId: key})));
  await denied(state());
  assert.equal((await list()).rooms[0].watchSeed, undefined);
  assert.ok((await create()).id);
  await set(uid, 'rooms');
  assert.ok((await nchatBoard.run(request(uid, 'sync', {id: team, postId: key}))).now > 0);
  await denied(calls.run(request(uid, 'resolve', {id})));
  await denied(calls.run(request(uid, 'ice', {id})));
  assert.equal((await state()).partyId, invite.partyId);
  await set(peer, 'together');
  await denied(state());
  await set(peer, 'rooms');
  await set(uid, 'friends');
  await denied(create({private: true, invitees: [peer]}));
  assert.equal((await state()).host, false);
});
