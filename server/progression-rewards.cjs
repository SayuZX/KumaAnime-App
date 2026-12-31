'use strict';

const {isAdminRole} = require('../functions/lib/src/core/guards.js');
const {writeAudit} = require('../functions/lib/src/core/audit.js');
const {db} = require('../functions/lib/src/core/firebase.js');
const {walletFrom, walletRef, ledgerRef, applyLedger} = require('../functions/lib/src/orbs/ledger.js');
const {decorationPolicy, decorationRequest} = require('../functions/lib/src/avatarDecorations/policy.js');
const {FieldValue, allow, exact, fail, integer, map, only, roleOf, valid} = require('./nova-access-common.cjs');

const rules = db.doc('app_config/progression_rewards');
const decorations = db.doc('app_config/avatar_decorations');
const {maxDailyXp: dailyXp, xpPolicy} = require('../functions/lib/src/quests/xp.js');
const frames = new Set(['sakura', 'ember', 'neon']);
const schema = 1;

// Zero financial rewards until an administrator activates a versioned schedule.
// Catalog IDs must be dedicated achievement grants, not membership or event IDs.
function approved(catalog, name, id, now) {
  if (frames.has(id)) return {slot: 'avatar', legacy: true};
  const slot = id.startsWith('effect_') ? 'effect' : id.startsWith('nameplate_') ? 'nameplate' : 'avatar';
  if (!id || id === 'none' || decorationRequest({id, slot})?.id !== id || !map(catalog?.items)) return null;
  const grantId = `progression_${name}`;
  const item = catalog.items[id];
  if (item?.access !== 'achievement' || item.grantId !== grantId) return null;
  if (Object.entries(catalog.items).some(([key, row]) => key !== id && (row?.grantId ?? key) === grantId)) return null;
  const grant = {kind: 'achievement'};
  const prospective = {avatarDecorationGrants: {[grantId]: grant}};
  if (!decorationPolicy(catalog, {}, prospective, undefined, now).decide(id)?.allowed) return null;
  return {slot, grantId};
}

function validRules(config, definitions, catalog, at) {
  if (!exact(config, ['schema', 'revision', 'enabled', 'startsAt', 'endsAt', 'rewards']) || config.schema !== schema ||
      !integer(config.revision, 1, 1e9) || !integer(config.startsAt, 1, Number.MAX_SAFE_INTEGER) ||
      !integer(config.endsAt, config.startsAt + 1, Number.MAX_SAFE_INTEGER) || typeof config.enabled !== 'boolean' ||
      !only(config.rewards, definitions.map(item => item.name))) return false;
  for (const [name, rule] of Object.entries(config.rewards)) {
    if (!only(rule, ['orbs', 'cosmetic']) || !integer(rule.orbs ?? 0, 0, 100)) return false;
    if (rule.cosmetic !== undefined && (typeof rule.cosmetic !== 'string' || !approved(catalog, name, rule.cosmetic, at))) return false;
    if (!rule.cosmetic && !rule.orbs) return false;
  }
  return true;
}

async function configure(tx, uid, user, input, definitions, now) {
  allow(isAdminRole(roleOf(user), Array.isArray(user.permissions) ? user.permissions : []));
  valid(exact(input, ['owner', 'action', 'config']));
  const [current, catalog] = await tx.getAll(rules, decorations);
  const {config} = input;
  valid(map(config) && validRules(config, definitions, catalog.data(), Math.max(config.startsAt, now)) &&
    (!config.enabled || config.startsAt >= now && Object.keys(config.rewards).length > 0));
  if (config.revision !== (current.get('revision') ?? 0) + 1) fail('aborted', 'schedule_changed');
  tx.set(rules, config);
  writeAudit(tx, {category: 'entitlement', action: 'progression_schedule', actorType: 'admin', actorUid: uid,
    subjectUid: null, refPath: rules.path, metadata: config});
  return {revision: config.revision, enabled: config.enabled};
}

async function rewards(tx, uid, definitions, now, badgeConfig) {
  const {multiplier} = xpPolicy(badgeConfig, now);
  const [plan, snapshot] = await tx.getAll(rules, walletRef(uid));
  const config = plan.data();
  let catalog, active = false;
  if (config?.enabled === true && config.startsAt <= now && config.endsAt > now) {
    catalog = (await tx.get(decorations)).data();
    active = validRules(config, definitions, catalog, now);
  }
  const wallet = {uid, exists: snapshot.exists, entriesSeen: new Set(), state: walletFrom(snapshot.data())};
  function quote(item) {
    const rule = active ? config.rewards[item.name] : undefined;
    const cosmetic = rule?.cosmetic ?? '';
    const slot = cosmetic ? approved(catalog, item.name, cosmetic, now).slot : '';
    const key = rule ? `${item.key}_v${config.revision}` : item.key;
    return {key, reward: {xp: Math.round(item.xp * multiplier), orbs: rule?.orbs ?? 0, badge: item.badge, cosmetic, slot}};
  }
  async function pay(item, offer, ref, profile, user) {
    const {reward, key} = offer;
    const entryId = `progression_${item.key}`;
    const grant = reward.cosmetic && approved(catalog, item.name, reward.cosmetic, now);
    const entitlement = db.doc(`entitlements/${uid}`);
    if ((await tx.get(ledgerRef(uid, entryId))).exists) fail('failed-precondition', 'progression_ledger_conflict');
    if (grant?.grantId) {
      const previous = (await tx.get(entitlement)).get('avatarDecorationGrants');
      if (previous !== undefined && !map(previous)) fail('failed-precondition', 'progression_grant_conflict');
      if (previous && Object.hasOwn(previous, grant.grantId)) {
        const saved = previous[grant.grantId];
        if (saved?.kind !== 'achievement' || saved.enabled === false || saved.validUntil != null) {
          fail('failed-precondition', 'progression_grant_conflict');
        }
      } else {
        tx.set(entitlement, {avatarDecorationGrants: {[grant.grantId]: {kind: 'achievement', source: item.key, grantedAt: now}}}, {merge: true});
      }
    } else if (grant?.legacy) {
      if (user.ownedCosmetics != null && !Array.isArray(user.ownedCosmetics)) fail('failed-precondition', 'invalid_inventory');
      profile.ownedCosmetics = FieldValue.arrayUnion(reward.cosmetic);
    }
    if (reward.orbs) {
      if (snapshot.exists && ((snapshot.get('uid') !== undefined && snapshot.get('uid') !== uid) ||
          !integer(snapshot.get('balance'), 0, Number.MAX_SAFE_INTEGER - 100) ||
          Object.keys(wallet.state).some(field => snapshot.get(field) !== undefined && !integer(snapshot.get(field), 0, Number.MAX_SAFE_INTEGER - 100)))) {
        fail('failed-precondition', 'invalid_wallet');
      }
      applyLedger(tx, wallet, {uid, entryId, kind: 'quest_reward', amount: reward.orbs, lockedDelta: 0,
        eventId: item.key, refType: 'progression', refId: item.id, actorUid: uid});
    }
    const receipt = {key, id: item.id, title: item.title, titleId: item.titleId, at: now, reward};
    tx.create(ref, receipt);
    writeAudit(tx, {category: reward.orbs ? 'ledger' : 'entitlement', action: 'progression_claim', actorType: 'user',
      actorUid: uid, subjectUid: uid, refPath: ref.path, metadata: {key, reward}});
    return receipt;
  }
  return {quote, pay, wallet};
}

module.exports = {dailyXp, configure, rewards};
