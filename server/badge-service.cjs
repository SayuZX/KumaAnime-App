'use strict';

const {isDeepStrictEqual} = require('node:util');
const {db} = require('../functions/lib/src/core/firebase.js');
const {writeAudit} = require('../functions/lib/src/core/audit.js');
const {calculateLevel} = require('../functions/lib/src/watch/watchLogic.js');
const {recordMilestones, windowAt} = require('../functions/lib/src/quests/progress.js');
const {accessPolicy} = require('../functions/lib/src/nchat/privacy.js');
const {allow, valid, fail, uidKey, list, text, canChat, FieldValue} = require('./nova-access-common.cjs');
const {badgeCatalog, claimMetrics} = require('./badge-catalog.cjs');
const {grantSeasonal, ownsSeasonal, seasonalReceipts} = require('./seasonal.cjs');
const {badgeMetrics, profileMetrics} = require('./badge-activity.cjs');
const {badgeActivity, notify} = require('./progression-activity.cjs');
const {rankState, recordRanks, xpPolicy, rewardXp} = require('./badge-rank.cjs');
const {catalog, legacy} = require('./progression-catalog.cjs');
const {count, increment} = require('./progression-state.cjs');

const grants = db.collection('nova_badge_grants');
const configRef = db.doc('app_config/nova_badges');
const visibleRevision = tx => tx.set(db.doc('nchat_meta/rank_user'), {updatedAt: FieldValue.serverTimestamp()});
const inPeriod = (item, now) => item.start <= now && (!item.end || now < item.end);
const eligible = (item, source, now) => inPeriod(item, now) && (!item.premium || source.all.premium > 0);
const progress = (item, source) => Math.min(count(source[item.period]?.[item.metric]), item.target);

async function settings(tx, now) {
  const config = (await tx.get(configRef)).data() ?? {};
  return {config, prepared: badgeCatalog(now, config)};
}

function eventMetrics(account, source, prepared, now) {
  for (const badge of prepared.badges) {
    if (!claimMetrics.has(badge.metric)) continue;
    const saved = account.eventBadges?.[badge.id];
    if (!saved) continue;
    for (const [period, row] of Object.entries(source)) {
      if (saved.at >= windowAt(period, now).start) row[badge.metric] = Math.max(count(row[badge.metric]), 1);
    }
  }
  source.seasonal.seasonalGoals = prepared.missions.filter(item => item.kind === 'seasonal' &&
    eligible(item, source, now) && progress(item, source) >= item.target).length;
}

async function metrics(tx, uid, user, account, now, prepared, totals) {
  const source = await badgeMetrics(tx, uid, user, account, now, totals, prepared);
  source.all.xp = count(user.xp);
  eventMetrics(account, source, prepared, now);
  return source;
}

function migrate(account, prepared) {
  if (account.badgeInventory) return;
  const inventory = account.badgeInventory = {};
  const ranks = prepared.badges.filter(item => item.group === 'rank');
  for (const [old, id] of Object.entries(legacy)) {
    const record = account.unlocks?.[`achievement_${old}`];
    if (record || account.badges?.includes(old)) inventory[id] = {at:count(record?.at), source:'legacy'};
  }
  for (const id of account.badges ?? []) {
    if (/^seasonal_\d+$/.test(id)) inventory[legacy.seasonal] ??= {at:0, source:'legacy'};
    if (/^rank_[0-8]$/.test(id)) {
      const rank = ranks[Number(id.slice(5))];
      if (rank) inventory[rank.id] = {at:count(account.unlocks?.[id]?.at), source:'legacy'};
    }
  }
  account.equipped = (account.pinned ?? []).map(id => legacy[id]).filter(id => id && inventory[id]).slice(0,5);
}

function earned(badge, ledger, value) {
  return value >= badge.target || (!badge.revocable && !!ledger[badge.id]);
}

function inventoryFor(ctx) {
  const {account, prepared, source, admin, now} = ctx;
  migrate(account, prepared);
  const ledger = account.badgeInventory;
  const fresh = new Set(account.badgeFresh);
  const rows = prepared.badges.map(badge => {
    const {id, target, rarity, hidden, limited, exclusive, seasonal, requirement, eventId, group} = badge;
    const value = progress(badge, source);
    if (!earned(badge, ledger, value)) {
      if (badge.revocable) delete ledger[id];
    } else if (!ledger[id]) {
      const event = account.eventBadges?.[id];
      const origin = event ? 'event' : group === 'rank' ? 'rank' : group === 'profile' ? 'profile' : 'achievement';
      ledger[id] = {at:event?.at ?? now, source:origin};
      if (!admin[id] && (group !== 'rank' || target > count(account.baselineXp))) fresh.add(id);
    }
    const grant = admin[id] ? {at:admin[id], source:'admin'} : ledger[id];
    if (!grant) fresh.delete(id);
    return {id, owned:!!grant, obtainedAt:grant?.at || null, source:grant?.source ?? '',
      progress:grant ? target : value, target, rarity, requirement, hidden:!!hidden, limited:!!limited,
      exclusive:!!exclusive, seasonal:!!seasonal, eventId:eventId ?? null};
  });
  const owned = new Set(rows.filter(item => item.owned).map(item => item.id));
  const keep = id => owned.has(id) || ownsSeasonal(account, id);
  account.badgeFresh = [...fresh].filter(keep);
  account.equipped = (account.equipped ?? []).filter(keep);
  return rows;
}

