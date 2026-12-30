'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const {once} = require('node:events');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const folder = mkdtempSync(join(tmpdir(), 'nova-media-'));
process.env.NOVA_DATABASE = join(folder, 'test.sqlite');
const {db} = require('../functions/lib/src/core/firebase.js');
const {worldSync, worldPresence} = require('../functions/lib/src/world/callables.js');
const {worldIdentity} = require('../functions/lib/src/world/worldLogic.js');
const {windowAt} = require('../functions/lib/src/quests/progress.js');
const {mediaAction, mediaMetrics} = require('./badge-media.cjs');
const {api} = require('./firebase.cjs');
const day = 86400000;
const advance = ms => test.mock.timers.tick(ms);
const metrics = uid => db.runTransaction(tx => mediaMetrics(tx, uid, {}, {}, Date.now()), {readOnly: true});
const action = (uid, media) => db.runTransaction(tx => mediaAction(tx, uid, {owner: uid, action: 'badgeMedia', media}));
const alpha = 'abcdefghijk';
const beta = 'zzzzzzzzzz1';
const start = (uid, track = alpha, session = 'a', rate = 1000) => action(uid, {
  op: 'start', track, rate, position: 0, session: session.repeat(64),
});
const pulse = (uid, {ticket}, position, rate = 1000) => action(uid, {op: 'pulse', ticket, position, rate});
async function hear(uid, track, session) {
  const token = await start(uid, track, session);
  advance(30000);
  await pulse(uid, token, 30000);
}

test.before(() => test.mock.timers.enable({apis: ['Date'], now: Date.UTC(2027, 1, 2, 12)}));
test.after(async () => {
  test.mock.timers.reset();
  await db.terminate();
  rmSync(folder, {recursive: true});
});

test('one account clock: replay, seek jumps, stale pulses and superseded devices earn nothing', async () => {
  const uid = 'listener';
  await db.doc(`users/${uid}`).set({xp: 18, role: 'member'});
  await assert.rejects(action(uid, {op: 'pulse', position: 20000, ticket: 'made-up', rate: 1000, xp: 800}), /invalid_data/);
  await assert.rejects(action(uid, {op: 'world', worldQuests: 100}), /invalid_data/);
  const first = await start(uid, alpha, 'a', 2000);
  advance(15000);
  const next = await pulse(uid, first, 30000, 2000);
  await assert.rejects(pulse(uid, first, 60000, 2000), /music_ticket_expired/);
  advance(15000);
  const seek = await pulse(uid, next, 200000, 2000);
  advance(46000);
  const stale = await pulse(uid, seek, 292000, 2000);
  advance(1001);
  const active = await start(uid, beta, 'b');
  await assert.rejects(pulse(uid, stale, 320000, 2000), /music_ticket_expired/);
  advance(30000);
  await pulse(uid, active, 30000);
  const {all} = await metrics(uid);
  assert.equal(all.musicSeconds, 45);
  assert.equal(all.musicTracks, 1);
  assert.equal(all.musicUnique, 1);
  assert.deepEqual((await db.doc(`users/${uid}`).get()).data(), {xp: 18, role: 'member'});
});

test('a playlist and favorites require heard tracks; repeat plays do not inflate unique IDs', async () => {
  const uid = 'library';
  const save = {op: 'favorite', track: alpha};
  const playlist = {op: 'playlist', playlist: 'b'.repeat(64), tracks: [alpha, beta, alpha]};
  await action(uid, save);
  await action(uid, playlist);
  await action(uid, {...playlist, playlist: 'a'.repeat(64), tracks: [beta, alpha]});
  await action(uid, {op: 'playlist', playlist: 'c'.repeat(64), tracks: Array.from({length: 100}, (_, i) => String(i).padStart(11, '0'))});
  const initial = (await metrics(uid)).all;
  assert.equal(initial.musicFavorites + initial.musicPlaylists + initial.musicPlaylistSize, 0);
  await hear(uid, alpha, 'a');
  await action(uid, save);
  await action(uid, playlist);
  const first = (await metrics(uid)).daily;
  assert.equal(first.musicFavorites, 1);
  assert.equal(first.musicPlaylists, 1);
  assert.equal(first.musicPlaylistSize, 1);
  advance(1100);
  await hear(uid, alpha, 'b');
  advance(1100);
  await hear(uid, beta, 'c');
  await action(uid, {op: 'favorite', track: beta});
  await db.doc(`users/${uid}/profileWishlist/song`).set({type: 'music', favorite: true, shared: {source: 'youtube', ref: alpha}});
  const result = await metrics(uid);
  for (const row of Object.values(result)) {
    assert.equal(row.musicFavorites, 2);
    assert.equal(row.musicTracks, 3);
    assert.equal(row.musicUnique, 2);
    assert.equal(row.musicPlaylistSize, 2);
    assert.equal(row.musicPlaylists, 1);
  }
});

