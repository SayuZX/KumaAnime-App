'use strict';

const {db} = require('../functions/lib/src/core/firebase.js');
const {asMillis, DAY_MS} = require('../functions/lib/src/core/values.js');
const {calculateLevel} = require('../functions/lib/src/watch/watchLogic.js');
const {periods} = require('../functions/lib/src/quests/progress.js');
const {integer, exact, valid} = require('./nova-access-common.cjs');
const {maxLegacyRank, recordRanks, rankState} = require('./badge-rank.cjs');

const fields = ['earned', 'watch', 'reading', 'music', 'clan', 'community', 'world', 'completion', 'login'];
const metrics = new Set([...fields, 'movie', 'anime', 'event', 'message', 'achievements', 'rewardXp', 'bunny', 'gifts',
  'friendDays', 'callMillis', 'togetherMillis', 'reactions', 'hostedCalls', 'communityDays', 'nightDays', 'morningDays', 'nightMovies',
  'premiere', 'series', 'foundedClan', 'movieLibrary', 'collections', 'mangaChapters', 'badgeMissions', 'questAchievements']);
const privacyKeys = {anime: 'watchingPrivacy', movie: 'watchingPrivacy', manga: 'watchingPrivacy',
  together: 'watchingPrivacy', music: 'listeningPrivacy', world: 'worldPrivacy'};
const count = value => integer(value, 0, Number.MAX_SAFE_INTEGER) ? value : 0;
const root = db.doc('nova_rank/user');
const pageSize = 30;

function dailyRecords(row, data) {
  row.maxDailyMovies = Math.max(count(row.maxDailyMovies), count(data.movie));
  row.maxDailyAnime = Math.max(count(row.maxDailyAnime), count(data.anime));
  row.maxDailyMissions = Math.max(count(row.maxDailyMissions), count(data.completion) + count(data.badgeMissions));
}

async function totals(tx, uid, windows, self) {
  // The season is bounded to 60 UTC days. Address the user's buckets directly;
  // never scan another member's activity to render a profile.
  const today = windows.daily.start;
  const first = self ? Math.min(windows.seasonal.start, windows.monthly.start, windows.weekly.start) : windows.seasonal.start;
  const refs = [];
  for (let day = today; day >= first; day -= DAY_MS) refs.push(root.collection('daily').doc(`${day}_${uid}`));
  if (self) refs.push(root.collection('total').doc(uid));
  const docs = await tx.getAll(...refs);
  const result = {all: self ? docs.pop().data() ?? {} : {}, daily: docs[0].data() ?? {}, weekly: {}, monthly: {}, seasonal: {}};
  if (self) dailyRecords(result.daily, result.daily);
  for (const doc of docs) {
    if (!doc.exists) continue;
    const data = doc.data();
    if (!self) {
      result.seasonal.earned = count(result.seasonal.earned) + count(data.earned);
      continue;
    }
    dailyRecords(result.all, data);
    const keys = Object.keys(data).filter(key => metrics.has(key));
    for (const period of ['weekly', 'monthly', 'seasonal']) {
      if (data.at < windows[period].start) continue;
      const row = result[period];
      dailyRecords(row, data);
      for (const key of keys) row[key] = (row[key] ?? 0) + count(data[key]);
    }
  }
  return result;
}

function increment(totals, additions) {
  for (const [field, amount] of Object.entries(additions)) {
    for (const row of Object.values(totals)) row[field] = count(row[field]) + amount;
  }
}

function report(totals, xp) {
  const result = {};
  for (const period of periods) {
    const data = totals[period];
    const row = {};
    for (const key of fields) row[key === 'earned' ? 'xp' : key] = count(data[key]);
    result[period] = row;
  }
  result.all.xp = xp;
  return result;
}

function progress(item, account, totals, xp) {
  if (item.group !== 'rank' && account.unlocks?.[item.name]?.key === item.key) return item.target;
  const value = item.metric === 'xp' ? xp : totals[item.period][item.metric];
  return Math.min(item.target, count(value));
}

function unlock(definitions, account, totals, xp, now) {
  const tiers = definitions.filter(item => item.group === 'rank');
  let changed = recordRanks(account, tiers, xp, count(totals.seasonal.earned), now), achievements = 0;
  for (const item of definitions) {
    if (item.group === 'rank' || account.unlocks?.[item.name]?.key === item.key || progress(item, account, totals, xp) < item.target) continue;
    account.unlocks ??= {};
    account.unlocks[item.name] = {at: now, key: item.key};
    if (item.group === 'achievement') {
      achievements++;
      account.fresh ??= [];
      if (!account.fresh.includes(item.id)) account.fresh.push(item.id);
    }
    changed = true;
  }
  return {changed, achievements};
}

