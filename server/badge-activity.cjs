'use strict';

const {db} = require('../functions/lib/src/core/firebase.js');
const {currentMembership} = require('../functions/lib/src/payments/membership.js');
const {windowAt, periods} = require('../functions/lib/src/quests/progress.js');
const {canChat, roleOf, uidKey} = require('./nova-access-common.cjs');
const {count, totals} = require('./progression-state.cjs');
const {mediaMetrics} = require('./badge-media.cjs');

// Only administrative profile fields and the server billing projection are
// authority. Neither equipped badges nor cosmetic grants confer privileges.
function profileMetrics(user, entitlement, now) {
  const role = roleOf(user);
  const active = currentMembership(entitlement, now);
  return {
    core: Number(role === 'founder'),
    verified: Number(user.verified === true || /^verified$/i.test(user.status)),
    creator: Number(user.creatorVerified === true || role === 'creator' ||
      Array.isArray(user.roles) && user.roles.some(value => typeof value === 'string' && value.toLowerCase() === 'creator')),
    moderator: Number(role === 'moderator'),
    developer: Number(role === 'developer'),
    premium: Number(!!active),
    earlyAccess: Number(['beta tester', 'betatester', 'beta_tester'].includes(role) || active?.subscriberRole === 'early_access'),
    supporter: Number(active?.subscriberRole === 'supporter' || entitlement?.sandbox !== true &&
      (entitlement?.supporter === true || count(entitlement?.totalDonated) > 0)),
  };
}

async function activeFriends(tx, uid, prepared) {
  let target = prepared ? 0 : Infinity;
  if (prepared) for (const list of [prepared.badges, prepared.missions, prepared.events]) {
    for (const item of list) if (item.metric === 'friends') target = Math.max(target, item.target);
  }
  if (!target) return 0;
  const friends = db.collection(`users/${uid}/friends`).where('status', '==', 'accepted').orderBy('__name__');
  let after, total = 0;
  do {
    const page = await tx.get((after ? friends.startAfter(after) : friends).select().limit(32));
    const peers = page.docs.filter(doc => doc.id !== uid && doc.id !== 'orbs-verified-bot' && uidKey(doc.id));
    if (peers.length) {
      const records = await tx.getAll(...peers.flatMap(({id}) => [db.doc(`users/${id}`), db.doc(`users/${id}/friends/${uid}`),
        db.doc(`users/${id}/blocks/${uid}`), db.doc(`users/${uid}/blocks/${id}`)]),
      {fieldMask: ['status', 'role', 'provider', 'anonymous', 'deletedAt', 'standing']});
      for (let i = 0; i < records.length; i += 4) {
        const peer = records[i].data();
        if (canChat(peer) && !peer.deletedAt && records[i + 1].get('status') === 'accepted' &&
            !records[i + 2].exists && !records[i + 3].exists) total++;
      }
    }
    after = page.size === 32 ? page.docs.at(-1).id : null;
  } while (after && total < target);
  return total;
}

async function badgeMetrics(tx, uid, user, account, now, source, prepared) {
  const windows = Object.fromEntries(periods.map(period => [period, windowAt(period, now)]));
  const refs = [db.doc(`entitlements/${uid}`), db.doc(`nova_badge_evidence/${uid}`), db.doc(`quest_states/${uid}`)];
  if (uidKey(user.clanId)) refs.push(db.doc(`clans/${user.clanId}`));
  const [rows, media, [membership, evidence, quests, clan], friends] = await Promise.all([
    source ?? totals(tx, uid, windows, true), mediaMetrics(tx, uid, user, account, now), tx.getAll(...refs), activeFriends(tx, uid, prepared),
  ]);
  const all = rows.all;
  const win = evidence.get('championshipWin');
  const adjudicated = count(win?.at) > 0 && win.at <= now && uidKey(win.competitionId) && uidKey(win.approvedBy) && win.approvedBy !== uid;
  Object.assign(all, profileMetrics(user, membership.data(), now), {
    verifiedAccount: Number(user.anonymous !== true && user.provider !== 'anonymous' &&
      (account.verifiedAccount === true || user.emailVerified === true)),
    bugHunter: Number(count(evidence.get('bugHunter.at')) > 0 && evidence.get('bugHunter.at') <= now),
    friends,
    bestStreak: Math.max(count(account.bestStreak), count(account.streak), count(quests.get('streak'))),
    foundedClan: Math.max(count(all.foundedClan), Number(clan?.get('createdBy') === uid)),
  });
  for (const period of periods) {
    const row = Object.assign(rows[period], media[period]);
    row.messages = count(row.message);
    row.callSeconds = Math.floor(count(row.callMillis) / 1000);
    row.togetherMinutes = Math.floor(count(row.togetherMillis) / 60000);
    row.championshipWin = Number(adjudicated && win.at >= windows[period].start);
    row.milestones = count(row.completion) + count(row.badgeMissions) + Math.max(0, count(row.achievements) - count(row.questAchievements));
    row.categories = Number(!!(row.movie || row.anime || row.series)) + Number(!!row.reading) +
      Number(!!(row.musicTracks || row.musicSeconds || row.music)) + Number(!!(row.messages || row.callSeconds || row.bunny)) +
      Number(!!(row.world || row.worldQuests || row.worldRegions));
  }
  return rows;
}

module.exports = {badgeMetrics, profileMetrics};
