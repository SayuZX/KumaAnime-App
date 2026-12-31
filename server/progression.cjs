'use strict';

const {db} = require('../functions/lib/src/core/firebase.js');
const {requireSignedIn} = require('../functions/lib/src/core/guards.js');
const {standingBlocks} = require('../functions/lib/src/nchat/standing.js');
const {calculateLevel} = require('../functions/lib/src/watch/watchLogic.js');
const {accessPolicy} = require('../functions/lib/src/nchat/privacy.js');
const {loginStreak} = require('../functions/lib/src/quests/missions.js');
const {recordMilestones, windowAt} = require('../functions/lib/src/quests/progress.js');
const {allow, canChat, fail, FieldValue, list, only, text, uidKey, valid} = require('./nova-access-common.cjs');
const {catalog} = require('./progression-catalog.cjs');
const {dailyXp, configure, rewards} = require('./progression-rewards.cjs');
const {notify, badgeActivity} = require('./progression-activity.cjs');
const {settings, metrics, collection, badgeRows, collectedBadgeIds} = require('./badge-service.cjs');
const {ownsSeasonal, seasonalReceipts} = require('./seasonal.cjs');
const {mediaAction} = require('./badge-media.cjs');
const {xpPolicy, rewardXp} = require('./badge-rank.cjs');
const {count, totals, increment, progress, unlock, view, history} = require('./progression-state.cjs');

const members = db.collection('users');
const accounts = db.collection('nova_progression');
const collectionActions = {badges: ['seasonalVersion'], equipBadges: ['equipped', 'seasonalVersion'],
  claimBadgeEvent: ['key', 'seasonalVersion'], ackBadges: ['ids', 'seasonalVersion']};
const actions = {...collectionActions, badgeMedia: ['media'], badgeRows: ['uids'], state: ['uid', 'rankVersion'],
  login: [], claim: ['key', 'rankVersion'], showcase: ['pinned', 'privacy', 'rankVersion'], history: ['before'], configure: ['config']};
const privacy = ['everyone', 'friends', 'nobody'];
const loginXp = 2;
const member = (user, uid) => canChat(user) && !user.deletedAt && (!user.uid || user.uid === uid) && uid !== 'orbs-verified-bot';

function accountData(snapshot, user) {
  if (!snapshot.exists) return {schema: 1, baselineXp: count(user.xp)};
  if (snapshot.get('schema') !== 1) fail('failed-precondition', 'progression_version');
  return snapshot.data();
}

async function audience(tx, uid, target, account) {
  const permits = await accessPolicy(tx, db, target, uid);
  const mode = account.privacy ?? 'everyone';
  allow(permits('activityPrivacy') && permits('achievementPrivacy') && ['everyone', 'friends'].includes(mode));
  if (mode === 'friends') {
    const links = await tx.getAll(db.doc(`users/${target}/friends/${uid}`), db.doc(`users/${uid}/friends/${target}`));
    allow(links.every(link => link.get('status') === 'accepted'));
  }
  return permits;
}

function persist(tx, uid, account, changed, patch, counters, now) {
  if (changed) tx.set(accounts.doc(uid), account);
  if (counters.earned) {
    patch.level = calculateLevel(patch.xp);
    patch.updatedAt = FieldValue.serverTimestamp();
  }
  if (Object.keys(patch).length) tx.update(members.doc(uid), patch);
  if (changed || Object.keys(counters).length) {
    recordMilestones(tx, uid, now, counters);
    notify(tx, db, uid);
  }
}

