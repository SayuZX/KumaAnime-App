'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {mkdtempSync, rmSync} = require('node:fs');
const {join} = require('node:path');
const {tmpdir} = require('node:os');
const volumeOne = require('../assets/nova_badges/catalog.json');
const volumeTwo = require('../assets/nova_badges_v2/catalog.json');
const dir = mkdtempSync(join(tmpdir(), 'nova-catalog-'));
process.env.NOVA_DATABASE = join(dir, 'catalog.sqlite');
const {badgeCatalog, claimMetrics} = require('./badge-catalog.cjs');
const {db} = require('../functions/lib/src/core/firebase.js');
const {windowAt} = require('../functions/lib/src/quests/progress.js');
const now = Date.UTC(2026, 11, 31, 23, 59, 59, 999);
const day = 86400000;
const read = (config = {}, time = now) => badgeCatalog(time, config, {strict: true});
const find = (rows, id) => rows.find(row => row.id === id);
const local = {en: 'Read 7 chapters.', id: 'Baca 7 bab.'};
const custom = {id: 'nova_seven_chapters', group: 'screen', name: {en: 'Bookworm', id: 'Kutu buku'},
  asset: 'https://res.cloudinary.com/nova/image/upload/v3/seven.webp', metric: 'reading', target: 7,
  period: 'weekly', requirement: local, rarity: 'epic'};
const event = {id: 'reading_week', kind: 'event', title: custom.name, description: local, banner: custom.asset,
  badgeIds: [custom.id], metric: 'reading', target: 7, period: 'weekly', xp: 10};

test.after(async () => {
  await db.terminate();
  rmSync(dir, {recursive: true, force: true});
});

test('the server preserves both original mobile catalogs including Kitsune and distinct rank identities', () => {
  const {badges} = read();
  const original = [...volumeOne.badges, ...volumeTwo.badges];
  assert.equal(original.length, 76);
  assert.equal(new Set(badges.map(item => item.id)).size, original.length);
  assert.deepEqual(badges.map(({id, group, asset, name, tier}) => ({id, group, asset, name, ...(tier ? {tier} : {})})), original);
  for (const row of badges) {
    assert.ok(row.requirement.en.trim() && row.requirement.id.trim(), row.id);
    assert.ok(row.target > 0 || row.id === 'nova_bronze', row.id);
  }
  for (const [id, metric, target] of [
    ['nova_screen_kitsune', 'movie', 5], ['nova_screen_marathon', 'maxDailyAnime', 10],
    ['nova_music_audiophile', 'musicSeconds', 360000], ['nova_music_soundwave', 'musicUnique', 50],
    ['nova_music_composer', 'musicPlaylistSize', 50], ['nova_nchat_on_call', 'callSeconds', 3600],
    ['nova_a_familiar_voice', 'callSeconds', 600], ['nova_double_feature', 'maxDailyMovies', 2],
    ['nova_achievements_legend', 'milestones', 100], ['nova_legend', 'xp', 100000],
    ['nova_achievements_diamond', 'diamond', 1], ['nova_diamond', 'xp', 7500],
    ['nova_screen_manga_reader', 'mangaChapters', 50], ['nova_page_turner', 'reading', 25],
  ]) {
    const rule = find(badges, id);
    assert.deepEqual([rule.metric, rule.target], [metric, target], id);
  }
  assert.equal(find(badges, 'nova_hidden_achievement').hidden, true);
  assert.deepEqual(badges.filter(b => b.revocable).map(b => b.metric), ['premium', 'verified', 'creator', 'moderator', 'developer']);
});

test('every claim-only badge has an attainable reward, all events link back to real assets, and season goals are complete', () => {
  const {badges, events, missions} = read();
  const offers = [...events, ...missions];
  assert.equal(events.length, 15);
  assert.equal(new Set(offers.map(item => item.key)).size, offers.length);
  assert.deepEqual(new Set(missions.map(item => item.kind)), new Set(['daily', 'weekly', 'monthly', 'seasonal', 'permanent',
    'secret', 'community', 'clan', 'premium', 'world']));
  for (const item of offers) {
    assert.ok(badges.some(badge => badge.asset === item.banner), item.id);
    assert.ok(!claimMetrics.has(item.metric), item.id);
    for (const id of item.badgeIds) assert.ok(find(badges, id), id);
  }
  for (const row of badges) {
    if (claimMetrics.has(row.metric)) assert.ok(offers.some(item => item.badgeIds.includes(row.id)), row.id);
    if (row.eventId) assert.ok(find(events, row.eventId).badgeIds.includes(row.id), row.id);
  }
  assert.equal(find(missions, 'premium').premium, true);
  assert.equal(find(events, 'clan_championship').metric, 'championshipWin');
  assert.equal(find(events, 'seasonal_star_challenge').target, missions.filter(row => row.kind === 'seasonal').length);
  assert.equal(find(read({missions: []}).events, 'seasonal_star_challenge'), undefined);
});

