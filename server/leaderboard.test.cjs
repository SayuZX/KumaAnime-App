'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join, resolve} = require('node:path');
const {createRequire} = require('node:module');
const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
const directory = mkdtempSync(join(tmpdir(), 'nova-progress-'));
process.env.NOVA_DATABASE = join(directory, 'progress.sqlite');
const {db} = sdk('./lib/src/core/firebase.js');
const {questGetState, questClaim} = sdk('./lib/src/quests/callables.js');
const {loginStreak} = sdk('./lib/src/quests/missions.js');
const {recordProgress, windowAt} = sdk('./lib/src/quests/progress.js');
const {nchatMessage} = sdk('./lib/src/nchat/messages.js');
const {nchatBoard} = sdk('./lib/src/nchat/board.js');
const {worldSync} = sdk('./lib/src/world/callables.js');
const {Timestamp} = sdk('firebase-admin/firestore');
const {novaLeaderboard} = require('./leaderboard.cjs');
const {readData, commitData} = require('./nova-access.cjs');
const day = 86400000;
const now = Date.UTC(2028, 1, 29, 12);
const request = (uid, fields = {}) => ({auth: {uid, token: {firebase: {sign_in_provider: 'password'}}}, data: {owner: uid, ...fields}});
const get = async path => (await db.doc(path).get()).data();
const member = (uid, data = {}) => db.doc(`users/${uid}`).set({uid, role: 'member', anonymous: false, username: uid, ...data});
const load = uid => questGetState.run(request(uid));
const claim = (uid, input) => questClaim.run(request(uid, input));
const rank = (uid, input) => novaLeaderboard.run(request(uid, {kind: 'user', metric: 'xp', period: 'all', scope: 'global', ...input}));
const publish = (uid, config, questId) => novaLeaderboard.run(request(uid, {action: 'configure', config, ...(questId ? {questId} : {})}));

test.before(() => { test.mock.timers.enable({apis: ['Date'], now}); });
test.after(async () => {
  test.mock.timers.reset();
  await db.terminate();
  rmSync(directory, {recursive: true});
});

test('UTC resets cross leap day, Monday and the season edge, with no duplicate or missed-day streak credit', () => {
  const midnight = Date.UTC(2028, 1, 29);
  assert.equal(windowAt('monthly', now).end, Date.UTC(2028, 2, 1));
  assert.equal(windowAt('weekly', now).start, Date.UTC(2028, 1, 28));
  const next = windowAt('seasonal', now).end;
  assert.equal(windowAt('seasonal', next).start, next);
  assert.deepEqual(loginStreak(midnight, 7, now, true), {streak: 7, checkedIn: true});
  assert.deepEqual(loginStreak(midnight - day, 6, now, true), {streak: 7, checkedIn: true});
  assert.deepEqual(loginStreak(midnight - 2 * day, 6, now, true), {streak: 1, checkedIn: true});
});

