'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {mkdtempSync, rmSync} = require('node:fs');
const {join} = require('node:path');
const {tmpdir} = require('node:os');
const {DatabaseSync} = require('node:sqlite');
const dir = mkdtempSync(join(tmpdir(), 'nova-badge-activity-'));
process.env.NOVA_DATABASE = join(dir, 'nova.sqlite');
const {db} = require('../functions/lib/src/core/firebase.js');
const {nchatMessage} = require('../functions/lib/src/nchat/messages.js');
const {nchatBoard} = require('../functions/lib/src/nchat/board.js');
const {nchatGuild} = require('../functions/lib/src/nchat/guild.js');
const {windowAt} = require('../functions/lib/src/quests/progress.js');
const {questClaim} = require('../functions/lib/src/quests/callables.js');
const {commitData} = require('./nova-access.cjs');
const {nchatClan} = require('./clan-api.cjs');
const {Timestamp} = require('./nova-access-common.cjs');
const {badgeMetrics, profileMetrics} = require('./badge-activity.cjs');
const {badgeActivity, groupPulse} = require('./progression-activity.cjs');
const {contentService} = require('./content_engine/index.cjs');
const {observe} = require('./content_engine/admin.cjs');
const {socialProfile} = require('./social-profile.cjs');
const {projectRewards} = require('./reward-projection.cjs');
const {syncWatchRewards} = require('./watch-rewards.cjs');
const now = Date.UTC(2028, 1, 29, 14);
const hour = 3600000, day = 24 * hour;
const claims = uid => ({uid, firebase: {sign_in_provider: 'password'}});
const request = (uid, data) => ({auth: {uid, token: claims(uid)}, data: {owner: uid, ...data}});
const user = (uid, extra = {}) => db.doc(`users/${uid}`).create({uid, role: 'member', anonymous: false, ...extra});
const metrics = (uid, at = Date.now(), account = {}) => db.runTransaction(async tx =>
  badgeMetrics(tx, uid, (await tx.get(db.doc(`users/${uid}`))).data(), account, at), {readOnly: true});
const send = (uid, id, clientMessageId, message) => nchatMessage.run(request(uid, {id, action: 'send', clientMessageId, message}));
const text = value => ({type: 'text', text: value});
const content = contentService(db);
const sync = (uid, changes) => content.run(request(uid, {action: 'track.sync', account: uid, after: 0, locale: 'en', changes}));
const title = (id, kind) => ({id, kind, title: id, year: 2028, status: 'completed', poster: '', genres: [], authors: [],
  studios: [], chapterCount: 0, episodeCount: 0});

test.before(() => test.mock.timers.enable({apis: ['Date'], now}));
test.after(async () => {
  test.mock.timers.reset();
  await db.terminate();
  rmSync(dir, {recursive: true, force: true});
});

test('renewal boundaries and official evidence do not trust cosmetic labels or client activity', async () => {
  const uid = 'member';
  const spoof = {badges: ['MODERATOR', 'PREMIUM'], subscriptionLifetime: true, subscriberRole: 'premium',
    permissions: ['developer'], status: 'Unverified', calls: 9000, emailVerified: false};
  await user(uid, spoof);
  const empty = (await metrics(uid)).all;
  assert.deepEqual([empty.verifiedAccount, empty.premium, empty.verified, empty.moderator, empty.developer, empty.callSeconds], [0, 0, 0, 0, 0, 0]);
  const renewal = {tierId: 'old', activeUntil: now, next: {tierId: 'new', activeUntil: now + day, subscriberRole: 'supporter'}};
  await db.doc(`entitlements/${uid}`).set(renewal);
  const active = (await metrics(uid, now, {verifiedAccount: true})).all;
  assert.deepEqual([active.premium, active.supporter, active.verifiedAccount], [1, 1, 1]);
  assert.equal((await metrics(uid, now + day)).all.premium, 0);
  assert.equal(profileMetrics({}, {...renewal, lifetime: true, sandbox: true}, now).premium, 0);
  const official = profileMetrics({role: 'moderator', roles: ['creator'], verified: true}, undefined, now);
  assert.deepEqual([official.verified, official.creator, official.moderator, official.developer], [1, 1, 1, 0]);
  const path = `nova_badge_evidence/${uid}`;
  const championshipWin = {competitionId: 'finals', at: now, approvedBy: 'judge'};
  await assert.rejects(commitData(db, claims(uid), {writes: [{op: 'set', path, data: {championshipWin}}]}), {code: 'permission-denied'});
  await db.doc(path).set({championshipWin});
  assert.equal((await metrics(uid, now - 1)).all.championshipWin, 0);
  assert.equal((await metrics(uid)).all.championshipWin, 1);
  assert.equal((await metrics(uid, now + day)).daily.championshipWin, 0);
  await user('reviewer', {role: 'developer'});
  const report = await content.run(request(uid, {action: 'report.create', contentId: 'archive:demo', issue: 'missingChapter',
    title: 'Demo', location: 'Chapter 14'}));
  assert.equal((await metrics(uid)).all.bugHunter, 0);
  await content.run(request('reviewer', {action: 'admin.review', id: report.id, status: 'resolved', version: 1}));
  assert.equal((await metrics(uid)).all.bugHunter, 1);
});

