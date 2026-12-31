'use strict';

const assert = require('node:assert/strict');
const {createRequire} = require('node:module');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join, resolve} = require('node:path');
const test = require('node:test');

const directory = mkdtempSync(join(tmpdir(), 'nova-sharing-'));
process.env.NOVA_DATABASE = join(directory, 'sharing.sqlite');
process.env.FIRESTORE_EMULATOR_HOST = '127.0.0.1:1';
process.env.GCLOUD_PROJECT = 'demo-nova-nchat';
process.env.NODE_ENV = 'test';
const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
const {db} = sdk('./lib/src/core/firebase.js');
const {Timestamp} = sdk('firebase-admin/firestore');
const {nchatMessage} = sdk('./lib/src/nchat/messages.js');
const {nchatSpace} = sdk('./lib/src/nchat/callables.js');
const {commitData, readData} = require('./nova-access.cjs');
const claims = uid => ({uid, firebase: {sign_in_provider: 'password'}});
const request = (uid, data) => ({auth: {uid, token: claims(uid)}, data: {owner: uid, ...data}});
const space = (uid, action, id, data = {}) => nchatSpace.run(request(uid, {action, id, ...data}));
const send = (uid, id, key, data) => nchatMessage.run(request(uid, {id, clientMessageId: key, action: 'send', ...data}));
const read = (uid, path) => readData(db, claims(uid), {path});

test.before(async () => {
  for (const uid of ['host', 'guest', 'other']) {
    await db.doc(`users/${uid}`).create({uid, username: uid, role: 'member', anonymous: false});
  }
});
test.after(async () => {
  await db.terminate();
  rmSync(directory, {recursive: true});
});

test('bundled greetings reach the peer once, survive forwarding and never accept arbitrary asset paths', async () => {
  const roomId = 'bunny_peer';
  const room = `chats/${roomId}`;
  const participants = ['bunny', 'peer'];
  for (const uid of participants) {
    await db.doc(`users/${uid}`).create({uid, username: uid, role: 'member', anonymous: false});
  }
  await db.doc(room).create({kind: 'direct', participants});
  const refs = [
    ...['waving', 'hello', 'happy', 'peek', 'heart'].map(id => `nova:greeting/${id}`),
    ...['wave', 'jump', 'wink', 'peek'].map(id => `nchat.bunny.${id}.v1`),
  ];
  const greet = (key, mediaUrl, extra) => send('bunny', roomId, key, {
    message: {type: 'sticker', text: '', mediaUrl, ...extra},
  });
  for (const [i, ref] of refs.entries()) {
    const key = `greeting-${i}`;
    const sent = await greet(key, ref);
    assert.equal((await greet(key, ref)).id, sent.id);
    const received = (await read('peer', `${room}/messages/${sent.id}`)).docs[0].data;
    assert.deepEqual([received.type, received.mediaUrl, received.clientMessageId], ['sticker', ref, key]);
    assert.equal(received.stickerId, ref);
    assert.equal(received.assetVersion, 1);
    assert.equal(received.format, 'webp');
    assert.equal(received.animated, true);
    assert.deepEqual([received.width, received.height], ref.startsWith('nchat.') ? [256, 256] : [512, 512]);
  }
  const last = await db.doc(room).get();
  assert.equal(last.get('unread.peer'), refs.length);
  assert.equal(last.get('lastMessageType'), 'sticker');
  const copy = await send('peer', roomId, 'forward-greeting', {
    forward: {conversationId: roomId, messageId: last.get('lastMessageId')},
  });
  assert.equal((await read('bunny', `${room}/messages/${copy.id}`)).docs[0].data.mediaUrl, refs.at(-1));
  for (const [ref, extra] of [
    [refs.at(-1), {stickerId: refs[0]}], [refs.at(-1), {packId: 'untrusted'}],
    [refs.at(-1), {assetVersion: 2}], [refs.at(-1), {width: 0}],
    ['nova:greeting/unknown'], ['nova:greeting/../waving'], ['nova:greeting/hello?x'], [' nova:greeting/heart'],
    [refs[0], {type: 'video'}], [refs[0], {subtype: 'event'}], [refs[0], {text: 'hidden'}],
    ['nchat.bunny.wave.v2'], ['nchat.bunny.wave.v1?extra'], ['nchat.bunny.jump.v1 '],
    [refs.at(-1), {type: 'text'}], [refs.at(-1), {fileSize: 1}], [refs.at(-1), {text: 'caption'}],
  ]) await assert.rejects(greet('reject-greeting', ref, extra), {code: 'invalid-argument'});
  assert.equal((await read('peer', `${room}/messages`)).docs.length, refs.length + 1);
});