test('concurrent check-ins and single/bulk claims settle once while preserving legacy referral and wallet fields', async () => {
  await member('login');
  await db.doc('orb_wallets/login').set({balance: 30, locked: 4, lifetimeEarned: 50, lifetimeRedeemed: 16});
  await db.doc('quest_states/login').set({inviteOneFriendCompleted: true, approvedReferralCount: 3,
    streak: 6, lastCheckIn: windowAt('daily', now).start - day});
  const initial = await load('login');
  const checkIn = {action: 'checkin', day: initial.day};
  await assert.rejects(questGetState.run({auth: {uid: 'login', token: {firebase: {sign_in_provider: 'anonymous'}}}, data: {}}), /account_required/);
  await assert.rejects(claim('login', {...checkIn, day: initial.day - day}), /quest_expired/);
  await assert.rejects(claim('login', {...checkIn, progress: 999}), /invalid_claim/);
  await Promise.all([claim('login', checkIn), claim('login', checkIn)]);
  const state = await load('login');
  assert.equal(state.streak, 7);
  assert.equal(state.quests.find(q => q.id === 'monthly_visits').progress, 1);
  const login = state.quests.find(q => q.id === 'daily_login');
  const streak = state.quests.find(q => q.id === 'seven_days');
  const incomplete = state.quests.find(q => q.id === 'weekly_watch');
  assert.equal(state.quests.find(q => q.id === 'invite_1_friend').progress, 3);
  await assert.rejects(claim('login', {action: 'all', keys: [login.key, incomplete.key]}), /quest_not_completed/);
  assert.equal((await get('orb_wallets/login')).balance, 30);
  const single = {questId: login.id, key: login.key};
  await assert.rejects(claim('login', {...single, rewardOrbs: 100000}), /invalid_claim/);
  await assert.rejects(claim('login', {...single, owner: 'other'}), /account_changed/);
  const all = {action: 'all', keys: [login.key, streak.key, streak.key]};
  const results = await Promise.all([claim('login', single), claim('login', all), claim('login', all)]);
  assert.equal(results.reduce((sum, result) => sum + result.rewardOrbs, 0), login.rewardOrbs + streak.rewardOrbs);
  const wallet = await get('orb_wallets/login');
  assert.equal(wallet.balance, 30 + login.rewardOrbs + streak.rewardOrbs);
  assert.equal(wallet.lifetimeEarned, 50 + login.rewardOrbs + streak.rewardOrbs);
  assert.equal(wallet.locked, 4);
  assert.equal(wallet.lifetimeRedeemed, 16);
  assert.equal((await db.collection('orb_wallets/login/ledger').get()).size, 2);
  assert.equal((await get('quest_states/login')).completedCount, 2);
  assert.equal((await get('quest_states/login')).approvedReferralCount, 3);
  await db.doc('users/login').update({orbs: 9999});
  const walletView = uid => readData(db, {uid, firebase: {sign_in_provider: 'password'}}, {path: 'orb_wallets/login'});
  assert.equal((await walletView('login')).docs[0].data.balance, wallet.balance);
  await assert.rejects(walletView('other'), {code: 'permission-denied'});
  assert.equal((await load('login')).history.filter(q => q.claimedAt).length, 2);
  assert.equal((await db.collection('users/login/notifications').get()).size, 2);
});

test('opt-in partial claims skip stale and incomplete keys and settle the eligible receipt exactly once', async () => {
  await member('partial');
  const initial = await load('partial');
  const today = initial.quests.find(q => q.id === 'daily_login');
  const incomplete = initial.quests.find(q => q.id === 'weekly_watch');
  const stale = `daily_login_daily_${initial.day - day}`;
  await claim('partial', {action: 'checkin', day: initial.day});
  const keys = [today.key, stale, incomplete.key, today.key];
  await assert.rejects(claim('partial', {action: 'all', keys}), /quest_expired/);
  await assert.rejects(claim('partial', {action: 'all', keys, allowPartial: 'true'}), /invalid_claim/);
  const submit = () => claim('partial', {action: 'all', keys, allowPartial: true});
  const results = await Promise.all([submit(), submit()]);
  results.push(await submit());
  for (const result of results) {
    assert.equal(result.status, 'partial');
    assert.deepEqual(result.skipped, [stale, incomplete.key]);
  }
  assert.equal(results.reduce((sum, result) => sum + result.rewardOrbs, 0), today.rewardOrbs);
  const after = await load('partial');
  assert.equal(after.wallet.balance, today.rewardOrbs);
  assert.deepEqual(after.history.filter(row => row.claimedAt).map(row => row.key), [today.key]);
  assert.equal((await db.collection('orb_wallets/partial/ledger').get()).size, 1);
});

test('receipt replay after a reset cannot take the next day’s reward; ledger mismatches roll back the whole batch', async () => {
  await member('rollover');
  const state = await load('rollover');
  const today = state.quests.find(q => q.id === 'daily_login');
  await claim('rollover', {action: 'checkin', day: state.day});
  await db.doc(`orb_wallets/rollover/ledger/quest_${today.key}`).create({amount: 1});
  await assert.rejects(claim('rollover', {questId: today.id, key: today.key}), /quest_ledger_conflict/);
  assert.equal(await get('orb_wallets/rollover'), undefined);
  assert.equal((await get(`quest_states/rollover/completed/${today.key}`)).claimedAt, null);
  await assert.rejects(claim('rollover', {questId: today.id, key: `daily_login_daily_${state.day - day}`}), /quest_expired/);
  await assert.rejects(load('missing'), /member_required/);
});