async function collectedBadgeIds(tx, uid, account, prepared, source) {
  const admin = (await tx.get(grants.doc(uid))).get('badges') ?? {};
  // Legacy migration on this read must not consume the collection's first unlocks.
  if (!account.badgeInventory) {
    account = {...account};
    migrate(account, prepared);
  }
  const ids = [];
  for (const badge of prepared.badges) {
    if (admin[badge.id] || earned(badge, account.badgeInventory, progress(badge, source))) ids.push(badge.id);
  }
  return ids;
}

function mission(item, ctx) {
  const {source, now, account, config} = ctx;
  const {id, key, kind, title, description, banner, start, end, target, badgeIds} = item;
  const history = account.badgeHistory?.[`${kind}_${id}`] ?? [];
  const receipt = history.find(r => r.key === key);
  const xp = receipt?.xp ?? rewardXp(item.xp, config, now);
  const used = count(source.daily.earned);
  const value = eligible(item, source, now) ? progress(item, source) : 0;
  return {id,key,kind,title,description,banner,start,end,target,progress:receipt ? target : value,
    eligible:!receipt && eligible(item, source, now) && value >= target && (!xp || used + xp <= ctx.dailyXpLimit),
    claimedAt:receipt?.at ?? null, xp,badgeIds,history};
}

async function claim(ctx, key) {
  const {account, tx, uid, prepared, source, now, user, patch} = ctx;
  valid(text(key, 150) && /^[a-z0-9_]+$/.test(key));
  const item = [...prepared.missions, ...prepared.events].find(row => row.key === key);
  if (!item || !inPeriod(item, now)) fail('failed-precondition', 'progression_expired');
  const ref = db.doc(`nova_progression/${uid}/badge_claims/${key}`);
  if ((await tx.get(ref)).exists) return;
  const offer = mission(item, ctx);
  if (!eligible(item, source, now) || offer.progress < item.target) fail('failed-precondition', 'progression_locked');
  if (!offer.eligible) fail('resource-exhausted', 'daily_xp_limit');
  const {xp, badgeIds} = offer;
  const receipt = {at:now, key, xp, badgeIds};
  tx.create(ref, receipt);
  account.badgeHistory ??= {};
  const historyKey = `${item.kind}_${item.id}`;
  const history = account.badgeHistory[historyKey] ?? [];
  // Keep the interactive history bounded; the immutable receipts remain in SQLite.
  account.badgeHistory[historyKey] = [receipt, ...history.slice(0, 9)];
  for (const id of badgeIds) {
    const badge = prepared.badges.find(b => b.id === id);
    if (!badge || !claimMetrics.has(badge.metric)) continue;
    account.eventBadges ??= {};
    account.eventBadges[id] = {at:now, key};
  }
  if (xp) {
    patch.xp = user.xp = count(user.xp) + xp;
    patch.level = calculateLevel(patch.xp);
    patch.updatedAt = FieldValue.serverTimestamp();
    increment(source, {earned:xp, rewardXp:xp});
    source.all.xp = user.xp;
    recordMilestones(tx, uid, now, {earned:xp, rewardXp:xp});
  }
  if (item.kind !== 'event') await badgeActivity(tx, uid, now, {missions:1});
  eventMetrics(account, source, prepared, now);
  writeAudit(tx, {category:'entitlement', action:'nova_badge_claim', actorType:'user', actorUid:uid,
    subjectUid:uid, refPath:ref.path, metadata:receipt});
  return true;
}