test('ID-only Bunny, versioned catalogue and Telegram stickers survive send, read and forward', async () => {
  const participants = ['panda', 'koala'];
  for (const uid of participants) await db.doc(`users/${uid}`).create({uid, role: 'member', anonymous: false});
  const room = 'koala_panda';
  await db.doc(`chats/${room}`).create({kind: 'direct', participants});
  const base = {type: 'sticker', text: '', assetVersion: 1, width: 256, height: 256, format: 'webp', animated: true};
  const fixtures = [
    {...base, stickerId: 'nchat.bunny.jump.v1', packId: 'bunny'},
    {...base, stickerId: 'catalog_wave', packId: 'owls', format: 'gif', assetVersion: 3, height: 128,
      mediaUrl: 'https://cdn.example/owls/wave.gif'},
    {...base, stickerId: 'unique_video_01', packId: 'Owls', format: 'webm', mediaUrl: 'tg:video_01', thumbnail: 'tg:thumb_01'},
  ];
  for (const [i, message] of fixtures.entries()) {
    const sent = await send('panda', room, `pack-${i}`, {message});
    const copy = await send('koala', room, `share-${i}`, {forward: {conversationId: room, messageId: sent.id}});
    for (const [actor, id] of [['koala', sent.id], ['panda', copy.id]]) {
      const data = (await read(actor, `chats/${room}/messages/${id}`)).docs[0].data;
      for (const [key, value] of Object.entries(message)) assert.equal(data[key], value, key);
      assert.equal(data.mediaUrl, message.mediaUrl ?? message.stickerId);
    }
  }
  for (const extra of [{format:'javascript'}, {assetVersion:-1}, {height:100000}, {stickerId:'../bad'},
    {thumbnail:'file:///private'}, {packId:'bunny'}, {mediaUrl:'tg:bad/path'}]) {
    await assert.rejects(send('panda', room, 'invalid', {message:{...fixtures[1], ...extra}}), {code:'invalid-argument'});
  }
});

test('lost ACK and one denied destination leave one forwarded copy and one unread per recipient', async () => {
  const rooms = ['origin', 'first', 'second', 'third'];
  for (const id of rooms) {
    await db.doc(`chats/${id}`).create({kind: 'group', visibility: 'private', ownerId: 'guest',
      participants: id === 'second' ? ['guest'] : ['host', 'guest']});
  }
  const original = await send('host', 'origin', 'original-operation', {message: {type: 'text', text: 'Source'}});
  const forward = id => send('host', id, `forward-operation-${id}`, {
    forward: {conversationId: 'origin', messageId: original.id, caption: 'Read this'},
  });
  const first = await forward('first');
  await assert.rejects(forward('second'), /not_allowed/);
  await forward('third');
  assert.equal((await forward('first')).id, first.id);
  await db.doc('chats/second').update({participants: ['host', 'guest']});
  await forward('second');
  for (const id of rooms.slice(1)) {
    const ref = db.doc(`chats/${id}`);
    const messages = (await ref.collection('messages').get()).docs;
    assert.equal(messages.length, 1);
    assert.equal(messages[0].get('forwardedFrom'), 'host');
    const room = await ref.get();
    assert.equal(room.get('unread.guest'), 1);
    assert.equal(room.get('lastMessage'), 'Read this');
    assert.equal(room.get('lastMessageId'), messages[0].id);
  }
  await db.doc('chats/origin').update({participants: ['guest']});
  await assert.rejects(send('host', 'first', 'revoked-operation', {
    forward: {conversationId: 'origin', messageId: original.id},
  }), /not_allowed/);
});

test('album members keep one private batch identity without copying an expiring media reference', async () => {
  const room = {kind: 'group', ownerId: 'guest', participants: ['host', 'guest']};
  await db.doc('chats/photos').create(room);
  await db.doc('chats/saved').create(room);
  const copy = async (messageId, batchId) => {
    const result = await send('guest', 'saved', `${batchId}-${messageId}`, {forward: {conversationId: 'photos', messageId, batchId}});
    return (await db.doc(`chats/saved/messages/${result.id}`).get()).get('albumId');
  };
  for (const id of ['a', 'b', 'temporary']) {
    await db.doc(`chats/photos/messages/${id}`).create({type: 'image', senderId: 'guest', albumId: 'original',
      mediaUrl: id === 'temporary' ? 'https://example.org/item?X-Amz-Expires=60' : `https://example.org/${id}`});
  }
  const first = await copy('a', 'batch1');
  assert.ok(first && first !== 'original');
  assert.equal(await copy('b', 'batch1'), first);
  assert.notEqual(await copy('a', 'batch2'), first);
  await assert.rejects(copy('temporary', 'batch2'), /not_allowed/);
});