test('campaign boundaries and receipt keys follow UTC resets, never the fetch timestamp', () => {
  const january = now + 1;
  const before = read();
  const after = read({}, january);
  const newYear = find(before.events, 'new_year_2027');
  assert.deepEqual([newYear.start, newYear.end], [january, january + day]);
  assert.equal(find(after.events, newYear.id).key, newYear.key);
  assert.equal(find(read({}, newYear.end).events, newYear.id).end, newYear.end);
  assert.equal(find(before.events, 'anniversary').start, january);
  assert.equal(find(after.events, 'anniversary').end, Date.UTC(2027, 1, 1));
  const weekend = find(before.events, 'weekend_movie_night');
  assert.equal(weekend.start, Date.UTC(2027, 0, 2));
  assert.equal(weekend.end, Date.UTC(2027, 0, 3));
  const sunday = find(read({}, weekend.end).events, weekend.id);
  assert.equal(sunday.start, weekend.end);
  assert.notEqual(sunday.key, weekend.key);
  assert.equal(find(read({}, sunday.end).events, weekend.id).start, Date.UTC(2027, 0, 9));
  for (const row of before.missions) {
    const {start, end} = windowAt(row.period, now);
    assert.deepEqual([row.start, row.end], [start, end]);
    if (end) {
      assert.equal(find(read({}, end - 1).missions, row.id).key, row.key);
      assert.notEqual(find(read({}, end).missions, row.id).key, row.key);
    } else assert.equal(find(read({}, now + 400 * day).missions, row.id).key, row.key);
  }
});

test('campaign definitions, CDN additions and badge overrides are independent of future app builds', () => {
  const time = windowAt('weekly', now).end;
  const config = {extras: [custom], events: [{...event, start: time, end: time + 7 * day}],
    badges: {nova_page_turner: {target: 7, requirement: local}},
    thresholds: [0, 50, 500, 1000, 2000, 4000, 8000, 16000, 32000, 64000], dailyXpLimit: 20,
    multipliers: [{start: time, end: time + 10, multiplier: 3}, {start: time, end: time + day, multiplier: 2}]};
  const before = read(config), during = read(config, time);
  assert.deepEqual(during.extras, [{id: custom.id, group: custom.group, name: custom.name, asset: custom.asset}]);
  assert.equal(find(during.badges, custom.id).eventId, event.id);
  assert.equal(find(during.badges, 'nova_page_turner').target, 7);
  assert.equal(find(during.badges, 'nova_god').target, 64000);
  assert.equal(find(during.badges, 'nova_music_vocalist').eventId, undefined);
  assert.equal(during.dailyXp, 20);
  assert.equal(before.events[0].key, during.events[0].key);
  assert.deepEqual([before.multiplier, during.multiplier, read(config, time + 10).multiplier, read(config, time + day).multiplier], [1, 3, 2, 1]);
  assert.equal(during.events[0].xp, 10);
  assert.equal(find(read().badges, 'nova_page_turner').target, 25);
});

test('malformed or ambiguous configuration never creates a claim or a role bypass', () => {
  const previous = read();
  const start = windowAt('weekly', now).start;
  for (const patch of [{id: 'constructor'}, {id: '../x'}, {metric: 'user.role'}, {metric: 'secret'}, {target: 0},
    {xp: 0.3}, {xp: -1}, {start, end: start}, {start: start + 1, end: start + 7 * day}, {start, end: start + 14 * day},
    {start}, {period: 'unknown'},
    {key: 'other_receipt'}, {badgeIds: ['nova_profile_premium']}, {badgeIds: ['nova_god']},
    {badgeIds: ['nova_achievements_champion']}, {badgeIds: ['nova_season_star']}, {badgeIds: [custom.id, custom.id]},
    {description: {en: 'Missing translation'}}, {banner: 'assets/nova_badges/unknown.webp'}]) {
    const config = {events: [{...event, ...patch}], extras: [custom]};
    assert.throws(() => read(config), /configuration/);
    assert.deepEqual(badgeCatalog(now, config).events, []);
  }
  for (const config of [{badges: {nova_profile_premium: {metric: 'login', requirement: local}}},
    {badges: {nova_page_turner: {period: 'daily', requirement: local}}}, {badges: {nova_god: {target: 1, requirement: local}}},
    {badges: {nova_screen_kitsune: {target: 1}}}, {badges: {nova_screen_kitsune: {target: 0, requirement: local}}},
    {badges: {nova_music_vocalist: {metric: 'login', requirement: local}}}, {thresholds: [0, 500, 500]},
    {dailyXpLimit: '100'}, {multipliers: [{start: 0, end: now, multiplier: 15}]}, {allowUsers: ['a']}]) {
    assert.throws(() => read(config), /configuration/);
    assert.deepEqual(badgeCatalog(now, config).badges, previous.badges);
  }
  assert.throws(() => read({events: [event, event], extras: [custom]}), /configuration/);
  assert.throws(() => read({extras: [custom, {...custom, id: 'nova_duplicate'}]}), /configuration/);
});

test('only unique HTTPS WebP assets on approved CDNs can extend the public registry', () => {
  for (const patch of [{group: 'profile'}, {group: 'rank'}, {id: 'nova_legend'}, {id: 'prototype'}, {id: 'nova_day_01'},
    {name: {en: 'Bad\nName', id: 'Nama'}}, {metric: 'official'}, {metric: 'premium'}, {period: 'fortnight'},
    ...['http://res.cloudinary.com/nova/a.webp', 'https://127.0.0.1/a.webp', 'https://res.cloudinary.com.invalid/a.webp',
      'https://res.cloudinary.com@localhost/a.webp', 'https://res.cloudinary.com/nova/../a.webp',
      'https://res.cloudinary.com/a.webp?token=x', 'https://res.cloudinary.com/a.png'].map(asset => ({asset}))]) {
    const config = {extras: [{...custom, ...patch}]};
    assert.throws(() => read(config), /configuration/);
    assert.deepEqual(badgeCatalog(now, config).extras, []);
  }
});