test('only administrator-owned rules count, exact event starts exclude earlier XP, expired or disabled events cannot pay', async () => {
  await member('admin', {role: 'administrator'});
  await member('alex');
  const event = {title: 'Spring', titleId: 'Musim semi', enabled: true, category: 'event', period: 'all',
    startsAt: now - 100, endsAt: now + 100, objective: 'message', target: 2, rewardOrbs: 6};
  await assert.rejects(publish('alex', event, 'spring'), /not_allowed/);
  await assert.rejects(publish('admin', {...event, rewardOrbs: -1}, 'spring'), /invalid_data/);
  await publish('admin', event, 'spring');
  await db.doc('nchat_quests/old').set({title: 'Legacy', reward: 100, sponsor: 'Studio'});
  await db.runTransaction(async tx => {
    recordProgress(tx, 'alex', 'message', now - 101);
    recordProgress(tx, 'alex', 'message', now - 100);
  });
  const state = await load('alex');
  const spring = state.quests.find(q => q.id === 'spring');
  assert.equal(spring.progress, 1);
  const old = state.quests.find(q => q.id === 'old');
  assert.equal(old.rewardOrbs, 100);
  await assert.rejects(claim('alex', {questId: old.id, key: old.key}), /quest_not_completed/);
  await db.runTransaction(async tx => recordProgress(tx, 'alex', 'message', now));
  assert.equal((await load('alex')).quests.find(q => q.id === 'spring').completed, true);
  await publish('admin', {enabled: false}, 'spring');
  await assert.rejects(claim('alex', {questId: 'spring', key: spring.key}), /quest_expired/);
  await publish('admin', event, 'spring');
  test.mock.timers.tick(100);
  await assert.rejects(claim('alex', {questId: 'spring', key: spring.key}), /quest_expired/);
  assert.equal(await get('orb_wallets/alex'), undefined);
});

test('eligible chat retries and RSVP toggles do not mint additional progress; community rankings hide private groups', async () => {
  await member('reader');
  await member('host');
  const room = {kind: 'community', ownerId: 'host', name: 'Book club', visibility: 'public', participants: ['host', 'reader']};
  await db.doc('chats/club').create(room);
  await db.doc('chats/secret').create({...room, visibility: 'private'});
  const send = request('reader', {action: 'send', id: 'club', clientMessageId: 'ad045a26-6808-4efc-8cf7-c4dde3439a88',
    message: {type: 'text', text: 'New chapter'}});
  await Promise.all([nchatMessage.run(send), nchatMessage.run(send)]);
  await db.doc('chats/club/board/reading').create({kind: 'event', attending: 0, uid: 'host', endsAt: Timestamp.fromMillis(now + day)});
  for (const going of [true, false, true]) {
    await nchatBoard.run(request('reader', {action: 'rsvp', id: 'club', postId: 'reading', going}));
  }
  const state = await load('reader');
  assert.equal(state.quests.find(q => q.id === 'community_chat').progress, 1);
  const board = await rank('reader', {kind: 'community', metric: 'events', period: 'weekly'});
  assert.deepEqual(board.rows.map(item => [item.id, item.value]), [['club', 1]]);
  assert.equal(board.personal.position, 1);
});