async function collection({tx, uid, now, root, account, user, input, config, prepared, verified}) {
  const before = {equipped:account.equipped, verified:account.verifiedAccount, inventory:account.badgeInventory,
    fresh:account.badgeFresh};
  account.badgeInventory = account.badgeInventory && {...account.badgeInventory};
  if (verified) account.verifiedAccount = true;
  const source = await metrics(tx, uid, user, account, now, prepared);
  const admin = (await tx.get(grants.doc(uid))).get('badges') ?? {};
  const {dailyXpLimit, multiplier} = xpPolicy(config, now);
  const patch = {};
  const ctx = {tx, uid, now, account, user, config, prepared, source, admin, patch, dailyXpLimit};
  const claimed = input.action === 'claimBadgeEvent' && await claim(ctx, input.key);
  const xp = count(user.xp);
  const tiers = catalog(now, config, prepared).definitions.filter(item => item.group === 'rank');
  const promoted = recordRanks(account, tiers, xp, count(source.seasonal.earned), now);
  const ranks = rankState(account, source, xp, now, config);
  const inventory = inventoryFor(ctx);
  if (input.action === 'badges' && await grantSeasonal(tx, account, now)) patch.socialRevision = FieldValue.serverTimestamp();
  const seasonal = input.seasonalVersion === 1 ? seasonalReceipts(account) : undefined;
  const legacyView = !seasonal && account.seasonalBadges;
  const visible = id => !legacyView || !ownsSeasonal(account, id);
  if (input.action === 'equipBadges') {
    const {equipped} = input;
    valid(list(equipped, 5) && new Set(equipped).size === equipped.length && equipped.every(uidKey));
    for (const id of equipped) {
      allow(seasonal && ownsSeasonal(account, id) || inventory.some(row => row.id === id && row.owned));
    }
    if (legacyView) {
      // A legacy client edits only the slots it can see. Never evict a hidden badge.
      const next = [...equipped];
      account.equipped.forEach((id, index) => {
        if (!visible(id)) next.splice(index, 0, id);
      });
      valid(next.length <= 5);
      account.equipped = next;
    } else account.equipped = equipped;
  }
  if (input.action === 'ackBadges') {
    valid(list(input.ids, prepared.badges.length + (seasonal?.length ?? 0)) && input.ids.every(uidKey));
    const seen = new Set(input.ids);
    account.badgeFresh = account.badgeFresh.filter(id => !seen.has(id) || !visible(id));
  }
  if (!isDeepStrictEqual(before.equipped ?? [], account.equipped)) {
    patch.socialRevision = FieldValue.serverTimestamp();
    visibleRevision(tx);
  }
  if (promoted || claimed ||
      before.verified !== account.verifiedAccount || patch.socialRevision ||
      !isDeepStrictEqual(before.inventory, account.badgeInventory) || !isDeepStrictEqual(before.fresh, account.badgeFresh)) {
    tx.set(root, account);
    notify(tx, db, uid);
  }
  if (Object.keys(patch).length) tx.update(db.doc(`users/${uid}`), patch);
  return {uid,now,xp,...ranks,dailyXpLimit,multiplier,inventory,...(seasonal ? {seasonal} : {}),
    equipped:legacyView ? account.equipped.filter(visible) : account.equipped,
    fresh:legacyView ? account.badgeFresh.filter(visible) : account.badgeFresh,
    level:calculateLevel(xp), streak:count(account.streak), seasonEnd:windowAt('seasonal',now).end,
    events:prepared.events.map(item => mission(item, ctx)),missions:prepared.missions.map(item => mission(item, ctx)),
    extras:prepared.extras};
}

async function badgeRows(tx, viewer, uids, now) {
  valid(list(uids, 40) && uids.every(uidKey) && new Set(uids).size === uids.length);
  const {prepared} = await settings(tx, now);
  const catalog = new Map(prepared.badges.map(b => [b.id, b]));
  const rows = {};
  for (const uid of uids) {
    const [profile, state] = await tx.getAll(db.doc(`users/${uid}`), db.doc(`nova_progression/${uid}`));
    const user = profile.data();
    const account = state.data() ?? {};
    rows[uid] = [];
    if (!user || user.deletedAt || user.uid && user.uid !== uid || !canChat(user) || !account.equipped?.length) continue;
    const permits = await accessPolicy(tx, db, uid, viewer);
    if (uid !== viewer) {
      if (!permits('activityPrivacy') || !permits('achievementPrivacy') || !['everyone', 'friends'].includes(account.privacy ?? 'everyone')) continue;
      if (account.privacy === 'friends') {
        const friends = await tx.getAll(db.doc(`users/${uid}/friends/${viewer}`), db.doc(`users/${viewer}/friends/${uid}`));
        if (!friends.every(f => f.get('status') === 'accepted')) continue;
      }
    }
    const [admin, membership] = await tx.getAll(grants.doc(uid), db.doc(`entitlements/${uid}`));
    const live = profileMetrics(user, membership.data(), now);
    rows[uid] = account.equipped.filter(id => {
      if (ownsSeasonal(account, id)) return true;
      const badge = catalog.get(id);
      if (!badge) return false;
      if ((badge.group === 'screen' || [legacy.anime, legacy.movie, legacy.manga].includes(id)) && !permits('watchingPrivacy')) return false;
      if ((badge.group === 'music' || id === legacy.music) && (!permits('wishlistPrivacy') || !permits('listeningPrivacy'))) return false;
      if ((badge.group === 'world' || id === legacy.world) && !permits('worldPrivacy')) return false;
      return !!admin.get('badges')?.[id] || !!account.badgeInventory?.[id] &&
        (!badge.revocable || count(live[badge.metric]) >= badge.target);
    }).slice(0,5);
  }
  return {rows};
}

module.exports = {settings, metrics, collection, badgeRows, collectedBadgeIds};
