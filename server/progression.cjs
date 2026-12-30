'use strict';

const {db} = require('../functions/lib/src/core/firebase.js');
const {requireSignedIn} = require('../functions/lib/src/core/guards.js');
const {calculateLevel} = require('../functions/lib/src/watch/watchLogic.js');
const {accessPolicy} = require('../functions/lib/src/nchat/privacy.js');
const {loginStreak} = require('../functions/lib/src/quests/missions.js');
const {recordMilestones, windowAt} = require('../functions/lib/src/quests/progress.js');
const {allow, canChat, fail, FieldValue, list, only, text, uidKey, valid} = require('./nova-access-common.cjs');
const {catalog} = require('./progression-catalog.cjs');
const {dailyXp, configure, rewards} = require('./progression-rewards.cjs');
const {notify} = require('./progression-activity.cjs');
const {count, totals, increment, progress, unlock, view, history} = require('./progression-state.cjs');

const members = db.collection('users');
const accounts = db.collection('nova_progression');
const actions = {state: ['uid'], login: [], claim: ['key'], showcase: ['pinned', 'privacy'], history: ['before'], configure: ['config']};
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
  const {definitions, windows} = catalog(now);
  const account = accountData(await tx.get(accounts.doc(uid)), user);
  const source = await totals(tx, uid, windows, true);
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

function checkIn(account, user, now, day, patch, counters) {
  const last = count(account.lastLogin);
  if (last >= day) return false;
  const {streak} = loginStreak(last, count(account.streak), now, true);
  Object.assign(account, {lastLogin: day, streak, bestStreak: Math.max(count(account.bestStreak), streak)});
  counters.login = 1;
  counters.earned = loginXp;
  patch.xp = user.xp = count(user.xp) + loginXp;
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
  if (count(totals.daily.rewardXp) + xp > dailyXp) fail('resource-exhausted', 'daily_xp_limit');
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

async function run(tx, uid, input) {
  const now = Date.now();
  const {action, uid: target = uid} = input;
  const self = target === uid;
  valid(uidKey(target));
  const root = accounts.doc(target);
  const [profile, state, viewer] = await tx.getAll(members.doc(target), root, ...(self ? [] : [members.doc(uid)]));
  const user = profile.data();
  allow(member(user, target) && (self || member(viewer.data(), uid)));
  if (user.xp !== undefined && (!Number.isSafeInteger(user.xp) || user.xp < 0 || user.xp > Number.MAX_SAFE_INTEGER - dailyXp - loginXp)) {
    fail('failed-precondition', 'invalid_xp');
  }
  if (action === 'history') return history(tx, root, input.before);
  if (action === 'configure') return configure(tx, uid, user, input, catalog(now).definitions, now);
  const account = accountData(state, user);
  const permits = self ? null : await audience(tx, uid, target, account);
  const patch = {}, counters = {};
  const day = windowAt('daily', now);
  let changed = self && (action === 'state' || action === 'login') && checkIn(account, user, now, day.start, patch, counters);
  if (changed) tx.set(db.doc(`quest_pending/${day.start}_${uid}`), {uid, at: now});
  if (action === 'login') {
    persist(tx, uid, account, changed, patch, counters, now);
    return {now, resetAt: day.end, streak: account.streak};
  }
  const {definitions, windows} = catalog(now);
  const source = await totals(tx, target, windows, self);
  if (changed) increment(source, counters);
  const ctx = {tx, input, root, now, uid: target, self, user, patch, counters, account, totals: source, definitions, windows,
    permits, receipts: new Map(), page: {claims: [], claimsMore: false}};
  if (!self) return view(ctx);
  ctx.shop = await rewards(tx, uid, definitions, now);
  const records = await tx.getAll(...definitions.map(item => root.collection('claims').doc(item.key)));
  for (const doc of records) if (doc.exists) ctx.receipts.set(doc.id, doc.data());
  const receipt = action === 'claim' ? await claim(ctx) : undefined;
  const unlocked = unlock(definitions, account, source, count(user.xp), now);
  if (unlocked.achievements) counters.achievements = unlocked.achievements;
  const selected = action === 'showcase' && showcase(input, account, definitions);
  if (unlocked.changed || selected || receipt) {
    changed = true;
    patch.socialRevision = FieldValue.serverTimestamp();
  }
  ctx.page = await history(tx, root, undefined, receipt);
  const result = view(ctx);
  if (account.fresh?.length) {
    delete account.fresh;
    changed = true;
  }
  persist(tx, uid, account, changed, patch, counters, now);
  return result;
}

const novaProgression = {async run(request) {
  const {uid} = requireSignedIn(request);
  const input = request.data;
  allow(uidKey(uid) && input?.owner === uid);
  valid(typeof input.action === 'string' && Object.hasOwn(actions, input.action) && only(input, ['owner', 'action', ...actions[input.action]]));
  const readOnly = input.action === 'history' || input.action === 'state' && input.uid !== undefined && input.uid !== uid;
  return db.runTransaction(tx => run(tx, uid, input), {readOnly});
}};

module.exports = {novaProgression, settleMilestones};
