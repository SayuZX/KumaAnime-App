'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {mkdtempSync, rmSync} = require('node:fs');
const {join} = require('node:path');
const {tmpdir} = require('node:os');
const directory = mkdtempSync(join(tmpdir(), 'nova-seasonal-'));
process.env.NOVA_DATABASE = join(directory, 'progress.sqlite');
const {db} = require('../functions/lib/src/core/firebase.js');
const {novaProgression, settleMilestones} = require('./progression.cjs');
const {commitData, readData} = require('./nova-access.cjs');
const calendar = require('../assets/seasonal/calendar.json');

const config = db.doc('app_config/nova_seasonal');
const midnight = Date.UTC(2026, 11, 31, 17);
const version = {seasonalVersion: 1};
const token = uid => ({uid, firebase: {sign_in_provider: 'password'}});
const run = (uid, action, fields = {}) => novaProgression.run({auth: {uid, token: token(uid)}, data: {owner: uid, action, ...fields}});
const shelf = uid => run(uid, 'badges', version);
const equip = (uid, equipped) => run(uid, 'equipBadges', {...version, equipped});
const ack = (uid, ids) => run(uid, 'ackBadges', {...version, ids});
const visit = (viewer, uid) => run(viewer, 'state', {uid, rankVersion: 2});
const rows = async (viewer, uid) => (await run(viewer, 'badgeRows', {uids: [uid]})).rows[uid];
const member = (uid, extra = {}) => db.doc(`users/${uid}`).create({uid, role: 'member', anonymous: false, xp: 0, ...extra});
const get = async path => (await db.doc(path).get()).data();
const denied = call => assert.rejects(call, {code: 'permission-denied'});
const invalid = call => assert.rejects(call, {code: 'invalid-argument'});
const seasonalIds = state => state.seasonal.map(row => row.id);
const newYear = {id: 'nova_day_01', at: midnight, date: '2027-01-01', title: 'Tahun Baru 2027', holiday: true};

test.beforeEach(t => t.mock.timers.enable({apis: ['Date'], now: midnight - 7_200_000}));
test.afterEach(() => config.delete());
test.after(async () => {
  await db.terminate();
  rmSync(directory, {recursive: true, force: true});
});

test('WIB midnight grants only today to each signed-in account, once under concurrent sessions and without XP', async t => {
  const uid = 'midnight';
  await member(uid, {xp: 123});
  t.mock.timers.setTime(midnight - 1);
  const before = await shelf(uid);
  assert.deepEqual(before.seasonal, []);
  const prior = (await get(`quest_states/${uid}`)).progressionAt;
  t.mock.timers.tick(1);
  const results = await Promise.all([shelf(uid), shelf(uid), shelf(uid)]);
  for (const state of results) {
    assert.deepEqual(state.seasonal, [newYear]);
    assert.deepEqual(state.fresh, [newYear.id]);
    assert.deepEqual(state.inventory, before.inventory);
    assert.equal(state.xp, 123);
  }
  const revision = (await get(`quest_states/${uid}`)).progressionAt;
  assert(!revision.isEqual(prior));
  assert((await get(`users/${uid}`)).socialRevision);
  assert.equal((await get(`users/${uid}`)).xp, 123);
  assert.equal(await get(`nova_rank/user/total/${uid}`), undefined);
  t.mock.timers.tick(5000);
  assert.deepEqual((await shelf(uid)).seasonal, [newYear]);
  assert((await get(`quest_states/${uid}`)).progressionAt.isEqual(revision));
  assert.deepEqual((await ack(uid, [newYear.id])).fresh, []);
  t.mock.timers.setTime(midnight + 86_400_000);
  await member('missed');
  assert.deepEqual((await shelf('missed')).seasonal, []);
  assert.deepEqual((await shelf(uid)).seasonal, [newYear]);
  t.mock.timers.setTime(Date.UTC(2027, 0, 4, 17));
  const multi = await shelf('missed');
  assert.deepEqual(seasonalIds(multi), ['nova_day_02', 'nova_day_82']);
  assert.deepEqual(multi.seasonal.map(row => row.holiday), [true, false]);
  assert.deepEqual(multi.fresh, seasonalIds(multi));
  assert.deepEqual((await ack('missed', ['nova_day_82'])).fresh, ['nova_day_02']);
});

