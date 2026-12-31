'use strict';

const {test} = require('node:test');
const assert = require('node:assert/strict');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const {openStore} = require('../nova-store.cjs');
const {session} = require('../nova-access-common.cjs');
const {visibleProfile} = require('../nchat-privacy.cjs');
const {runProfile} = require('../social-profile.cjs');
const {digest} = require('./core/request.cjs');
const {tracking} = require('./tracking.cjs');

const item = {id: 'catalog:episode/one', title: 'Archive', kind: 'anime', poster: '', year: 2020,
  episodeCount: 12, chapterCount: 0, genres: ['Adventure'], studios: [], authors: [], status: 'completed'};
const change = (key, value, at) => ({item, key, value, at});
const progress = (unitId, at, position = 2500) => change('progress', {unitId, position, total: 5000, complete: position === 5000}, at);
const enable = {key: 'enabled', value: true, at: 1};
const claims = uid => ({uid, firebase: {sign_in_provider: 'password'}});

async function setup(t) {
  const dir = mkdtempSync(join(tmpdir(), 'nova-content-tracking-'));
  const db = openStore(join(dir, 'library.sqlite'));
  t.after(async () => {
    await db.terminate();
    rmSync(dir, {recursive: true, force: true});
  });
  for (const uid of ['a', 'b']) await db.doc(`users/${uid}`).set({uid, role: 'member', xp: 11});
  const sync = (changes, after = 0, uid = 'a', account = uid) => db.runTransaction(async tx => {
    const ctx = await session(db, tx, claims(uid));
    const result = await tracking(ctx, {action: 'track.sync', account, owner: uid, locale: 'id', after, changes});
    await ctx.applyRates();
    return result;
  });
  const profile = (action, data = {}, uid = 'a') => runProfile(db, claims(uid), {owner: uid, uid: 'a', action, ...data});
  return {db, sync, profile};
}

test('explicit page bookmarks merge without history, completion, wishlist publication or reading credits', async t => {
  const {db, sync} = await setup(t);
  const book = {...item, id: 'archive:book', kind: 'comic'};
  const mark = (unitId, page, marked, at) => ({item: book, key: 'bookmark', at, value: {unitId, page, marked}});
  const first = await sync([mark('one', 4, true, 2), mark('two', 4, true, 3)]);
  assert.ok(first.rows.every(row => row.type === 'unit' && !row.position && !row.complete));
  assert.deepEqual((await sync([], 0, 'b')).rows, []);
  await sync([mark('one', 4, false, 6)]);
  await sync([mark('one', 7, true, 4), mark('one', 4, true, 5)]);
  const updated = (await sync([], first.after)).rows;
  assert.equal(updated.length, 1);
  assert.deepEqual(updated[0].marks, {'4': -6, '7': 4});
  assert.equal((await db.doc('nova_rank/user/total/a').get()).exists, false);
  assert.equal((await db.collection('users/a/profileWishlist').get()).empty, true);
  await sync([enable, {...progress('one', 7, 3), item: book}]);
  await sync([mark('one', 9, true, 8)]);
  const resumed = (await sync([])).rows.find(row => row.unitId === 'one');
  assert.equal(resumed.position, 3);
  assert.deepEqual(resumed.marks, {'4': -6, '7': 4, '9': 8});
  for (const invalid of [mark('one', 0, true, 9), mark('one', 3001, true, 9), mark('one', 5, 'true', 9),
    {...mark('one', 4, true, 10), item}, mark('', 4, true, 11)]) {
    await assert.rejects(sync([invalid]), {code: 'invalid-argument'});
  }
});

test('webtoon offsets are account-scoped, validated and reset by a newer page-only reader', async t => {
  const {sync} = await setup(t);
  const book = {...item, id: 'archive:book', kind: 'manhwa'};
  const read = (at, fraction) => ({item: book, key: 'progress', at,
    value: {unitId: '1', position: 3, total: 5, complete: false, ...(fraction !== undefined && {fraction})}});
  const response = await sync([enable, read(2, 625000)]);
  assert.equal(response.extendedProgress, true);
  const restore = async () => (await sync([])).rows.find(row => row.type === 'unit');
  assert.equal((await restore()).fraction, 625000);
  assert.deepEqual((await sync([], 0, 'b')).rows, []);
  for (const fraction of [-1, 1.5, 1000001, null, '100']) {
    await assert.rejects(sync([read(3, fraction)]), {code: 'invalid-argument'});
  }
  await assert.rejects(sync([{...read(3, 10), item}]), {code: 'invalid-argument'});
  await sync([read(4)]);
  await sync([read(3, 1000000)]);
  assert.equal((await restore()).fraction, 0);
});

