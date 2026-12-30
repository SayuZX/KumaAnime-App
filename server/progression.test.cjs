'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const {DatabaseSync} = require('node:sqlite');
const directory = mkdtempSync(join(tmpdir(), 'nova-milestones-'));
process.env.NOVA_DATABASE = join(directory, 'progress.sqlite');
const {db} = require('../functions/lib/src/core/firebase.js');
const {recordProgress, windowAt} = require('../functions/lib/src/quests/progress.js');
const {avatarDecorationAccess, avatarDecorationApply} = require('../functions/lib/src/avatarDecorations/callables.js');
const {questClaim} = require('../functions/lib/src/quests/callables.js');
const {startQuestWorker} = require('../functions/lib/src/quests/missions.js');
const {novaProgression, settleMilestones} = require('./progression.cjs');
const {novaLeaderboard} = require('./leaderboard.cjs');
const {commitData, readData} = require('./nova-access.cjs');
const {projectRewards} = require('./reward-projection.cjs');
const {syncWatchRewards} = require('./watch-rewards.cjs');
const {socialProfile} = require('./social-profile.cjs');
const {contentService} = require('./content_engine/index.cjs');
const {observe} = require('./content_engine/admin.cjs');
const now = Date.UTC(2028, 1, 29, 12);
const day = 86400000;
const request = (uid, fields) => ({auth: {uid, token: {uid, firebase: {sign_in_provider: 'password'}}}, data: {owner: uid, ...fields}});
const run = (uid, action = 'state', input = {}) => novaProgression.run(request(uid, {action, ...input}));
const claim = (uid, item) => run(uid, 'claim', {key: item.key});
const member = (uid, data = {}) => db.doc(`users/${uid}`).create({uid, role: 'member', username: uid, createdAt: now - 9 * day, ...data});
const get = async path => (await db.doc(path).get()).data();
const board = (uid, data = {}) => novaLeaderboard.run(request(uid, {kind: 'user', metric: 'xp', period: 'all', scope: 'global', ...data}));
const achievement = (state, id) => state.achievements.find(item => item.id === id);
const denied = promise => assert.rejects(promise, {code: 'permission-denied'});
const invalid = promise => assert.rejects(promise, {code: 'invalid-argument'});

test.beforeEach(t => { t.mock.timers.enable({apis: ['Date'], now}); });
test.after(async () => {
  await db.terminate();
  rmSync(directory, {recursive: true, force: true});
});

test('the durable worker records unlocks before a profile opens and delivers the reveal once', {timeout: 3000}, async () => {
  const uid = 'offline';
  await member(uid);
  await run(uid, 'login');
  const path = `nova_progression/${uid}`;
  let unsubscribe;
  const settled = new Promise(resolve => {
    unsubscribe = db.onChange(paths => { if (paths.includes(path)) resolve(); });
  });
  const stop = startQuestWorker(settleMilestones);
  try {
    await settled;
    const account = await get(path);
    assert.deepEqual(account.fresh, ['start']);
    assert.equal(account.unlocks.achievement_start.at, now);
    assert.equal((await get(`nova_rank/user/total/${uid}`)).achievements, 1);
    assert.deepEqual((await run(uid)).fresh, ['start']);
    assert.deepEqual((await run(uid)).fresh, []);
  } finally {
    stop();
    unsubscribe();
  }
});

