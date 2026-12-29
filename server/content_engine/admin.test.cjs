'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const {openStore} = require('../nova-store.cjs');
const {session, Timestamp} = require('../nova-access-common.cjs');
const {titleKey} = require('../../functions/lib/src/requests/policy.js');
const {ContentEngine} = require('./core/engine.cjs');
const {admin, moderate, observe, verifyRequests} = require('./admin.cjs');

async function setup(t) {
  const dir = mkdtempSync(join(tmpdir(), 'nova-repairs-'));
  const db = openStore(join(dir, 'test.sqlite'));
  t.after(async () => {
    await db.terminate();
    rmSync(dir, {recursive: true, force: true});
  });
  for (const uid of ['first', 'second', 'manager']) {
    await db.doc(`users/${uid}`).set({role: uid === 'manager' ? 'administrator' : 'member'});
  }
  const call = (uid, action, data = {}) => db.runTransaction(async tx => {
    const ctx = await session(db, tx, {uid, firebase: {sign_in_provider: 'password'}});
    ctx.canManage = (await ctx.profile()).role === 'administrator';
    const result = await admin(ctx, {action, owner: uid, ...data});
    await ctx.applyRates();
    return result;
  });
  const manage = (action, data) => call('manager', `admin.${action}`, data);
  return {db, call, manage};
}

const film = {id: 'movies:original', title: 'Spring', year: 2020, kind: 'movie', duration: 90,
  url: 'https://example.org/spring', sources: [{format: 'mp4', url: 'https://example.org/video.mp4', license: 'CC0'}]};
const problem = {contentId: film.id, title: film.title, issue: 'missingSubtitle', unitId: '2', note: 'Indonesian'};

test('repair reports bind owner, coalesce the same user and guard every admin action', async t => {
  const {db, call, manage} = await setup(t);
  await assert.rejects(call('first', 'report.create', {...problem, owner: 'second'}), {code: 'permission-denied'});
  for (const action of ['queue', 'rules', 'scan', 'moderate', 'review']) {
    await assert.rejects(call('first', `admin.${action}`, {canManage: true}), {code: 'permission-denied'});
  }
  await assert.rejects(call('first', 'report.create', {...problem, issue: 'missingChapter', note: ''}), {code: 'invalid-argument'});
  const first = await call('first', 'report.create', {...problem, reporterId: 'manager', status: 'resolved'});
  assert.deepEqual(await call('first', 'report.create', problem), {id: first.id, duplicate: true});
  const second = await call('second', 'report.create', problem);
  assert.notEqual(first.id, second.id);
  const {items} = await manage('queue', {status: 'open'});
  assert.deepEqual(items.map(item => item.reporterId).sort(), ['first', 'second']);
  await manage('review', {id: first.id, version: 1, status: 'working'});
  await assert.rejects(manage('review', {id: first.id, version: 1, status: 'dismissed'}), {code: 'aborted'});
  await manage('review', {id: first.id, version: 2, status: 'resolved', resolution: 'Restored'});
  assert.equal((await manage('queue', {status: 'resolved'})).items[0].resolution, 'Restored');
  await db.doc('users/manager').update({role: 'member'});
  await assert.rejects(manage('queue', {status: 'open'}), {code: 'permission-denied'});
});