test('social facts require reciprocal active membership; replays, forwards and reaction toggling cannot farm', async () => {
  const uid = 'writer', peer = 'reader', id = 'reader_writer';
  await user(uid);
  await user(peer);
  await db.doc(`chats/${id}`).create({kind: 'direct', participants: [uid, peer]});
  await db.doc(`users/${uid}/friends/${peer}`).set({status: 'accepted'});
  assert.equal((await metrics(uid)).all.friends, 0);
  await db.doc(`users/${peer}/friends/${uid}`).set({status: 'accepted'});
  const sticker = {type: 'sticker', text: '', mediaUrl: 'nchat.bunny.wave.v1'};
  const [sent, retry] = await Promise.all([send(uid, id, 'first', sticker), send(uid, id, 'first', sticker)]);
  assert.equal(retry.id, sent.id);
  await send(uid, id, 'duplicate', sticker);
  await send(uid, id, 'second', text('A different message'));
  await nchatMessage.run(request(peer, {id, action: 'send', clientMessageId: 'forward', forward: {conversationId: id, messageId: sent.id}}));
  for (const actor of [uid, peer, peer, peer]) {
    await nchatMessage.run(request(actor, {action: 'reaction', id, msgId: sent.id, emoji: 'like'}));
  }
  assert.equal((await metrics(peer)).all.bunny ?? 0, 0);
  const rows = await metrics(uid);
  for (const row of Object.values(rows)) {
    assert.deepEqual([row.bunny, row.friendDays, row.messages, row.reactions, row.nightDays], [1, 1, 2, 1, 1]);
  }
  assert.equal(rows.all.friends, 1);
  await db.doc(`users/${peer}/blocks/${uid}`).set({});
  assert.equal((await metrics(uid)).all.friends, 0);
  await db.doc(`users/${peer}/blocks/${uid}`).delete();
  await db.doc(`users/${peer}`).update({standing: 'suspended'});
  assert.equal((await metrics(uid)).all.friends, 0);
});

test('a public community RSVP is counted once but is not official attendance; guild gifts and founding are server-confirmed', async () => {
  const uid = 'guildfounder', id = 'community';
  await user(uid);
  await user('organizer');
  await db.doc(`chats/${id}`).set({kind: 'community', ownerId: 'organizer', visibility: 'public', participants: [uid, 'organizer']});
  await db.doc(`chats/${id}/board/event`).create({uid: 'organizer', kind: 'event', attending: 0, endsAt: Timestamp.fromMillis(now + day)});
  for (const going of [true, false, true]) await nchatBoard.run(request(uid, {action: 'rsvp', id, postId: 'event', going}));
  await db.doc('app_config/clans').set({createCost: 0});
  const {clanId} = await nchatClan.run(request(uid, {action: 'clan.create', name: 'Aqua Stars', tag: 'AQS', privacy: 'public', autoAccept: true}));
  await send(uid, id, 'a', text('Thanks for hosting'));
  await send(uid, id, 'b', text('See you tomorrow'));
  const member = await db.doc(`clans/${clanId}/members/${uid}`).get();
  const stamp = member.get('joinedAt');
  const gift = request(uid, {action: 'donate', id: clanId, balance: member.get('supplies'), donated: 0,
    joinedAt: `${stamp.seconds}:${stamp.nanoseconds}`, amount: 1, requestId: 'donation_0'});
  await nchatGuild.run(gift);
  await nchatGuild.run(gift);
  const {all, weekly} = await metrics(uid);
  assert.deepEqual([all.event, all.official ?? 0, all.community, all.communityDays, all.foundedClan, all.gifts, all.clan], [1, 0, 2, 1, 1, 1, 2]);
  assert.equal(weekly.gifts, 1);
});