test('daily login and claims serialize across devices without replacing legacy XP, profile or wallet fields', async t => {
  await member('returning', {xp: 93, orbs: 77, badges: ['founding']});
  await db.doc('quest_states/returning').create({streak: 8, inviteOneFriendCompleted: true});
  const [a, b] = await Promise.all([run('returning', 'login'), run('returning', 'login')]);
  assert.equal(a.streak, 1);
  assert.deepEqual(b, a);
  const first = await run('returning');
  assert.equal(first.xp, 95);
  assert.equal(first.memberDays, 9);
  assert.equal(first.levelStartXp, 0);
  assert.equal(first.nextLevelXp, 100);
  assert.equal(first.streak, 1);
  assert.equal(first.report.daily.login, 1);
  assert.deepEqual(first.fresh, ['start']);
  assert.equal(first.achievements.length, 12);
  assert.equal(first.achievements.find(a => a.id === 'hidden').title, 'Hidden achievement');
  assert.equal(first.ranks.length, 9);
  const welcome = achievement(first, 'start');
  const before = (await get('quest_states/returning')).progressionAt;
  assert.deepEqual((await run('returning')).fresh, []);
  assert.deepEqual((await get('quest_states/returning')).progressionAt, before);
  await Promise.all([claim('returning', welcome), claim('returning', welcome)]);
  const second = await run('returning');
  assert.equal(second.rank, 1);
  assert.equal(second.xp, 100);
  assert.equal(second.level, 1);
  assert.equal(second.levelStartXp, 100);
  assert.equal(second.nextLevelXp, 400);
  assert.equal(second.claims.length, 1);
  assert.equal(second.claims[0].reward.xp, 5);
  assert.deepEqual(second.badges, ['start']);
  assert.deepEqual(second.history.map(row => row.rank), [1, 0]);
  assert.equal(second.report.weekly.xp, 7);
  assert.equal(second.report.all.xp, 100);
  assert.equal((await get('users/returning')).orbs, 77);
  assert.deepEqual((await get('users/returning')).badges, ['founding']);
  assert.equal(await get('orb_wallets/returning'), undefined);
  assert.equal((await get('quest_states/returning')).streak, 8);
  assert.equal((await get('quest_states/returning')).inviteOneFriendCompleted, true);
  t.mock.timers.tick(day);
  const next = await run('returning');
  assert.equal(next.streak, 2);
  assert.equal(next.report.monthly.xp, 2);
  assert.equal(next.report.weekly.xp, 9);
  t.mock.timers.tick(day * 2);
  assert.equal((await run('returning')).streak, 1);
});

test('the hidden streak unlock survives a missed day without exposing the secret in advance', async t => {
  const uid = 'regular';
  await member(uid);
  for (let i = 0; i < 29; i++) {
    await run(uid, 'login');
    t.mock.timers.tick(day);
  }
  const state = await run(uid);
  const secret = achievement(state, 'hidden');
  assert.equal(state.streak, 30);
  assert.equal(secret.title, 'Thirty sunrises');
  assert.equal(secret.unlockedAt, now + day * 29);
  t.mock.timers.tick(2 * day);
  const next = await run(uid);
  assert.equal(next.streak, 1);
  assert.equal(achievement(next, 'hidden').unlockedAt, secret.unlockedAt);
  assert.equal(achievement(next, 'hidden').claimable, true);
  assert.equal((await claim(uid, secret)).claims[0].reward.xp, 50);
});

test('identity, active-member, source, locked-state and direct storage gates are independent', async () => {
  await member('actor');
  await member('suspended', {standing: 'suspended'});
  await member('removed', {deletedAt: now});
  await denied(run('suspended'));
  await denied(run('removed'));
  await denied(run('actor', 'state', {owner: 'suspended'}));
  await invalid(run('actor', 'claim', {uid: 'suspended', key: 'rank_0'}));
  await invalid(run('actor', 'login', {now}));
  await invalid(run('actor', 'claim', {key: 'rank_0', orbs: 1000}));
  await invalid(run('actor', 'state', {uid: 'x/y'}));
  const state = await run('actor');
  await assert.rejects(claim('actor', achievement(state, 'world')), /progression_locked/);
  await assert.rejects(run('actor', 'showcase', {privacy: 'everyone', pinned: ['manga']}), /achievement_locked/);
  await invalid(run('actor', 'showcase', {privacy: 'everyone', pinned: ['start', 'start']}));
  await invalid(run('actor', 'showcase', {privacy: 'everyone', pinned: ['start', 'movie', 'music', 'world']}));
  const token = request('actor', {}).auth.token;
  for (const path of ['nova_progression/actor', 'nova_progression/actor/claims/rank_1', 'nova_rank/user/total/actor', 'app_config/progression_rewards']) {
    await denied(commitData(db, token, {writes: [{op: 'set', path, data: {earned: 500}}]}));
    await denied(readData(db, token, {path}));
  }
  assert.equal((await get('users/actor')).xp, 2);
});