test('moderation is versioned, reversible and applies to id-only and related catalog results', async t => {
  const {db, manage} = await setup(t);
  const contentId = film.id;
  const edit = (version, patch) => manage('moderate', {contentId, version, patch});
  await assert.rejects(edit(0, {sources: []}), {code: 'invalid-argument'});
  await assert.rejects(edit(0, {duplicateOf: contentId}), {code: 'invalid-argument'});
  await edit(0, {title: 'Springtime', year: 2021});
  assert.equal((await manage('scan', {contentId})).rule.version, 1);
  const [corrected] = await moderate(db, [film]);
  assert.deepEqual(corrected, {...film, title: 'Springtime', year: 2021});
  await assert.rejects(edit(0, {hidden: true}), {code: 'aborted'});
  await edit(1, {hidden: true});
  assert.deepEqual(await moderate(db, [{id: contentId}]), []);
  const sibling = {id: 'movies:sibling', related: [film]};
  assert.deepEqual(await moderate(db, [sibling]), [{id: sibling.id, related: []}]);
  await edit(2, {});
  assert.deepEqual((await manage('rules')).items, []);
  assert.deepEqual(await moderate(db, [film]), [film]);
  await assert.rejects(edit(0, {hidden: true}), {code: 'aborted'});
  await edit(3, {duplicateOf: sibling.id});
  assert.deepEqual(await moderate(db, [film, {id: sibling.id}]), [{id: sibling.id}]);
});

test('interior gaps respect season boundaries, duplicates survive separate sync runs, dismissal is stable', async t => {
  const {db, manage} = await setup(t);
  const serial = {id: 'shows:one', title: 'One', kind: 'series', units: [
    {season: 1, number: 10}, {season: 2, number: 2}, {season: 2, number: 4}, {season: 1, number: 9},
  ]};
  const book = {id: 'books:two', title: 'Two', kind: 'comic', units: [{number: 8}, {number: 5}]};
  await observe(db, [null, {}, film, serial, book]);
  const remake = {...film, id: 'movies:remake', year: 2022};
  const duplicate = {...film, id: 'movies:another'};
  await observe(db, [remake, duplicate]);
  const {items} = await manage('queue', {status: 'open'});
  assert.deepEqual(items.map(item => item.issue).sort(), ['duplicate', 'missingChapter', 'missingEpisode']);
  assert.equal(items.find(item => item.issue === 'missingChapter').location, '6–7');
  assert.equal(items.find(item => item.issue === 'missingEpisode').location, 'S2 · 3');
  const match = items.find(item => item.issue === 'duplicate');
  assert.equal(match.duplicateOf, film.id);
  await manage('review', {id: match.id, version: 1, status: 'dismissed'});
  await observe(db, [serial, duplicate, book]);
  assert.equal((await manage('queue', {status: 'open'})).items.length, 2);
});

test('request completion requires unambiguous full media and does not overwrite votes or notify another account', async t => {
  const {db} = await setup(t);
  const ref = db.doc('content_requests/film');
  const request = {category: 'film', type: 'movie', title: film.title, year: film.year, count: 90,
    status: 'processing', requesterId: 'first', priority: 'high', votes: 17, timeline: [{status: 'pending'}],
    duplicateKey: titleKey('film', film.title)};
  await ref.set(request);
  await observe(db, [film]);
  assert.equal((await ref.get()).get('status'), 'processing');
  await db.doc('request_records/film').set({source: ref.path});
  for (const page of [
    [{...film, sources: []}], [{...film, year: 2021}], [{...film, trailer: film.sources[0].url}],
    [{...film, sources: [{...film.sources[0], expiresAt: 1}]}], [film, {...film, id: 'movies:another'}],
  ]) await observe(db, page);
  assert.equal((await ref.get()).get('status'), 'processing');
  await db.doc('users/first').update({standing: 'suspended'});
  await observe(db, [film]);
  assert.equal((await ref.get()).get('status'), 'processing');
  await db.doc('users/first').update({standing: 'active'});
  await Promise.all([observe(db, [film]), observe(db, [film])]);
  const current = (await ref.get()).data();
  assert.equal(current.status, 'completed');
  assert.equal(current.contentId, film.id);
  assert.equal(current.votes, 17);
  assert.equal(current.priority, 'high');
  assert.deepEqual(current.timeline.map(entry => entry.status), ['pending', 'completed']);
  assert.ok(current.feedKeys.includes('film:completed:ufirst'));
  const notices = await db.collection('users/first/request_updates').get();
  assert.equal(notices.size, 1);
  assert.equal(notices.docs[0].get('requestId'), ref.id);
  assert.ok(notices.docs[0].get('at') instanceof Timestamp);
  assert.ok((await db.collection('users/second/request_updates').get()).empty);
});