test('account edits invalidate live ranks, but presence does not and hidden photos stay hidden', async () => {
  const uid = 'readerProfile';
  await member(uid, {xp: 1, badges: ['EARLY_SUPPORTER', 'BETA_TESTER'], photoURL: 'old', clanTag: 'old'});
  await member('observer');
  const read = async () => (await rank('observer', {query: uid})).rows[0];
  const edit = data => commitData(db, {uid, firebase: {sign_in_provider: 'password'}}, {
    writes: [{op: 'update', path: `users/${uid}`, data}],
  });
  const revision = async () => (await db.doc('nchat_meta/rank_user').get()).updateTime;
  await edit({nickname: 'Spring reader', avatar: 'new', avatarFrameId: 'gold'});
  const visible = await read();
  assert.equal(visible.name, 'Spring reader');
  assert.equal(visible.avatar, 'new');
  assert.equal(visible.frame, 'gold');
  assert.equal(visible.clanTag, '');
  assert.equal((await rank('observer', {metric: 'achievements', query: uid})).rows[0].value, 2);
  const first = await revision();
  assert.ok(first);
  await edit({online: true, lastSeen: {$op: 'now'}});
  assert.deepEqual(await revision(), first);
  await edit({displayName: 'Summer reader', avatarUrl: 'other'});
  assert.notDeepEqual(await revision(), first);
  assert.equal((await read()).name, 'Summer reader');
  const settings = (revision, values) => commitData(db, {uid, firebase: {sign_in_provider: 'password'}}, {
    writes: [{op: 'set', path: `users/${uid}/nchatSettings/account`, data: {version: 1, revision, values}}],
  });
  const beforePrivacy = await revision();
  await settings(1, {avatarPrivacy: 'nobody'});
  assert.notDeepEqual(await revision(), beforePrivacy);
  assert.equal((await read()).avatar, '');
  assert.equal((await read()).frame, '');
  const hidden = await revision();
  await settings(2, {swipeReply: false});
  assert.deepEqual(await revision(), hidden);
  await settings(3, {avatarPrivacy: 'selected', selected: ['observer']});
  assert.notDeepEqual(await revision(), hidden);
  assert.equal((await read()).avatar, 'other');
  await settings(4, {neverAllow: ['observer']});
  assert.equal(await read(), undefined);
  await settings(5, {neverAllow: [], avatarPrivacy: 'friends'});
  const {friendshipChange} = sdk('./lib/src/friends/callables.js');
  const change = (owner, peer, action) => friendshipChange.run(request(owner, {peer, action}));
  const beforeFriend = await revision();
  await change(uid, 'observer', 'send');
  await change('observer', uid, 'accept');
  assert.notDeepEqual(await revision(), beforeFriend);
  assert.equal((await read()).avatar, 'other');
  const beforeBlock = await revision();
  await change(uid, 'observer', 'block');
  assert.notDeepEqual(await revision(), beforeBlock);
  assert.equal(await read(), undefined);
  await change(uid, 'observer', 'unblock');
  assert.equal((await read()).avatar, '');
  await db.doc(`users/${uid}`).delete();
});