test('call time follows mutually observed heartbeats; stale or overlapping sessions cannot manufacture minutes', async () => {
  const uid = 'caller', peer = 'callee';
  await user(uid);
  await user(peer);
  const path = 'calls/voice';
  const call = db.doc(path);
  await call.set({callerId: uid, calleeId: peer, participants: [uid, peer], chatId: 'dialogue', type: 'voice', status: 'ongoing',
    answeredAt: Timestamp.fromMillis(now - hour), callerSeen: Timestamp.fromMillis(now - 30000), calleeSeen: Timestamp.fromMillis(now - 15000)});
  const pulse = () => commitData(db, claims(uid), {writes: [{op: 'update', path, data: {callerSeen: {$op: 'now'}}}]});
  await pulse();
  await pulse();
  assert.equal((await metrics(uid)).all.callSeconds, 15);
  assert.equal((await metrics(peer)).all.callSeconds, 15);
  await call.update({callerSeen: Timestamp.fromMillis(now - hour), calleeSeen: Timestamp.fromMillis(now - 1000)});
  await pulse();
  assert.equal((await metrics(uid)).all.callSeconds, 15);
  const host = {up: true, recorded: true, authorized: true, uid, room: {creator: uid}, hub: {id: 'room'}};
  await groupPulse(db, host, [], true, now);
  assert.equal((await metrics(uid)).all.hostedCalls ?? 0, 0);
  await groupPulse(db, host, [peer], true, now);
  await groupPulse(db, host, [peer], true, now + 20000);
  await groupPulse(db, {...host, hostCredited: false}, [peer], true, now + 20000);
  const {all} = await metrics(uid, now + 20000);
  assert.deepEqual([all.hostedCalls, all.callSeconds], [1, 35]);
});

test('library names, licensed reading and canonical movie identifiers are distinct from imported completion flags', async () => {
  const uid = 'collector';
  await user(uid);
  const movie = title('archive:movie', 'movie');
  const manga = title('archive:manga', 'manga');
  await observe(db, [movie, {...manga, units: [{id: 'chapter', pages: ['a', 'b', 'c']}]}]);
  await sync(uid, [{key: 'enabled', value: true, at: now - 1}, {item: movie, key: 'listed', value: true, at: now},
    {item: title('archive:invented', 'movie'), key: 'listed', value: true, at: now}]);
  const profile = fields => socialProfile.run(request(uid, {action: 'saveWish', uid, ...fields}));
  const save = (id, collection) => profile({collection, favorite: true, privacy: 'private', progress: 1, total: 1,
    shared: {type: 'nova', source: 'movie', ref: id, title: id, url: '', poster: ''}});
  const another = title('archive:another', 'movie');
  const third = title('archive:third', 'movie');
  await observe(db, [another, third]);
  await save(another.id, 'Weekend');
  await save(third.id, ' WEEKEND ');
  const progress = (unitId, position) => ({item: manga, key: 'progress', at: Date.now(), value: {unitId, position, complete: position === 3, total: 3}});
  await sync(uid, [progress('chapter', 1), progress('invented', 1)]);
  test.mock.timers.tick(6000);
  await sync(uid, [progress('chapter', 3), progress('invented', 3)]);
  test.mock.timers.tick(2000);
  await sync(uid, [progress('chapter', 3)]);
  const {all, monthly} = await metrics(uid);
  assert.deepEqual([all.collections, all.movieLibrary, all.movie ?? 0, all.reading, all.mangaChapters, monthly.mangaChapters], [1, 3, 0, 1, 1, 1]);
});