test('paginated repairs preserve equal timestamps and never cross status filters', async t => {
  const {db, manage} = await setup(t);
  const batch = db.batch();
  for (let i = 0; i < 35; i++) {
    batch.create(db.doc(`content_repairs/r${i}`), {contentId: `shows:${i}`, issue: 'missingEpisode',
      title: String(i), status: i ? 'open' : 'resolved', updatedAt: 100});
  }
  await batch.commit();
  const first = await manage('queue', {status: 'open'});
  const second = await manage('queue', {status: 'open', cursor: first.cursor});
  assert.equal(second.cursor, null);
  const ids = new Set([...first.items, ...second.items].map(entry => entry.id));
  assert.equal(ids.size, 34);
  assert.equal(ids.has('r0'), false);
});

test('scheduled verification resumes only missing chapters and rechecks cancellation after network work', async t => {
  const {db} = await setup(t);
  const preview = {id: 'books:series', title: 'Night Road', year: 2017, kind: 'comic', chapterCount: 3,
    playable: true, url: 'https://example.org/series'};
  const detail = {...preview, units: [1, 2, 3].map(number => ({id: String(number), number}))};
  const ref = db.doc('content_requests/book');
  await ref.set({type: 'comic', category: 'comic', status: 'pending', requesterId: 'first', title: preview.title,
    year: preview.year, count: 3, duplicateKey: titleKey('comic', preview.title)});
  await db.doc('request_records/book').set({source: ref.path});
  const checked = [];
  let cancel = false;
  const books = {id: 'books', kinds: ['comic'], site: 'https://example.org/', name: 'Books',
    hosts: ['example.org'], license: 'CC0', search: async () => ({items: [preview]}), detail: async () => detail,
    async resolve({unitId}) {
      checked.push(unitId);
      if (cancel) await ref.update({status: 'cancelled', duplicateKey: ''});
      return {id: unitId, license: 'CC0', pages: [`https://example.org/${unitId}.jpg`]};
    }};
  const engine = new ContentEngine({db, providers: [books], moderate, observe});
  await verifyRequests(engine, [preview]);
  assert.deepEqual(checked, ['1', '2']);
  assert.equal((await ref.get()).get('status'), 'pending');
  cancel = true;
  await verifyRequests(engine, [preview]);
  assert.deepEqual(checked, ['1', '2', '3']);
  assert.equal((await ref.get()).get('status'), 'cancelled');
  assert.ok((await db.collection('users/first/request_updates').get()).empty);
});

test('partial chapter pages cannot complete a multi-chapter request', async t => {
  const {db} = await setup(t);
  const book = {id: 'comics:two', kind: 'comic', title: 'Two', year: 1999, chapterCount: 2,
    url: 'https://example.org/two', units: [1, 2].map(number => ({id: String(number), number, license: 'CC0',
      pages: [`https://example.org/${number}.png`]}))};
  const ref = db.doc('content_requests/book');
  await ref.set({type: 'comic', category: 'comic', status: 'pending', requesterId: 'first', title: book.title,
    year: book.year, count: 2, duplicateKey: titleKey('comic', book.title)});
  await db.doc('request_records/book').set({source: ref.path});
  await observe(db, [{...book, units: book.units.slice(1)}]);
  await observe(db, [{...book, units: [book.units[0], book.units[0]]}]);
  for (const invalid of [{pageCount: 2}, {drm: true}, {playable: false}, {release: 'invalid'}]) {
    await observe(db, [{...book, units: [book.units[0], {...book.units[1], ...invalid}]}]);
  }
  assert.equal((await ref.get()).get('status'), 'pending');
  await observe(db, [book]);
  assert.equal((await ref.get()).get('status'), 'completed');
});