// Invoked in the durable quest worker transaction. Completions are queued
// writes there; include the just-evaluated contributions before recording dates.
async function settleMilestones(tx, uid, user, completions, at) {
  if (!member(user, uid)) return;
  const now = Date.now();
  const {config, prepared} = await settings(tx, now);
  const {definitions, windows} = catalog(now, config, prepared);
  const account = accountData(await tx.get(accounts.doc(uid)), user);
  const source = await metrics(tx, uid, user, account, now, prepared, await totals(tx, uid, windows, true));
  if (completions) {
    for (const [period, row] of Object.entries(source)) {
      if (at >= windows[period].start) row.completion = count(row.completion) + completions;
    }
  }
  const {changed, achievements} = unlock(definitions, account, source, count(user.xp), now);
  if (changed) {
    tx.set(accounts.doc(uid), account);
    tx.update(members.doc(uid), {socialRevision: FieldValue.serverTimestamp()});
    if (achievements) recordMilestones(tx, uid, now, {achievements});
  }
}

async function checkIn(tx, uid, account, user, now, day, patch, counters, config) {
  const last = count(account.lastLogin);
  if (last >= day) return false;
  const {streak} = loginStreak(last, count(account.streak), now, true);
  Object.assign(account, {lastLogin: day, streak, bestStreak: Math.max(count(account.bestStreak), streak)});
  counters.login = 1;
  const daily = await tx.get(db.doc(`nova_rank/user/daily/${day}_${uid}`));
  const remaining = xpPolicy(config, now).dailyXpLimit - count(daily.get('earned'));
  counters.earned = Math.min(rewardXp(loginXp, config, now), Math.max(0, remaining));
  if (counters.earned) patch.xp = user.xp = count(user.xp) + counters.earned;
  await badgeActivity(tx, uid, now, {login:true});
  return true;
}

function showcase(input, account, definitions) {
  const {pinned, privacy: mode} = input;
  valid(privacy.includes(mode) && list(pinned, 3) && new Set(pinned).size === pinned.length);
  for (const id of pinned) {
    const item = definitions.find(d => d.group === 'achievement' && d.id === id);
    valid(item);
    if (account.unlocks?.[item.name]?.key !== item.key) fail('failed-precondition', 'achievement_locked');
  }
  if (mode === account.privacy && pinned.length === account.pinned?.length && pinned.every((id, i) => id === account.pinned[i])) return false;
  Object.assign(account, {pinned, privacy: mode});
  return true;
}

async function claim(ctx) {
  const {input, definitions, receipts, totals, account, user, patch, counters, shop, root, now} = ctx;
  valid(text(input.key, 100) && input.key);
  const item = definitions.find(d => (receipts.get(d.key) ?? shop.quote(d)).key === input.key);
  if (!item) fail('failed-precondition', 'progression_expired');
  if (receipts.has(item.key)) return;
  if (progress(item, account, totals, user.xp) < item.target) fail('failed-precondition', 'progression_locked');
  const offer = shop.quote(item);
  const {xp, badge} = offer.reward;
  if (xp && count(totals.daily.earned) + xp > xpPolicy(ctx.config, now).dailyXpLimit) {
    fail('resource-exhausted', 'daily_xp_limit');
  }
  const receipt = await shop.pay(item, offer, root.collection('claims').doc(item.key), patch, user);
  if (badge) {
    account.badges ??= [];
    if (!account.badges.includes(badge)) account.badges.push(badge);
  }
  if (xp) {
    patch.xp = user.xp = count(user.xp) + xp;
    counters.earned = count(counters.earned) + xp;
    counters.rewardXp = xp;
    increment(totals, {earned: xp, rewardXp: xp});
  }
  receipts.set(item.key, receipt);
  return receipt;
}