test('only the Asian drama classification travels with series resume records', async t => {
  const {sync} = await setup(t);
  const series = {...item, kind: 'series', collections: ['asian-drama']};
  for (const collections of [[], ['other'], ['asian-drama', 'other'], 'asian-drama']) {
    await assert.rejects(sync([{...progress('1', 2), item: {...series, collections}}]), {code: 'invalid-argument'});
  }
  await assert.rejects(sync([{...progress('1', 2), item: {...series, kind: 'manga'}}]), {code: 'invalid-argument'});
  await sync([enable, {...progress('1', 2), item: series}]);
  await sync([{...progress('1', 3), item: {...item, kind: 'series'}}]);
  const restored = (await sync([])).rows.find(row => row.type === 'item');
  assert.deepEqual(restored.item.collections, ['asian-drama']);
});

test('automatic history is opt-in; replay after revocation cannot re-enable it or grant XP', async t => {
  const {db, sync} = await setup(t);
  assert.deepEqual((await sync([progress('p', 2), change('viewed', true, 3)])).rows, []);
  const result = await sync([enable, progress('p', 4, 5000)]);
  const unit = result.rows.find(r => r.type === 'unit');
  assert.equal(unit.id, item.id);
  assert.equal(unit.complete, true);
  assert.equal((await db.doc('users/a').get()).get('xp'), 11);
  assert.deepEqual((await sync([], 0, 'b')).rows, []);
  await assert.rejects(sync([change('favorite', true, 4)], 0, 'b', 'a'), {code: 'permission-denied'});
  await sync([{...enable, value: false, at: 5}]);
  await sync([enable, progress('q', 6)]);
  const rows = (await sync([])).rows;
  assert.equal(rows.find(r => r.type === 'prefs').enabled, false);
  assert.deepEqual(rows.filter(r => r.type === 'unit').map(r => r.unitId), ['p']);
});

test('offline seeks replace the correct unit without reverting a later resume marker or a separate rating', async t => {
  const {sync} = await setup(t);
  const first = await sync([enable, progress('1', 2), change('rating', 8, 3)]);
  await sync([progress('2', 8), change('rating', 9, 9)]);
  await sync([progress('1', 4, 5000), change('rating', 1, 5)]);
  await sync([progress('1', 4, 5000)]);
  const delta = (await sync([], first.after)).rows;
  assert.equal(delta.find(r => r.type === 'item').last, '2');
  assert.equal(delta.find(r => r.type === 'item').rating, 9);
  assert.equal(delta.find(r => r.type === 'item').finished, 1);
  assert.equal(delta.find(r => r.unitId === '1').position, 5000);
  assert.equal(delta.find(r => r.unitId === '2').position, 2500);
});

test('incremental pages cover every unit including writes while paging a long series', async t => {
  const {sync} = await setup(t);
  await sync([enable]);
  for (let i = 0; i < 60; i += 4) {
    await sync(Array.from({length: 4}, (_, j) => progress(String(i + j), 2 + i + j)));
  }
  const first = await sync([change('favorite', true, 70)]);
  assert.equal(first.more, true);
  const second = await sync([], first.after);
  assert.equal(second.more, false);
  const units = first.rows.concat(second.rows).filter(r => r.type === 'unit');
  assert.deepEqual(new Set(units.map(r => r.unitId)), new Set(Array.from({length: 60}, (_, i) => String(i))));
  assert.equal(second.rows.find(r => r.type === 'item').favorite, true);
});

test('follow uses canonical content hashes and unsubscribe preserves scheduler state and other members', async t => {
  const {sync, db} = await setup(t);
  const root = db.doc(`nova_follows/${digest(item.id)}`);
  await sync([change('following', true, 1)]);
  await root.update({state: {count: 5}});
  await sync([change('following', true, 1)], 0, 'b');
  assert.deepEqual((await root.collection('members').doc('a').get()).data(),
    {enabled: true, contentId: item.id, uid: 'a', locale: 'id'});
  await sync([change('following', false, 3)]);
  await sync([change('following', true, 2)]);
  assert.equal((await root.collection('members').doc('a').get()).exists, false);
  assert.equal((await root.collection('members').doc('b').get()).exists, true);
  assert.equal((await root.get()).get('state.count'), 5);
});

test('wishlist is private by default and public collections never publish automatic history', async t => {
  const {sync, profile} = await setup(t);
  await sync([enable, change('status', 'watching', 3), change('favorite', true, 4), change('review', 'Private note', 5)]);
  assert.deepEqual((await profile('wishlist', {}, 'b')).items, []);
  const [wish] = (await profile('wishlist')).items;
  assert.equal(wish.watchStatus, 'watching');
  assert.equal(wish.favorite, true);
  const edited = await profile('saveWish', {...wish, privacy: 'public', favorite: false, collection: 'Spring'});
  await sync([progress('ep', 10, 5000)]);
  const [shared] = (await profile('wishlist', {}, 'b')).items;
  assert.equal(shared.collection, 'Spring');
  assert.equal(shared.progress, 0);
  assert.equal(shared.review, undefined);
  assert.equal((await sync([])).rows.find(r => r.type === 'item').review, 'Private note');
  assert.equal((await sync([])).rows.find(r => r.type === 'item').favorite, false);
  await profile('deleteWish', edited);
  const row = (await sync([])).rows.find(r => r.type === 'item');
  assert.equal(row.listed, false);
  assert.equal(row.status, '');
  assert.equal(row.last, 'ep');
  assert.deepEqual((await profile('board')).items, []);
});