test('group artwork follows admin edits and clears in live chat, discovery and invite previews', async t => {
  const id = 'art-club';
  const room = db.doc(`chats/${id}`);
  const avatarUrl = 'https://example.org/old-avatar.jpg';
  const bannerUrl = 'https://example.org/old-cover.jpg';
  await room.create({name: 'Art club', kind: 'group', ownerId: 'host', participants: ['host', 'guest'],
    visibility: 'public', publicSlug: id, avatarUrl, bannerUrl});
  const preview = () => space('other', 'preview', '', {key: id});
  const art = row => [row.avatar, row.banner];
  assert.deepEqual(art(await preview()), [avatarUrl, bannerUrl]);
  const edit = fields => space('guest', 'update', id, fields);
  await assert.rejects(edit({avatar: '', banner: ''}), {code: 'permission-denied'});
  await space('host', 'role', id, {target: 'guest', role: 'admin'});
  const avatar = 'https://ucarecdn.com/5f9ee328-6ea2-41f4-8545-36674133918b/';
  const banner = 'https://res.cloudinary.com/nova/image/upload/v2/cover.jpg';
  await assert.rejects(edit({avatar, banner: 'https:broken'}), /invalid_image/);
  assert.deepEqual(art(await preview()), [avatarUrl, bannerUrl]);
  const live = [];
  t.after(room.onSnapshot(doc => live.push(art(doc.data()))));
  for (const [patch, expected] of [[{avatar, banner}, [avatar, banner]], [{banner: ''}, [avatar, '']], [{avatar: ''}, ['', '']]]) {
    await edit(patch);
    const chat = (await read('host', room.path)).docs[0].data;
    const listing = (await read('other', `nchat_directory/${id}`)).docs[0].data;
    assert.deepEqual(art(chat), expected);
    assert.deepEqual(art(listing), expected);
    assert.deepEqual(art(await preview()), expected);
    assert.equal(chat.avatarUrl, undefined);
    assert.equal(chat.bannerUrl, undefined);
  }
  assert.deepEqual(live.slice(1), [[avatar, banner], [avatar, ''], ['', '']]);
});

test('invite, role, access withdrawal, ownership transfer, leave and dissolve revoke subsequent reads', async () => {
  const {id, privateToken} = await space('host', 'create', '', {kind: 'group', name: 'Readers', visibility: 'invite'});
  for (const user of ['guest', 'other']) await space(user, 'join', id, {token: privateToken});
  const room = `chats/${id}`;
  const message = await send('host', id, 'group-message-operation', {message: {type: 'text', text: 'Members only'}});
  const path = `${room}/messages/${message.id}`;
  assert.equal((await read('other', path)).docs[0].data.text, 'Members only');
  await space('host', 'role', id, {target: 'guest', role: 'admin'});
  await space('guest', 'kick', id, {target: 'other'});
  await assert.rejects(read('other', path), {code: 'permission-denied'});
  await assert.rejects(read('other', room), {code: 'permission-denied'});
  await space('host', 'transfer', id, {target: 'guest'});
  await assert.rejects(space('host', 'delete', id), /not_allowed/);
  await space('host', 'leave', id);
  await assert.rejects(read('host', path), {code: 'permission-denied'});
  await space('guest', 'delete', id);
  await assert.rejects(read('guest', room), {code: 'permission-denied'});
});

test('personal hides redact the message, quote and inbox without changing the other member or decrementing twice', async () => {
  const id = 'hide-personal';
  const path = `chats/${id}`;
  const room = db.doc(path);
  await room.create({kind: 'direct', participants: ['host', 'guest']});
  const sendText = (key, text, extra = {}) => send('host', id, key, {message: {type: 'text', text, ...extra}});
  const original = await sendText('first', 'Early screening');
  const message = `${path}/messages/${original.id}`;
  const hide = () => commitData(db, claims('guest'), {writes: [{op:'update', path:message, data:{hiddenFor:{$op:'union',value:['guest']}}}]});
  await hide();
  const visible = async (uid, path) => (await read(uid, path)).docs[0].data;
  assert.equal((await visible('guest', path)).lastMessageType, 'deleted');
  assert.equal((await visible('guest', path)).lastMessage, '');
  assert.equal((await visible('host', path)).lastMessage, 'Early screening');
  assert.equal((await visible('guest', message)).text, undefined);
  assert.equal((await visible('host', message)).text, 'Early screening');
  assert.equal((await visible('guest', path)).unread.guest, 0);
  await commitData(db, claims('guest'), {writes: [{op:'update', path:message, data:{hiddenFor:{$op:'remove',value:['guest']}}}]});
  assert.equal((await visible('guest', path)).lastMessage, 'Early screening');
  assert.equal((await visible('guest', path)).unread.guest, 1);
  await hide();
  const reply = await sendText('second', 'Tonight', {replyToId: original.id, replyPreview: 'Early screening'});
  await hide();
  assert.equal((await visible('guest', path)).lastMessage, 'Tonight');
  assert.equal((await visible('guest', `${path}/messages/${reply.id}`)).replyPreview, undefined);
  await nchatMessage.run(request('host', {id, action: 'delete', ids: [original.id]}));
  assert.equal((await visible('guest', path)).unread.guest, 1);
});