test('regional and friend scopes, privacy, search, movement, server weighting, ties and pagination preserve absolute rank', async () => {
  await member('first', {xp: 220, countryCode: 'ID'});
  await member('second', {xp: 220, countryCode: 'id'});
  await member('third', {xp: 200, countryCode: 'JP', avatar: 'private.png'});
  await member('hidden', {xp: 10000, countryCode: 'ID'});
  await db.doc('users/hidden/nchatSettings/account').set({values: {achievementPrivacy: 'nobody'}});
  await db.doc('users/third/nchatSettings/account').set({values: {avatarPrivacy: 'nobody'}});
  await db.doc('users/second/friends/third').set({status: 'accepted'});
  await db.doc('users/third/friends/second').set({status: 'accepted'});
  await db.doc('users/second/friends/first').set({status: 'outgoing'});
  for (let i = 0; i < 35; ++i) await member(`extra${i}`, {xp: i + 2});
  await db.runTransaction(async tx => {
    for (let i = 0; i < 5; i++) recordProgress(tx, 'second', 'message', now - day);
    recordProgress(tx, 'second', 'message', now);
    recordProgress(tx, 'first', 'watch', now, {xp: 5});
  });
  const regional = await rank('second', {scope: 'regional'});
  assert.deepEqual(regional.rows.map(item => item.id), ['first', 'second']);
  const friends = await rank('second', {scope: 'friends'});
  assert.deepEqual(friends.rows.map(item => item.id), ['second', 'third']);
  assert.equal(friends.rows[1].avatar, '');
  const search = await rank('second', {query: '@third'});
  assert.equal(search.rows[0].position, 3);
  assert.equal(search.personal.position, 2);
  const first = await rank('second', {});
  const second = await rank('second', {offset: first.next});
  assert.equal(second.rows[0].position, 31);
  assert.ok(first.revision);
  assert.equal(first.revision, second.revision);
  assert.equal(new Set([...first.rows, ...second.rows].map(row => row.id)).size, first.rows.length + second.rows.length);
  await db.doc('users/third').update({avatar: 'still-private.png'});
  assert.equal((await rank('second', {offset: first.next})).revision, first.revision);
  await db.doc('users/first/blocks/second').create({});
  const changed = await rank('second', {offset: first.next});
  assert.notEqual(changed.revision, first.revision);
  assert.ok(changed.rows.every(row => !first.rows.some(old => old.id === row.id)));
  const refreshed = await rank('second', {});
  assert.equal(refreshed.personal.position, 1);
  assert.ok(!refreshed.rows.some(row => row.id === 'first'));
  assert.deepEqual((await rank('second', {query: 'first'})).rows, []);
  assert.equal(refreshed.revision, changed.revision);
  await db.doc('users/first/blocks/second').delete();
  await member('removed', {xp: 1000, deletedAt: Timestamp.fromMillis(now)});
  assert.deepEqual((await rank('second', {query: 'removed'})).rows, []);
  const daily = await rank('second', {period: 'daily'});
  assert.equal(daily.personal.movement, 1 - daily.personal.position);
  await member('owner', {role: 'administrator'});
  await publish('owner', {weights: {user: {xp: 2, level: 0}}, rewards: {user: {all: [{rank: 1, title: 'Badge'}]}}});
  const weighted = await rank('second', {metric: 'score'});
  assert.equal(weighted.personal.value, 440);
  assert.equal(weighted.weights.xp, 2);
  assert.equal(weighted.weights.level, 0);
  assert.equal(weighted.rows.find(row => row.id === weighted.personal.id).value, weighted.personal.value);
  assert.equal(weighted.rewards[0].title, 'Badge');
  await assert.rejects(rank('second', {value: 999999}), /invalid_data/);
});

test('world saves credit a new best once per server day and never use the uploaded score as points', async () => {
  await member('world');
  const {calendar} = await worldSync.run(request('world', {revision: 0}));
  const save = (revision, score) => worldSync.run(request('world', {revision, snapshot: JSON.stringify({version: 1, progress: {
    day: Math.floor(calendar.now / day), quests: {login: {claimed: true, count: 1}, hunt: {claimed: true, count: 10}},
    player: {level: 2, season: {id: calendar.seasonId, score, claimed: [], currency: 1}},
  }})}));
  await assert.rejects(save(0, 21), /invalid_world_score/);
  await save(0, 20);
  await save(1, 40);
  await save(1, 40);
  const world = await rank('world', {metric: 'world', period: 'seasonal'});
  assert.equal(world.personal.value, 1);
  assert.equal((await load('world')).quests.find(q => q.id === 'world_days').progress, 1);
});

test('seasonal clan XP honors the canonical season, and contribution includes server-settled donations', async () => {
  await member('captain', {clanId: 'guild', countryCode: 'ID'});
  const start = windowAt('seasonal', now).start;
  await db.doc('clans/guild').set({name: 'Guild', leaderUid: 'captain', totalXp: 1310, seasonId: `nova-${start}`, seasonXp: 310});
  await db.doc('clans/stale').set({name: 'Previous champions', totalXp: 9000, seasonId: `nova-${start - day}`, seasonXp: 9000});
  await db.doc('clans/guild/guild/hall').set({dailyWins: 4, weeklyWins: 2});
  await db.doc('clans/guild/members/captain').set({role: 'leader', uid: 'captain'});
  await db.runTransaction(async tx => {
    recordProgress(tx, 'captain', 'clan', now, {clan: 'guild', amount: 20, victories: 1});
    recordProgress(tx, 'captain', 'donation', now, {clan: 'guild', amount: 5});
  });
  const season = await rank('captain', {kind: 'clan', period: 'seasonal'});
  assert.deepEqual(season.rows.map(item => [item.id, item.value]), [['guild', 310]]);
  const daily = await rank('captain', {kind: 'clan', period: 'daily', metric: 'contribution'});
  assert.equal(daily.personal.value, 25);
  const all = await rank('captain', {kind: 'clan', metric: 'quests'});
  assert.equal(all.personal.value, 6);
  const missions = await load('captain');
  assert.equal(missions.quests.find(q => q.id === 'clan_xp').progress, 20);
  await db.doc('clans/guild/members/captain').delete();
  assert.equal((await rank('captain', {kind: 'clan', period: 'seasonal'})).personal, null);
  assert.deepEqual((await rank('captain', {kind: 'clan', scope: 'friends'})).rows, []);
});