async function run(tx, uid, input, verified) {
  const now = Date.now();
  const {action, uid: target = uid} = input;
  const self = target === uid;
  valid(uidKey(target));
  const root = accounts.doc(target);
  const [profile, state, viewer] = await tx.getAll(members.doc(target), root, ...(self ? [] : [members.doc(uid)]));
  const user = profile.data();
  allow(member(user, target) && (self || member(viewer.data(), uid)));
  if (action === 'showcase' || action === 'equipBadges') allow(!standingBlocks(user, 'profile'));
  if (user.xp !== undefined && (!Number.isSafeInteger(user.xp) || user.xp < 0 || user.xp > Number.MAX_SAFE_INTEGER - dailyXp - loginXp)) {
    fail('failed-precondition', 'invalid_xp');
  }
  if (action === 'history') return history(tx, root, input.before);
  if (action === 'badgeRows') return badgeRows(tx, uid, input.uids, now);
  if (action === 'badgeMedia') return mediaAction(tx, uid, input);
  const {config, prepared} = await settings(tx, now);
  const account = accountData(state, user);
  if (Object.hasOwn(collectionActions, action)) {
    return collection({tx, uid, now, root, account, user, input, config, prepared, verified});
  }
  if (action === 'configure') return configure(tx, uid, user, input, catalog(now, config, prepared).definitions, now);
  const permits = self ? null : await audience(tx, uid, target, account);
  const patch = {}, counters = {};
  const day = windowAt('daily', now);
  let changed = self && (action === 'state' || action === 'login') &&
    await checkIn(tx, uid, account, user, now, day.start, patch, counters, config);
  if (changed) tx.set(db.doc(`quest_pending/${day.start}_${uid}`), {uid, at: now});
  if (self && verified && !account.verifiedAccount) {
    account.verifiedAccount = true;
    changed = true;
  }
  if (action === 'login') {
    persist(tx, uid, account, changed, patch, counters, now);
    return {now, resetAt: day.end, streak: account.streak};
  }
  const {definitions, windows} = catalog(now, config, prepared);
  const base = await totals(tx, target, windows, self);
  if (changed) increment(base, counters);
  const source = self ? await metrics(tx, uid, user, account, now, prepared, base) : base;
  const ctx = {tx, input, root, now, uid: target, self, user, patch, counters, account, totals: source, definitions, windows, config,
    permits, receipts: new Map(), page: {claims: [], claimsMore: false}};
  if (!self) {
    const result = view(ctx);
    if (input.rankVersion === 2) {
      result.seasonal = seasonalReceipts(account);
      result.equippedSeasonal = (account.equipped ?? []).filter(id => ownsSeasonal(account, id));
    }
    return result;
  }
  ctx.shop = await rewards(tx, uid, definitions, now, config);
  const records = await tx.getAll(...definitions.map(item => root.collection('claims').doc(item.key)));
  for (const doc of records) if (doc.exists) ctx.receipts.set(doc.id, doc.data());
  const receipt = action === 'claim' ? await claim(ctx) : undefined;
  const unlocked = unlock(definitions, account, source, count(user.xp), now);
  if (unlocked.achievements) counters.achievements = unlocked.achievements;
  const selected = action === 'showcase' && showcase(input, account, definitions);
  if (selected) tx.set(db.doc('nchat_meta/rank_user'), {updatedAt:FieldValue.serverTimestamp()});
  if (unlocked.changed || selected || receipt) {
    changed = true;
    patch.socialRevision = FieldValue.serverTimestamp();
  }
  ctx.page = await history(tx, root, undefined, receipt);
  const result = view(ctx);
  if (input.rankVersion === 2) {
    source.all.xp = count(user.xp);
    result.badges = await collectedBadgeIds(tx, uid, account, prepared, source);
  }
  if (account.fresh?.length) {
    delete account.fresh;
    changed = true;
  }
  persist(tx, uid, account, changed, patch, counters, now);
  return result;
}

const novaProgression = {async run(request) {
  const {uid, emailVerified} = requireSignedIn(request);
  const input = request.data;
  allow(uidKey(uid) && input?.owner === uid);
  valid(typeof input.action === 'string' && Object.hasOwn(actions, input.action) && only(input, ['owner', 'action', ...actions[input.action]]));
  valid(input.rankVersion === undefined || input.rankVersion === 2);
  valid(input.seasonalVersion === undefined || input.seasonalVersion === 1);
  const readOnly = input.action === 'history' || input.action === 'badgeRows' ||
    input.action === 'state' && input.uid !== undefined && input.uid !== uid;
  return db.runTransaction(tx => run(tx, uid, input, emailVerified), {readOnly});
}};

module.exports = {novaProgression, settleMilestones};