test('quest settlement, streak and seasonal boundaries award one scoped mission and limited badge per window', async t => {
  const uid = 'season';
  await member(uid, {xp: 500});
  const dayStart = windowAt('daily', now).start;
  await questClaim.run(request(uid, {action: 'checkin', day: dayStart}));
  await db.runTransaction(async tx => {
    recordProgress(tx, uid, 'watch', now, {xp: 500});
    recordProgress(tx, uid, 'clan', now, {amount: 50, clan: 'captains'});
    recordProgress(tx, uid, 'event', now, {community: 'club'});
    for (let i = 0; i < 5; ++i) recordProgress(tx, uid, 'message', now, {community: 'club'});
  });
  await db.runTransaction(async tx => settleMilestones(tx, uid, (await tx.get(db.doc(`users/${uid}`))).data(), 0, now));
  const state = await run(uid);
  assert.equal(state.report.daily.completion, 1);
  assert.deepEqual(state.missions.filter(m => m.completed).map(m => m.id), ['daily', 'clan', 'community']);
  assert.equal(state.seasonXp, 507);
  assert.equal(state.seasonRank, 2);
  assert.ok(state.fresh.includes('event'));
  assert.ok(state.fresh.includes('seasonal'));
  const daily = state.missions.find(m => m.id === 'daily');
  const seasonal = achievement(state, 'seasonal');
  await claim(uid, daily);
  const paid = await claim(uid, seasonal);
  assert.ok(paid.badges.includes(`seasonal_${state.seasonStart}`));
  t.mock.timers.tick(state.seasonEnd - now);
  await assert.rejects(claim(uid, daily), /progression_expired/);
  await assert.rejects(claim(uid, seasonal), /progression_expired/);
  const next = await run(uid);
  assert.equal(next.seasonXp, 2);
  assert.equal(next.seasonRank, 0);
  assert.equal(achievement(next, 'seasonal').completed, false);
  assert.equal(next.claims.length, 2);
  assert.deepEqual(next.badges, paid.badges);
});

test('showcase intersects pinned IDs, topic privacy, reciprocal friendship, blocks and access changes', async () => {
  const uid = 'curator', peer = 'reader';
  await member(uid, {xp: 401, avatarFrameId: 'sakura', avatar: 'member.png', clanTag: 'CLB', clanId: 'club'});
  await member(peer, {xp: 1});
  await db.doc('avatar_decorations/curator').set({id: 'twinkle', validUntil: now + 500});
  await db.runTransaction(async tx => {
    for (let i = 0; i < 3; ++i) recordProgress(tx, uid, 'watch', now, {xp: 5, watchKind: 'anime'});
  });
  const result = await run(uid);
  assert.deepEqual(result.history, []);
  assert.equal(result.ranks[2].completed, true);
  assert.equal(result.ranks[2].unlockedAt, 0);
  await claim(uid, achievement(result, 'anime'));
  await run(uid, 'showcase', {pinned: ['anime', 'start'], privacy: 'friends'});
  const visit = () => run(peer, 'state', {uid});
  await denied(visit());
  await db.doc(`users/${uid}/friends/${peer}`).create({status: 'accepted'});
  await denied(visit());
  await db.doc(`users/${peer}/friends/${uid}`).create({status: 'accepted'});
  const publicView = await visit();
  assert.deepEqual(publicView.pinned, ['anime', 'start']);
  assert.deepEqual(publicView.badges, ['anime']);
  assert.equal(publicView.achievements.length, 2);
  assert.deepEqual(publicView.claims, []);
  assert.equal(publicView.claimsMore, false);
  assert.equal(publicView.privacy, '');
  assert.deepEqual(publicView.report, {});
  assert.equal(publicView.missions.length, 0);
  assert.ok([...publicView.achievements, ...publicView.ranks].every(item => !item.claimable));
  assert.ok(publicView.ranks.every(item => !item.unlockedAt));
  const rank = await board(peer, {query: uid});
  assert.equal(rank.rows[0].rank, 2);
  assert.equal(rank.rows[0].clanTag, 'CLB');
  assert.equal(rank.rows[0].decoration, 'twinkle');
  assert.equal(rank.rows[0].avatarVisible, true);
  assert.equal(rank.personal.rank, 0);
  assert.equal(rank.personal.id, peer);
  const settings = db.doc(`users/${uid}/nchatSettings/account`);
  await settings.set({values: {watchingPrivacy: 'nobody', avatarPrivacy: 'nobody'}});
  const hidden = await visit();
  assert.deepEqual(hidden.pinned, ['start']);
  assert.deepEqual(hidden.badges, []);
  const row = (await board(peer, {query: uid})).rows[0];
  assert.deepEqual([row.avatar, row.frame, row.decoration, row.avatarVisible], ['', '', '', false]);
  await settings.set({values: {achievementPrivacy: 'nobody'}});
  await denied(visit());
  await settings.delete();
  await db.doc(`users/${peer}/blocks/${uid}`).create({});
  await denied(visit());
  await db.doc(`users/${peer}/blocks/${uid}`).delete();
  await run(uid, 'showcase', {pinned: ['start'], privacy: 'nobody'});
  await denied(visit());
});