test('private read cursor protects new unread and clear removes old text and media without signalling a receipt', async () => {
  const id = 'read-private';
  const path = `chats/${id}`;
  const room = db.doc(path);
  await room.create({kind: 'direct', participants: ['host', 'guest']});
  const first = await send('host', id, 'photo', {message: {type: 'image', text:'poster', mediaUrl:'https://example.test/cinema.jpg'}});
  const photo = `${path}/messages/${first.id}`;
  const mediaUrl = 'https://res.cloudinary.com/nova/image/upload/cinema.jpg';
  const thumbnailUrl = 'https://res.cloudinary.com/nova/image/upload/w_320/cinema.jpg';
  const preview = async uid => (await read(uid, photo)).docs[0].data.thumbnailUrl;
  await db.doc(photo).update({mediaUrl, thumbnailUrl});
  assert.equal(await preview('guest'), thumbnailUrl);
  for (const unsafe of ['https://example.org/tracker', 'http://res.cloudinary.com/image',
    'https://user@res.cloudinary.com/image', 'https://res.cloudinary.com:444/image']) {
    await db.doc(photo).update({thumbnailUrl: unsafe});
    assert.equal(await preview('guest'), undefined);
  }
  await db.doc(photo).update({thumbnailUrl});
  const second = await send('host', id, 'early', {message: {type: 'text', text:'earlier'}});
  const clear = (data) => commitData(db, claims('guest'), {writes: [{op:'update', path, data}]});
  await clear({'unread.guest':0});
  const snapshot = (await read('host', path)).docs[0].data;
  assert.equal(snapshot.lastRead, undefined);
  assert.equal(snapshot.readThrough, undefined);
  await send('host', id, 'new', {message: {type: 'text', text:'newer'}});
  await nchatMessage.run(request('host', {id, action: 'delete', ids: [second.id]}));
  assert.equal((await room.get()).get('unread.guest'), 1);
  await clear({'clearedAt.guest':{$op:'now'}, 'unread.guest':0});
  assert.equal(await preview('guest'), undefined);
  assert.equal(await preview('host'), thumbnailUrl);
  assert.equal((await read('guest', photo)).docs[0].data.mediaUrl, undefined);
  assert.equal((await read('guest', path)).docs[0].data.lastMessage, '');
  assert.equal((await read('host', photo)).docs[0].data.mediaUrl, mediaUrl);
  await assert.rejects(nchatMessage.run(request('guest', {id, action:'pin', msgId:first.id})), /not_allowed/);
});

test('read all pages with ties skips a newer notification and another account', async () => {
  const path = 'users/guest/notifications';
  const createdAt = Timestamp.fromMillis(5000);
  for (let i = 0; i < 43; i++) await db.doc(`${path}/item${i}`).create({createdAt, read: false});
  const spec = {path, where: [['read', '==', false]], order: [['createdAt', 'desc'], ['__name__', 'desc']], limit: 40};
  const first = (await readData(db, claims('guest'), spec)).docs;
  assert.equal(first.length, 40);
  const mark = rows => commitData(db, claims('guest'), {
    writes: rows.map(row => ({path: row.path, op: 'update', data: {read: true}})),
  });
  await mark(first);
  await db.doc(`${path}/new`).create({createdAt: Timestamp.fromMillis(5001), read: false});
  const cursor = first.at(-1);
  const older = (await readData(db, claims('guest'), {...spec, startAfter: [cursor.data.createdAt, cursor.path.split('/').at(-1)]})).docs;
  assert.equal(older.length, 3);
  await mark(older);
  assert.deepEqual((await readData(db, claims('guest'), spec)).docs.map(row => row.path), [`${path}/new`]);
  await assert.rejects(readData(db, claims('other'), spec), {code: 'permission-denied'});
});