test('status-only sync preserves manual progress; mixed updates never publish playback history', async t => {
  const {sync, profile} = await setup(t);
  await sync([enable, change('listed', true, 2), progress('ep1', 3, 5000)]);
  const [automatic] = (await profile('wishlist')).items;
  assert.equal(automatic.progress, 1);
  await profile('saveWish', {...automatic, progress: 6});
  await sync([change('status', 'watching', 4)]);
  const [manual] = (await profile('wishlist')).items;
  assert.equal(manual.progress, 6);
  await profile('saveWish', {...manual, privacy: 'public'});
  await sync([change('favorite', true, 5), progress('ep2', 6, 5000)]);
  const [visible] = (await profile('wishlist', {favorite: true}, 'b')).items;
  assert.equal(visible.progress, 6);
  assert.equal(visible.privacy, 'public');
  assert.equal((await sync([])).rows.find(r => r.type === 'item').finished, 2);
});

test('a saved Nova board share creates one private Library entry and tracks edits in both directions', async t => {
  const {sync, profile, db} = await setup(t);
  const shared = {type: 'nova', source: item.kind, ref: item.id, poster: item.poster, title: item.title, url: ''};
  const draft = {shared, privacy: 'private', collection: 'Weekend', progress: 2, total: 12,
    favorite: false, watchStatus: 'watching'};
  const created = await profile('saveWish', draft);
  const afterCreate = (await db.doc('users/a').get()).get('socialRevision');
  await assert.rejects(profile('saveWish', draft), {code: 'already-exists'});
  await assert.rejects(profile('saveWish', {...draft, ...created, watchStatus: 'reading'}), {code: 'invalid-argument'});
  assert.deepEqual((await profile('wishlist', {}, 'b')).items, []);
  assert.deepEqual((await sync([], 0, 'b')).rows, []);
  const first = await sync([]);
  const row = first.rows.find(r => r.type === 'item');
  assert.equal(row.id, item.id);
  assert.equal(row.listed, true);
  assert.equal(row.status, 'watching');
  assert.equal(row.finished, undefined);
  const edited = await profile('saveWish', {...draft, ...created, watchStatus: 'paused', favorite: true, privacy: 'friends'});
  assert.notDeepEqual((await db.doc('users/a').get()).get('socialRevision'), afterCreate);
  const second = await sync([], first.after);
  assert.equal(second.rows[0].status, 'paused');
  assert.equal(second.rows[0].favorite, true);
  assert.deepEqual((await profile('wishlist', {favorite: true}, 'b')).items, []);
  const time = Math.max(...Object.values(second.rows[0].times)) + 1;
  await sync([change('status', 'completed', time), change('favorite', false, time + 1)]);
  const entries = (await profile('wishlist')).items;
  assert.equal(entries.length, 1);
  assert.equal(entries[0].id, created.id);
  assert.equal(entries[0].privacy, 'friends');
  assert.equal(entries[0].collection, 'Weekend');
  assert.equal(entries[0].watchStatus, 'completed');
  assert.equal(entries[0].favorite, false);
  await assert.rejects(profile('deleteWish', edited), {code: 'aborted'});
  await profile('deleteWish', entries[0]);
  const deleted = (await sync([], second.after)).rows.find(r => r.type === 'item');
  assert.equal(deleted.listed, false);
  assert.equal(deleted.favorite, false);
  assert.equal(deleted.status, '');
});

test('reading uses the existing activity and viewing privacy gates', async t => {
  const {db, profile} = await setup(t);
  const user = db.doc('users/a');
  const activity = {kind: 'reading', title: 'Archive'};
  await assert.rejects(profile('activity', activity), {code: 'permission-denied'});
  await user.update({shareActivity: true});
  await profile('activity', activity);
  const view = () => db.runTransaction(async tx => visibleProfile(await session(db, tx, claims('b')), (await tx.get(user)).data(), 'a'));
  assert.equal((await view()).liveActivity.reading.title, 'Archive');
  for (const key of ['watchingPrivacy', 'activityPrivacy']) {
    await db.doc('users/a/nchatSettings/account').set({values: {[key]: 'nobody'}});
    assert.equal((await view()).liveActivity, undefined);
  }
});

test('malformed statuses and media payloads roll back the whole batch', async t => {
  const {sync} = await setup(t);
  for (const malformed of [change('status', 'reading', 4), change('xp', 1000, 5),
    {...progress('x', 2), item: {...item, sources: []}}, progress('x', 3, 5001)]) {
    await assert.rejects(sync([enable, malformed]), {code: 'invalid-argument'});
  }
  assert.deepEqual((await sync([])).rows, []);
});