test('licensed, paced, distinct server syncs and saved music count; invented chapters and replay do not', async t => {
  const uid = 'collector';
  await member(uid);
  const item = {id: 'archive:book', kind: 'manga', title: 'Archive', status: 'completed', year: 2020,
    poster: '', genres: [], authors: [], studios: [], chapterCount: 3, episodeCount: 0};
  await observe(db, [{...item, units: ['a', 'b', 'c'].map(id => ({id, pages: ['1', '2', '3']}))}]);
  const content = contentService(db);
  const sync = (...changes) => content.run(request(uid, {action: 'track.sync', account: uid, locale: 'en', after: 0, changes}));
  const page = (unitId, position, total = 3) => ({item, key: 'progress', at: Date.now(), value: {unitId, position, total, complete: position === total}});
  await sync({key: 'enabled', value: true, at: now - 1}, page('invented', 1), page('a', 1), page('b', 3));
  t.mock.timers.tick(1000);
  await sync(page('a', 3), page('c', 1));
  assert.equal((await run(uid)).report.all.reading, 0);
  t.mock.timers.tick(6000);
  await sync(page('invented', 3), page('a', 3), page('c', 2, 2));
  t.mock.timers.tick(2000);
  await sync(page('a', 3));
  assert.equal((await run(uid)).report.all.reading, 1);
  const profile = (action, fields) => socialProfile.run(request(uid, {uid, action, ...fields}));
  const save = ref => profile('saveWish', {collection: '', favorite: true, privacy: 'private', progress: 0, total: 0,
    shared: {type: 'music', source: 'youtube', ref, title: 'Song', poster: '', url: `https://www.youtube.com/watch?v=${ref}`}});
  await invalid(save('no'));
  const song = await save('abcdefghijk');
  await profile('deleteWish', song);
  t.mock.timers.tick(1000);
  await save('abcdefghijk');
  await save('abcdefghi02');
  await save('abcdefghi03');
  t.mock.timers.tick(1000);
  await save('abcdefghi04');
  const state = await run(uid);
  assert.equal(state.report.all.music, 3);
  assert.equal(achievement(state, 'music').claimable, true);
  assert.equal(state.xp, 2);
});