test('the bundled calendar grants all 112 designs and retains each first occasion across repeats and year rollover', async t => {
  const uid = 'completionist';
  await member(uid);
  const first = new Map();
  for (const [date, occasions] of Map.groupBy(calendar, row => row.date)) {
    const at = Date.parse(`${date}T00:00:00+07:00`);
    t.mock.timers.setTime(at);
    const state = await shelf(uid);
    for (const {asset, title, holiday} of occasions) {
      const id = `nova_day_${asset.split('.')[0]}`;
      if (!first.has(id)) first.set(id, {id, title, date, at, holiday});
      assert.deepEqual(state.seasonal.find(row => row.id === id), first.get(id));
    }
    assert.equal(state.seasonal.length, first.size);
  }
  assert.equal(first.size, 112);
  const last = await ack(uid, [...first.keys()]);
  assert.deepEqual(last.fresh, []);
  assert.equal(last.xp, 0);
  t.mock.timers.setTime(Date.UTC(2027, 11, 31, 17));
  await member('nextYear');
  assert.deepEqual((await shelf('nextYear')).seasonal, []);
  assert.deepEqual((await shelf(uid)).seasonal, last.seasonal);
  assert.deepEqual((await shelf(uid)).fresh, []);
});

test('only badges can grant: no anonymous, delegated, client-dated, worker, login, claim or visitor awards', async t => {
  t.mock.timers.setTime(midnight);
  const uid = 'protected';
  await member(uid, {emailVerified: true});
  await member('viewer');
  const data = {action: 'badges', owner: uid, ...version};
  await assert.rejects(novaProgression.run({data}), {code: 'unauthenticated'});
  await denied(novaProgression.run({auth: {uid, token: {firebase: {sign_in_provider: 'anonymous'}}}, data}));
  await denied(run('viewer', 'badges', {owner: uid, ...version}));
  await member('anonymous', {anonymous: true});
  await denied(shelf('anonymous'));
  for (const fields of [{uid: 'viewer'}, {date: '2027-01-05'}, {now: midnight}, {at: midnight}, {asset: '02.webp'},
    {zone: 'WIT'}, {seasonal: [newYear]}, {seasonalVersion: 2}, {seasonalVersion: '1'}]) {
    await invalid(run(uid, 'badges', {...version, ...fields}));
  }
  await invalid(run(uid, 'state', version));
  await denied(equip(uid, [newYear.id]));
  await run(uid, 'login');
  await run(uid, 'state', {rankVersion: 2});
  const user = await get(`users/${uid}`);
  await db.runTransaction(tx => settleMilestones(tx, uid, user, 1, midnight));
  const state = await ack(uid, []);
  assert.deepEqual(state.seasonal, []);
  const key = state.events.find(row => row.id === 'first_journey').key;
  assert.deepEqual((await run(uid, 'claimBadgeEvent', {...version, key})).seasonal, []);
  assert.deepEqual((await equip(uid, ['nova_bronze'])).seasonal, []);
  assert.deepEqual((await visit('viewer', uid)).seasonal, []);
  assert.deepEqual(await rows('viewer', uid), ['nova_bronze']);
  assert.equal(await get('nova_progression/viewer'), undefined);
  assert.deepEqual((await shelf(uid)).seasonal, [newYear]);
  assert.deepEqual((await run(uid, 'claimBadgeEvent', {...version, key})).seasonal, [newYear]);
});