test('only capable clients receive the tenth rank; server thresholds govern personal and seasonal rows, never grants', async t => {
  const uid = 'ranked_member';
  await member(uid, {xp: 200000, badges: ['nova_god']});
  const config = db.doc('app_config/nova_badges');
  t.after(() => config.delete());
  const legacy = await rank(uid, {query: uid});
  assert.equal(legacy.personal.rank, 8);
  assert.equal(legacy.rows[0].rank, 8);
  const current = await rank(uid, {rankVersion: 2, query: uid});
  assert.equal(current.personal.rank, 9);
  assert.equal(current.rows[0].rank, 9);
  assert.equal(current.personal.value, legacy.personal.value);
  await assert.rejects(rank(uid, {rankVersion: '2'}), /invalid_data/);
  await db.runTransaction(async tx => recordProgress(tx, uid, 'watch', Date.now(), {xp: 500}));
  const seasonal = await rank(uid, {period: 'seasonal', rankVersion: 2});
  assert.equal(seasonal.personal.rank, 1);
  await config.set({thresholds: [0, 100, 500, 1500, 3000, 6000, 12000, 30000, 100000, 300000]});
  assert.equal((await rank(uid, {period: 'seasonal', rankVersion: 2})).personal.rank, 2);
  assert.equal((await rank(uid, {rankVersion: 2})).personal.rank, 8);
});

test('message retries and daily cap clamp XP without dropping legitimate chat activity', async t => {
  const uid = 'chat_bonus';
  const config = db.doc('app_config/nova_badges');
  t.after(() => config.delete());
  const at = Date.now();
  await config.set({dailyXpLimit: 3, multipliers: [{start: at, end: at + day, multiplier: 2}]});
  await member(uid, {xp: 498});
  await db.doc('chats/bonus').create({kind: 'community', ownerId: 'host', name: 'Bonus', visibility: 'public', participants: ['host', uid]});
  const send = id => nchatMessage.run(request(uid, {action: 'send', id: 'bonus', clientMessageId: id,
    message: {type: 'text', text: `Original ${id}`}}));
  await Promise.all([send('first'), send('first')]);
  assert.equal((await get(`users/${uid}`)).xp, 500);
  await send('second');
  await send('third');
  assert.equal((await get(`users/${uid}`)).xp, 501);
  const daily = await rank(uid, {period: 'daily'});
  assert.equal(daily.personal.value, 3);
  assert.equal((await get(`nova_rank/user/total/${uid}`)).message, 3);
});

test('history cursor disambiguates simultaneous completions and preserves earlier receipts when the catalog changes', async () => {
  await member('history');
  const batch = db.batch();
  for (let i = 0; i < 35; i++) {
    const key = `previous_${String(i).padStart(2, '0')}`;
    batch.create(db.doc(`quest_states/history/completed/${key}`), {key, id: key, title: key, at: now, completedAt: now,
      category: 'event', rewardOrbs: 3, claimedAt: now});
  }
  await batch.commit();
  const first = await load('history');
  const {key, at} = first.history.at(-1);
  const next = await questGetState.run(request('history', {before: {key, at}}));
  assert.equal(first.hasMore, true);
  assert.equal(next.hasMore, false);
  assert.equal(new Set([...first.history, ...next.history].map(item => item.key)).size, 35);
  assert.equal(next.history.at(-1).key, 'previous_00');
});