test('midnight splits elapsed time, resets distinct music windows and breaks a missed-day streak', async () => {
  const uid = 'midnight';
  advance(windowAt('daily', Date.now()).end - Date.now() - 45000);
  const from = await start(uid);
  advance(30000);
  const before = await pulse(uid, from, 30000);
  advance(30000);
  const after = await pulse(uid, before, 60000);
  const crossing = await metrics(uid);
  assert.equal(crossing.daily.musicSeconds, 15);
  assert.equal(crossing.daily.musicTracks, 0);
  assert.equal(crossing.all.musicSeconds, 60);
  advance(15000);
  await pulse(uid, after, 75000);
  advance(1000);
  await hear(uid, alpha, 'd');
  const today = await metrics(uid);
  assert.equal(today.daily.musicUnique, 1);
  assert.equal(today.all.musicUnique, 1);
  assert.equal(today.all.musicStreak, 2);
  advance(2 * day);
  await hear(uid, alpha, 'e');
  assert.equal((await metrics(uid)).all.musicStreak, 2);
  advance(7 * day);
  const expired = await metrics(uid);
  assert.equal(expired.weekly.musicSeconds, 0);
  assert.equal(expired.all.musicSeconds, 135);
});

test('worldSync accepts only evidenced, paced transitions; a conflict or rewritten save cannot claim twice', async () => {
  const uid = 'explorer';
  await db.doc(`users/${uid}`).set({uid, role: 'member', anonymous: false, xp: 0});
  const sync = (revision, snapshot) => worldSync.run({auth: {uid, token: {firebase: {sign_in_provider: 'password'}}},
    data: {owner: uid, revision, ...(snapshot ? {snapshot: JSON.stringify(snapshot)} : {})}});
  const {calendar} = await sync(0);
  const progress = {day: Math.floor(calendar.now / day), serial: 0, trace: [],
    player: {level: 1, xp: 0, discovered: ['meadow', 'city', 'beach'], collection: [], items: {material: 3},
      season: {id: calendar.seasonId, score: 0, currency: 0, claimed: []}},
    quests: {sora: {count: 1, claimed: true}, veteran: {count: 100, claimed: true}}};
  const save = {version: 1, progress};
  await sync(0, save);
  assert.equal((await metrics(uid)).all.worldQuests, 0);
  const observe = (kind, target, x, z) => {
    advance(2000);
    progress.trace.push({kind, target, x, z, seq: ++progress.serial, at: Date.now()});
  };
  observe('explore', 'meadow', 0, 21);
  observe('npc', 'Sora', -2, 13);
  observe('claim', 'sora', -2, 13);
  observe('claim', 'veteran', -2, 13);
  observe('kill', 'sentinel', -2, 13);
  observe('craft', 'potion', -2, 13);
  observe('explore', 'beach', -2, 13);
  progress.player.xp = 60;
  await sync(1, save);
  await sync(1, save);
  await sync(2, save);
  const {all} = await metrics(uid);
  assert.equal(all.worldQuests, 1);
  assert.equal(all.worldRegions, 1);
  assert.equal(all.worldBoss + all.worldCombatQuests + all.worldCrafts, 0);
  observe('kill', 'wisp-0', 11, 11);
  observe('craft', 'potion', 11, 11);
  observe('build', 'garden:1', -37, -58);
  observe('cache', 'node-4', -2, 23);
  advance(10000);
  observe('cache', 'node-4', -2, 23);
  progress.player.collection = ['potion', 'garden:1', 'chest'];
  progress.player.items = {potion: 1, chest: 2, material: 0};
  progress.player.xp = 81;
  save.enemies = {'wisp-0': 22};
  save.cooldowns = {'node-4': 480};
  await sync(3, save);
  advance(5000);
  await sync(4, save);
  const done = (await metrics(uid)).all;
  assert.equal(done.worldBattles, 1);
  assert.equal(done.worldCrafts, 1);
  assert.equal(done.worldChests, 1);
  assert.equal(done.worldBuildings, 0);
  assert.equal((await db.doc(`users/${uid}`).get()).get('xp'), 0);
});