test('old clients cannot erase hidden fresh or featured IDs; mixed equipment obeys the same five-slot cap', async t => {
  const uid = 'legacy';
  await member(uid, {xp: 3500});
  t.mock.timers.setTime(Date.UTC(2027, 0, 4, 17));
  const old = await run(uid, 'badges');
  assert(!Object.hasOwn(old, 'seasonal'));
  assert.deepEqual(old.fresh, []);
  const ids = ['nova_day_02', 'nova_day_82'];
  const mixed = [ids[0], 'nova_gold', ids[1], 'nova_silver', 'nova_bronze'];
  await invalid(equip(uid, [...mixed, 'nova_platinum']));
  await invalid(equip(uid, [ids[0], ids[0]]));
  await denied(equip(uid, ['nova_day_01']));
  const next = await equip(uid, mixed);
  assert.deepEqual(next.equipped, mixed);
  assert.deepEqual(next.fresh, ids);
  assert.deepEqual(next.inventory, old.inventory);
  const legacy = await run(uid, 'ackBadges', {ids});
  assert.deepEqual(legacy.fresh, []);
  assert.deepEqual(legacy.equipped, ['nova_gold', 'nova_silver', 'nova_bronze']);
  await invalid(run(uid, 'equipBadges', {equipped: [...legacy.equipped, 'nova_platinum']}));
  await denied(run(uid, 'equipBadges', {equipped: ids}));
  assert.deepEqual((await run(uid, 'equipBadges', {equipped: []})).equipped, []);
  const restored = await shelf(uid);
  assert.deepEqual(restored.equipped, ids);
  assert.deepEqual(restored.fresh, ids);
  assert.deepEqual((await ack(uid, ids)).fresh, []);
  assert.deepEqual((await equip(uid, [])).equipped, []);
  assert.deepEqual((await shelf(uid)).fresh, []);
});

test('visitor state and badge rows share privacy, mutual friendship and both block directions', async t => {
  const uid = 'profile', viewer = 'guest';
  await member(uid);
  await member(viewer);
  t.mock.timers.setTime(Date.UTC(2027, 0, 4, 17));
  const state = await shelf(uid);
  const equipped = ['nova_bronze', 'nova_day_82'];
  await equip(uid, equipped);
  const visible = async () => {
    const profile = await visit(viewer, uid);
    assert.deepEqual(profile.seasonal, state.seasonal);
    assert.deepEqual(profile.equippedSeasonal, ['nova_day_82']);
    assert.deepEqual(profile.fresh, []);
    assert.deepEqual(await rows(viewer, uid), equipped);
  };
  const hidden = async () => {
    await denied(visit(viewer, uid));
    assert.deepEqual(await rows(viewer, uid), []);
  };
  await visible();
  assert(!Object.hasOwn(await run(viewer, 'state', {uid}), 'seasonal'));
  for (const privacy of ['nobody', 'friends']) {
    await run(uid, 'showcase', {privacy, pinned: []});
    await hidden();
  }
  await db.doc(`users/${uid}/friends/${viewer}`).set({status: 'accepted'});
  await hidden();
  await db.doc(`users/${viewer}/friends/${uid}`).set({status: 'accepted'});
  await visible();
  for (const key of ['activityPrivacy', 'achievementPrivacy']) {
    await db.doc(`users/${uid}/nchatSettings/account`).set({values: {[key]: 'nobody'}});
    await hidden();
  }
  await db.doc(`users/${uid}/nchatSettings/account`).delete();
  for (const path of [`users/${uid}/blocks/${viewer}`, `users/${viewer}/blocks/${uid}`]) {
    await db.doc(path).set({});
    await hidden();
    await db.doc(path).delete();
  }
  await visible();
  assert.deepEqual((await shelf(uid)).fresh, seasonalIds(state));
});