function view({uid, now, windows, definitions, user, self, permits, account, totals, shop, receipts, page, config, input}) {
  const xp = count(user.xp);
  const level = calculateLevel(xp);
  const ladder = rankState(self ? account : {}, totals, xp, now, config);
  if (input.rankVersion !== 2) {
    ladder.rank = Math.min(ladder.rank, maxLegacyRank);
    ladder.seasonRank = Math.min(ladder.seasonRank, maxLegacyRank);
    ladder.history = ladder.history.filter(row => row.rank <= maxLegacyRank);
    ladder.seasonHistory = ladder.seasonHistory.filter(row => row.rank <= maxLegacyRank);
    ladder.thresholds = ladder.thresholds.slice(0, maxLegacyRank + 1);
  }
  const createdAt = asMillis(user.createdAt) ?? 0;
  const achievements = [], ranks = [], missions = [];
  const selected = new Set(account.pinned);
  let recommended = '', closest = -1;
  for (const item of definitions) {
    if (item.group === 'rank' && item.rank >= ladder.thresholds.length) continue;
    const {group, name, metric, xp: bonus, badge, ...visible} = item;
    const record = account.unlocks?.[name];
    const unlocked = record?.key === item.key && (group !== 'rank' || xp >= item.target);
    if (!self && group !== 'rank' && (group !== 'achievement' || !selected.has(item.id) || !unlocked ||
        privacyKeys[item.id] && !permits(privacyKeys[item.id]) || item.id === 'music' && !permits('wishlistPrivacy'))) continue;
    const value = unlocked ? item.target : progress(item, account, totals, xp);
    const completed = value >= item.target;
    const past = receipts.get(item.key);
    const offer = past ?? shop?.quote(item);
    const reward = offer?.reward ?? {xp: bonus, badge, orbs: 0, cosmetic: '', slot: ''};
    const claimed = Boolean(past);
    const claimable = self && completed && !claimed && (!reward.xp || count(totals.daily.earned) + reward.xp <= ladder.dailyXpLimit);
    const unlockedAt = unlocked && (self || group !== 'rank') ? record.at : 0;
    Object.assign(visible, {key: offer?.key ?? item.key, progress: value, unlockedAt,
      completed, claimed, claimable, reward});
    if (group === 'rank') ranks.push(visible);
    else if (group === 'mission') missions.push(visible);
    else {
      if (item.hidden && !completed) Object.assign(visible, {title: 'Hidden achievement', titleId: 'Pencapaian tersembunyi',
        description: 'Complete a secret mission to reveal it.', descriptionId: 'Selesaikan misi rahasia untuk mengungkapnya.'});
      if (self && !completed && !item.hidden && value / item.target > closest) {
        recommended = item.id;
        closest = value / item.target;
      }
      achievements.push(visible);
    }
  }
  const pinned = [...selected].filter(id => achievements.some(item => item.id === id && item.completed));
  const badges = (account.badges ?? []).filter(id => self || pinned.includes(id) ||
    pinned.includes('seasonal') && id === `seasonal_${windows.seasonal.start}`);
  return {uid, now, resetAt: windows.daily.end, createdAt, memberDays: createdAt ? Math.max(0, Math.floor((now - createdAt) / DAY_MS)) : 0,
    xp, level, levelStartXp: level * level * 100, nextLevelXp: (level + 1) ** 2 * 100, ...ladder,
    seasonId: `nova-${windows.seasonal.start}`, seasonStart: windows.seasonal.start, seasonEnd: windows.seasonal.end,
    privacy: self ? account.privacy ?? 'everyone' : '',
    streak: self ? count(account.streak) : 0, balance: shop?.wallet.state.balance ?? 0, badges, pinned,
    achievements, missions, ranks, recommended, ...page,
    fresh: self ? (account.fresh ?? []).filter(id => achievements.some(a => a.id === id && a.completed)) : [],
    report: self ? report(totals, xp) : {}};
}

async function history(tx, root, cursor, fresh) {
  let query = root.collection('claims').orderBy('at', 'desc').orderBy('__name__', 'desc');
  if (cursor !== undefined) {
    valid(exact(cursor, ['at', 'key']) && integer(cursor.at, 1, Number.MAX_SAFE_INTEGER) &&
      typeof cursor.key === 'string' && /^[a-z0-9_]{1,100}$/.test(cursor.key));
    query = query.startAfter(cursor.at, cursor.key.replace(/_v\d+$/, ''));
  }
  const claims = (await tx.get(query.limit(pageSize + 1))).docs.map(doc => doc.data());
  if (fresh) {
    claims.push(fresh);
    claims.sort((a, b) => b.at - a.at || (a.key < b.key ? 1 : -1));
  }
  return {claims: claims.slice(0, pageSize), claimsMore: claims.length > pageSize};
}

module.exports = {count, totals, increment, progress, unlock, view, history};