test('co-op needs a second player taking a new action nearby, not a guild room or unverified claim alone', async () => {
  const uid = 'partnerA';
  const other = 'partnerB';
  const request = (owner, fields) => ({auth: {uid: owner, token: {firebase: {sign_in_provider: 'password'}}}, data: {owner, ...fields}});
  const sync = (revision, save) => worldSync.run(request(uid, {revision, ...(save ? {snapshot: JSON.stringify(save)} : {})}));
  const room = (owner, op, fields = {}) => worldPresence.run(request(owner, {op, guild: 'TEAM', ...fields}));
  const {calendar} = await sync(0);
  const a = await room(uid, 'join');
  const b = await room(other, 'join');
  const pose = (x, action = 0) => ({x, y: 1, z: 5, motion: 'walk', coat: 1, facing: 0, action});
  const claim = serial => ({version: 1, progress: {serial, day: Math.floor(Date.now() / day),
    trace: [{seq: serial, at: Date.now(), x: 2, z: 5, kind: 'claim', target: 'together'}],
    player: {level: 1, season: {id: calendar.seasonId, score: 0, currency: 0, claimed: []}},
    quests: {together: {count: 1, claimed: true}}}});
  async function pulsePair(sequence, x) {
    advance(2000);
    await room(other, 'pulse', {ticket: b.ticket, sequence, pose: pose(x, sequence)});
    await room(uid, 'pulse', {ticket: a.ticket, sequence, pose: pose(2)});
  }
  await pulsePair(1, 24);
  await pulsePair(2, 24);
  await sync(0, claim(1));
  assert.equal((await metrics(uid)).all.worldQuests, 0);
  await pulsePair(3, 3);
  await room(uid, 'leave', {ticket: a.ticket});
  await sync(1, claim(2));
  assert.equal((await metrics(uid)).all.worldQuests, 1);
  assert.equal((await metrics(other)).all.worldQuests, 0);
});

test('dedicated snapshot CAS prevents replay and credits only the privately mapped player', async t => {
  const uid = 'godot';
  const id = worldIdentity(uid).id;
  await db.doc(`nova_instances/demo/identities/${id}`).set({uid});
  const host = api(Buffer.from('test-only'), 'demo').listen(0, '127.0.0.1');
  await once(host, 'listening');
  t.after(() => new Promise(resolve => host.close(resolve)));
  const prefix = Buffer.from(JSON.stringify({clans: [], badges: {[id]: {regions: ['meadow', 'city', 'meadow', 'bogus'],
    worldQuests: 2, worldBattles: 25, worldCombatQuests: 1, worldBuildings: 1, worldBoss: 1, worldDungeon: 1, xp: 9000}}}));
  const post = token => fetch(`http://127.0.0.1:${host.address().port}/state`, {method: 'POST',
    headers: {'Authorization': token, 'If-Match': '0', 'X-Clan-Bytes': String(prefix.length)}, body: Buffer.concat([prefix, Buffer.of(1)])});
  assert.equal((await post('incorrect')).status, 403);
  assert.equal((await post('test-only')).status, 200);
  assert.equal((await post('test-only')).status, 409);
  const result = await metrics(uid);
  for (const row of Object.values(result)) {
    assert.equal(row.worldRegions, 2);
    assert.equal(row.worldQuests, 2);
    assert.equal(row.worldBattles, 25);
    assert.equal(row.worldBoss, 1);
    assert.equal(row.worldDungeon, 1);
    assert.equal(row.worldBuildings, 1);
    assert.equal(row.worldCombatQuests, 1);
    assert.equal(row.xp, undefined);
  }
  assert.equal((await metrics(id)).all.worldBattles, 0);
});