test('additive watch evidence migration preserves historical rows and scopes classification to paced rewarded sessions', async t => {
  const uid = 'watcher';
  await member(uid);
  const file = join(directory, 'billing.sqlite');
  const ledger = new DatabaseSync(file);
  ledger.exec('CREATE TABLE watch_rewards(doc_id TEXT PRIMARY KEY, uid TEXT NOT NULL, created_at INTEGER NOT NULL)');
  ledger.prepare('INSERT INTO watch_rewards VALUES(?,?,?)').run('a'.repeat(64), uid, now - day);
  const {createBillingStore} = await import('../tools/nova-billing-server/store.mjs');
  const store = createBillingStore({dbPath: file});
  const projection = projectRewards(file, directory);
  t.after(() => { projection.close(); store.close(); ledger.close(); });
  const sync = async () => {
    projection.update();
    await syncWatchRewards(join(directory, 'rewards.sqlite'));
  };
  await sync();
  const watch = (contentId, kind, duration = 180000, episodeIndex = 0) => {
    const caller = {uid, anonymous: false};
    const session = store.watchStartSession(caller, {contentId, contentKind: kind, episodeIndex, totalDurationMs: duration});
    t.mock.timers.tick(duration);
    return store.watchCompleteSession(caller, {sessionId: session.sessionId, finalPositionMs: duration});
  };
  watch('one', 'movie');
  watch('two', 'movie');
  watch('three', 'anime');
  watch('tiny', 'movie', 500);
  watch('one', 'movie', 180000, 1);
  assert.equal(watch('two', 'movie').reason, 'already_rewarded');
  await sync();
  await sync();
  const state = await run(uid);
  assert.equal(state.report.all.watch, 5);
  assert.equal(achievement(state, 'movie').claimable, true);
  assert.equal(achievement(state, 'anime').progress, 1);
  assert.equal(state.balance, 25);
  assert.equal(state.xp, 27);
  assert.equal(ledger.prepare('SELECT count(*) AS total FROM watch_evidence').get().total, 3);
  assert.equal(ledger.prepare('SELECT count(*) AS total FROM watch_rewards').get().total, 6);
});

test('a daily XP ceiling postpones an unpaid achievement without losing the receipt or resetting lifetime totals', async t => {
  const uid = 'cap';
  await member(uid, {xp: 310});
  const start = windowAt('daily', now).start;
  await db.doc(`nova_rank/user/daily/${start}_${uid}`).create({entity: uid, at: start, rewardXp: 249, earned: 249});
  const before = await run(uid);
  const reward = achievement(before, 'start');
  assert.equal(reward.claimable, false);
  await assert.rejects(claim(uid, reward), /daily_xp_limit/);
  assert.equal((await run(uid)).claims.length, 0);
  t.mock.timers.tick(day);
  const fresh = await run(uid);
  assert.equal(achievement(fresh, 'start').claimable, true);
  const paid = await claim(uid, reward);
  assert.equal(paid.xp, 319);
  assert.equal(paid.report.daily.xp, 7);
  assert.equal(paid.claims.length, 1);
});

test('reward history preserves equal timestamps, opaque offer versions and archived periods', async () => {
  const uid = 'history';
  await member(uid);
  const batch = db.batch();
  for (let i = 0; i < 34; ++i) {
    const key = `mission_daily_${now - (i + 1) * day}`;
    batch.create(db.doc(`nova_progression/${uid}/claims/${key}`), {key: `${key}_v3`, id: 'daily', title: 'Daily',
      titleId: 'Harian', at: now - 1, reward: {xp: 1, orbs: 0, badge: '', cosmetic: '', slot: ''}});
  }
  await batch.commit();
  const first = await run(uid);
  assert.equal(first.claimsMore, true);
  assert.equal(first.claims.length, 30);
  const {at, key} = first.claims.at(-1);
  const second = await run(uid, 'history', {before: {at, key}});
  assert.equal(second.claimsMore, false);
  assert.equal(new Set([...first.claims, ...second.claims].map(row => row.key)).size, 34);
  await invalid(run(uid, 'history', {before: {at, key: '../another'}}));
  await invalid(run(uid, 'history', {uid: 'returning'}));
});