test('server-only config replaces whole years, switches Indonesian zones and persists translated leap-day receipts', async t => {
  const uid = 'zones';
  await member(uid);
  const leap = {date: '2028-02-29', asset: '112.webp', holiday: false, title: ' Hari Kabisat ', titleEn: ' Leap Day '};
  const data = {zone: 'WITA', calendars: {2028: [leap]}};
  await config.set(data);
  assert.deepEqual((await readData(db, token(uid), {path: config.path})).docs[0].data, data);
  await denied(commitData(db, token(uid), {writes: [{op: 'set', path: config.path, data: {zone: 'WIT'}}]}));
  await denied(commitData(db, token(uid), {writes: [{op: 'set', path: `nova_progression/${uid}`, data: {seasonalBadges: {[newYear.id]: newYear}}}]}));
  assert.deepEqual((await shelf(uid)).seasonal, []);
  await config.set({zone: 'WIT', calendars: {2027: []}});
  assert.deepEqual((await shelf(uid)).seasonal, []);
  const replacement = {date: '2027-01-01', asset: '110.webp', title: 'Hari Nova', holiday: false};
  await config.set({zone: 'WIT', calendars: {2027: [replacement, {...replacement, holiday: true, asset: '111.webp'}]}});
  await member('replacement');
  assert.deepEqual(seasonalIds(await shelf('replacement')), ['nova_day_111', 'nova_day_110']);
  await config.set({zone: 'WIT'});
  assert.deepEqual((await shelf(uid)).seasonal, [{...newYear, at: midnight - 7_200_000}]);
  await member('bali');
  await config.set(data);
  t.mock.timers.tick(3_600_000);
  assert.deepEqual((await shelf('bali')).seasonal, [{...newYear, at: midnight - 3_600_000}]);
  const at = Date.UTC(2028, 1, 28, 16);
  t.mock.timers.setTime(at - 1);
  assert.deepEqual(seasonalIds(await shelf(uid)), [newYear.id]);
  t.mock.timers.tick(1);
  const earned = await shelf(uid);
  assert.deepEqual(earned.seasonal[1], {id: 'nova_day_112', date: leap.date, title: 'Hari Kabisat', titleEn: 'Leap Day', holiday: false, at});
  await config.set({calendars: {2028: []}});
  assert.deepEqual((await shelf(uid)).seasonal, earned.seasonal);
  await config.delete();
  assert.deepEqual((await shelf(uid)).seasonal, earned.seasonal);
});

test('any malformed calendar invalidates the complete override, including the selected zone', async t => {
  const event = {date: '2028-02-29', asset: '01.webp', title: 'Hari Kabisat', holiday: true};
  const malformed = [{zone: null}, {zone: 'wita'}, {calendars: null}, {calendars: []}, {calendars: {2026: []}},
    {calendars: {2100: []}}, {calendars: {'02028': []}}, {calendars: {2028: {}}}, {calendars: {2028: [event, event]}},
    {calendars: Object.fromEntries(Array.from({length: 9}, (_, i) => [2027 + i, []]))},
    {calendars: {2028: Array.from({length: 513}, (_, i) => ({...event,
      asset: `${String(i % 100 + 1).padStart(2, '0')}.webp`, date: `2028-01-0${1 + Math.floor(i / 100)}`}))}},
    ...[{date: '2028-02-30'}, {date: '2027-02-28'}, {date: '2028-2-29'}, {title: ' '}, {title: 'x'.repeat(121)},
      {titleEn: null}, {titleEn: ''}, {holiday: 1}, {asset: '1.webp'}, {asset: '113.webp'}, {asset: '../01.webp'}]
      .map(patch => ({calendars: {2028: [{...event, ...patch}]}}))];
  let i = 0;
  for (const patch of malformed) {
    const uid = `invalid${i++}`;
    await member(uid);
    await config.set({zone: 'WIT', ...patch});
    assert.deepEqual((await shelf(uid)).seasonal, [], uid);
  }
  t.mock.timers.setTime(midnight);
  await config.set({calendars: {2027: [], 2028: [{...event, date: '2028-04-31'}]}});
  assert.deepEqual((await shelf('invalid0')).seasonal, [newYear]);
});
