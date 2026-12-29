'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const {Timestamp} = require('./nova-access-common.cjs');
const {openStore} = require('./nova-store.cjs');
const {search} = require('./nchat-search.cjs');

async function fixture(t) {
  const dir = mkdtempSync(join(tmpdir(), 'nova-search-'));
  const db = openStore(join(dir, 'test.sqlite'));
  t.after(async () => { await db.terminate(); rmSync(dir, {recursive: true, force: true}); });
  await db.doc('users/me').create({role: 'member'});
  await db.doc('chats/room').create({participants: ['me', 'you'], kind: 'direct', clearedAt: {me: new Timestamp(100, 0)}});
  const claims = {uid: 'me', firebase: {sign_in_provider: 'password'}};
  const query = (patch = {}) => search(db, claims, {owner: 'me', action: 'messages', rooms: ['room'], query: 'hello', kind: 'messages', ...patch});
  const add = (id, data = {}, room = 'room') => db.doc(`chats/${room}/messages/${id}`).create({
    createdAt: new Timestamp(110, 1000), senderId: 'you', text: 'Hello', type: 'text', ...data,
  });
  return {db, query, add};
}

test('cross-room search keeps exact cursors and hidden rows never reappear in saved messages', async t => {
  const {query, add, db} = await fixture(t);
  for (let i = 0; i < 27; i++) await add(`m${i}`);
  await add('cleared', {createdAt: new Timestamp(100, 0)});
  await add('hidden', {hiddenFor: ['me']});
  await add('deleted', {deleted: true});
  await add('expired', {expiresAt: new Timestamp(120, 0)});
  const first = await query();
  assert.equal(first.hits.length, 24);
  const second = await query({cursor: first.next});
  assert.deepEqual([...first.hits, ...second.hits].map(row => row.id).sort(), Array.from({length: 27}, (_, i) => `m${i}`).sort());
  const saved = {action: 'saved', refs: ['room/cleared', 'room/hidden', 'room/deleted', 'room/expired', 'room/m0']};
  assert.deepEqual((await query(saved)).hits.map(row => row.id), ['m0']);
  await db.doc('chats/room').update({participants: ['you']});
  assert.deepEqual((await query(saved)).hits, []);
  assert.deepEqual((await query({cursor: first.next})).hits, []);
});

test('media, filenames, links and time filters are distinct', async t => {
  const {query, add} = await fixture(t);
  await add('file', {type: 'file', fileName: 'Minutes.PDF', text: ''});
  await add('voice', {type: 'audio'});
  await add('link', {text: 'https://example.test'});
  await add('photo', {type: 'image'});
  for (const [kind, id] of [['files', 'file'], ['audio', 'voice'], ['links', 'link'], ['media', 'photo']]) {
    assert.deepEqual((await query({kind, query: kind === 'files' ? 'pdf' : ''})).hits.map(row => row.id), [id]);
  }
  assert.deepEqual((await query({query: '', until: 110000})).hits, []);
  assert.deepEqual((await query({query: '', from: 110001})).hits, []);
});

test('message requests exclude prior replies and friends; profile queries return only identifiers', async t => {
  const {db, query, add} = await fixture(t);
  await db.doc('chats/room').update({lastSenderId: 'you', lastMessageAt: new Timestamp(110, 0)});
  await db.doc('users/you').create({displayName: 'Reader', username: 'reader', email: 'private@example.test'});
  await add('first');
  assert.deepEqual((await query({action: 'requests'})).rooms, ['room']);
  await db.doc('users/me/friends/you').create({status: 'accepted'});
  assert.deepEqual((await query({action: 'requests'})).rooms, []);
  await db.doc('users/me/friends/you').delete();
  await add('sent', {senderId: 'me'});
  assert.deepEqual((await query({action: 'requests'})).rooms, []);
  assert.deepEqual((await query({action: 'people', query: 'you'})).rows, ['you']);
  assert.deepEqual((await query({action: 'people', query: 'reader'})).rows, ['you']);
  await db.doc('users/me/blocks/you').create({});
  assert.deepEqual((await query({action: 'people', query: 'you'})).rows, []);
  assert.deepEqual((await query()).hits, []);
});