test('verified billing projection handles series, premiere, aliases and delayed replay without sharing titles or private amounts', async t => {
  const uid = 'viewer';
  await user(uid);
  const file = join(dir, 'billing.sqlite');
  const {createBillingStore} = await import('../tools/nova-billing-server/store.mjs');
  const store = createBillingStore({dbPath: file});
  const ledger = new DatabaseSync(file);
  const projection = projectRewards(file, dir);
  t.after(() => { projection.close(); ledger.close(); store.close(); });
  const syncRewards = async () => {
    projection.update();
    await syncWatchRewards(join(dir, 'rewards.sqlite'));
  };
  ledger.prepare('INSERT INTO entitlements(uid, data_json, updated_at) VALUES (?, ?, ?)')
    .run(uid, JSON.stringify({totalDonated: 7000, lastTransactionId: 'private'}), Date.now());
  await syncRewards();
  const movie = {...title('archive:feature', 'movie'), releaseDate: '2028-02-27'};
  const show = {...title('archive:show', 'series'), episodeCount: 2, releaseDate: '2027-01-01'};
  await observe(db, [movie, show]);
  const caller = {uid, anonymous: false};
  function watch(contentId, episodeIndex) {
    const session = store.watchStartSession(caller, {contentId, episodeIndex, contentKind: 'movie', totalDurationMs: 180000});
    test.mock.timers.tick(180000);
    return store.watchCompleteSession(caller, {sessionId: session.sessionId, finalPositionMs: 180000});
  }
  watch(movie.id, 0);
  watch(show.id, 0);
  watch(show.id, 1);
  watch(show.id, 2);
  watch('archive:unobserved', 0);
  assert.equal(watch(movie.id, 0).reason, 'already_rewarded');
  await syncRewards();
  await syncRewards();
  const {all, daily} = await metrics(uid);
  assert.deepEqual([all.movie, all.series, all.premiere, all.nightMovies, daily.maxDailyMovies], [1, 1, 1, 1, 1]);
  const reader = new DatabaseSync(join(dir, 'rewards.sqlite'), {readOnly: true});
  try {
    const grant = JSON.parse(reader.prepare('SELECT grant_json FROM memberships WHERE uid=?').get(uid).grant_json);
    assert.deepEqual(grant, {supporter: true, next: null});
    assert.equal(reader.prepare('SELECT length(catalog_hash) AS length FROM watch_rewards LIMIT 1').get().length, 64);
  } finally { reader.close(); }
});

test('fresh quest completions and badge missions coalesce day flags; records survive window rotation and rollback', async () => {
  const uid = 'achiever';
  await user(uid);
  const at = Date.UTC(2028, 2, 1, 22, 30);
  test.mock.timers.setTime(at);
  await db.doc(`quest_states/${uid}`).set({streak: 6, lastCheckIn: windowAt('daily', at).start - day});
  const checkIn = request(uid, {action: 'checkin', day: windowAt('daily', at).start});
  await questClaim.run(checkIn);
  await questClaim.run(checkIn);
  await db.runTransaction(async tx => {
    await badgeActivity(tx, uid, at, {missions: 8});
    await badgeActivity(tx, uid, at, {missions: 1});
  });
  await assert.rejects(db.runTransaction(async tx => {
    await badgeActivity(tx, uid, at, {missions: 99});
    throw Error('rollback');
  }), /rollback/);
  const before = await metrics(uid, at);
  assert.deepEqual([before.all.morningDays, before.all.milestones, before.daily.maxDailyMissions], [1, 11, 11]);
  await db.runTransaction(tx => badgeActivity(tx, uid, at + 2 * hour, {missions: 1}));
  const after = await metrics(uid, at + 2 * hour);
  assert.deepEqual([after.all.morningDays, after.all.milestones, after.daily.maxDailyMissions], [1, 12, 1]);
  const rotated = await metrics(uid, at + 120 * day);
  assert.deepEqual([rotated.all.maxDailyMissions, rotated.seasonal.milestones], [11, 0]);
});