test('admin schedules gate audited Orbs, legacy frame and real cosmetic grants with all-or-nothing claim replay', async t => {
  const uid = 'rewards';
  await member(uid, {xp: 455, ownedCosmetics: ['neon']});
  await member('operator', {role: 'admin'});
  await db.doc(`orb_wallets/${uid}`).create({uid, balance: 41, locked: 9, lifetimeEarned: 50, lifetimeRedeemed: 0});
  await db.doc(`entitlements/${uid}`).create({tierId: 'silver', avatarDecorationGrants: {other: {kind: 'event'}}});
  const decor = db.doc('app_config/avatar_decorations');
  await decor.set({items: {effect_aurora: {access: 'achievement', grantId: 'progression_rank_1'},
    nameplate_lunar: {access: 'achievement', grantId: 'progression_rank_2'}, pearl: {access: 'premium'}}});
  const config = {schema: 1, revision: 1, enabled: true, startsAt: now + 1000, endsAt: now + 20000,
    rewards: {achievement_start: {orbs: 3}, rank_0: {cosmetic: 'sakura'}, rank_1: {cosmetic: 'effect_aurora'}, rank_2: {cosmetic: 'nameplate_lunar'}}};
  const configure = changes => run('operator', 'configure', {config: {...config, ...changes}});
  await denied(run(uid, 'configure', {config}));
  await invalid(configure({rewards: {rank_0: {cosmetic: 'pearl'}}}));
  await invalid(configure({rewards: {achievement_start: {orbs: 101}}}));
  await invalid(configure({rewards: {rank_0: {cosmetic: 'effect_aurora'}}}));
  await configure({});
  await assert.rejects(configure({}), /schedule_changed/);
  const before = await run(uid);
  assert.equal(achievement(before, 'start').reward.orbs, 0);
  t.mock.timers.tick(1000);
  const active = await run(uid);
  await assert.rejects(claim(uid, achievement(before, 'start')), /progression_expired/);
  const item = achievement(active, 'start');
  assert.equal(item.reward.orbs, 3);
  const orphan = db.doc(`orb_wallets/${uid}/ledger/progression_achievement_start_0`);
  await orphan.create({amount: 3});
  await assert.rejects(claim(uid, item), /progression_ledger_conflict/);
  assert.equal((await run(uid)).xp, 457);
  await orphan.delete();
  await db.doc(`orb_wallets/${uid}`).update({balance: '41'});
  await assert.rejects(claim(uid, item), /invalid_wallet/);
  assert.equal((await get(`orb_wallets/${uid}`)).balance, '41');
  await db.doc(`orb_wallets/${uid}`).update({balance: 41});
  await Promise.all([claim(uid, item), claim(uid, item)]);
  const wallet = await get(`orb_wallets/${uid}`);
  assert.equal(wallet.balance, 44);
  assert.equal(wallet.lifetimeEarned, 53);
  assert.equal(wallet.locked, 9);
  assert.equal((await db.collection(`orb_wallets/${uid}/ledger`).get()).size, 1);
  await claim(uid, active.ranks[0]);
  assert.deepEqual((await get(`users/${uid}`)).ownedCosmetics, ['neon', 'sakura']);
  await db.doc(`entitlements/${uid}`).update({'avatarDecorationGrants.progression_rank_1': {kind: 'achievement', enabled: false}});
  await assert.rejects(claim(uid, active.ranks[1]), /progression_grant_conflict/);
  assert.equal((await run(uid)).ranks[1].claimed, false);
  await db.doc(`entitlements/${uid}`).update({avatarDecorationGrants: {other: {kind: 'event'}}});
  await claim(uid, active.ranks[1]);
  await claim(uid, active.ranks[2]);
  const access = await avatarDecorationAccess.run(request(uid, {}));
  assert.equal(access.access.effect_aurora.allowed, true);
  assert.equal(access.access.nameplate_lunar.allowed, true);
  await avatarDecorationApply.run(request(uid, {slot: 'effect', id: 'effect_aurora'}));
  await avatarDecorationApply.run(request(uid, {slot: 'nameplate', id: 'nameplate_lunar'}));
  const selected = await get(`avatar_decorations/${uid}`);
  assert.equal(selected.effectId, 'effect_aurora');
  assert.equal(selected.nameplateId, 'nameplate_lunar');
  const membership = await get(`entitlements/${uid}`);
  assert.equal(membership.tierId, 'silver');
  assert.deepEqual(membership.avatarDecorationGrants.other, {kind: 'event'});
  t.mock.timers.tick(20000);
  assert.equal((await claim(uid, item)).balance, 44);
  assert.equal((await run(uid)).claims.length, 4);
});
