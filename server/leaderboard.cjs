'use strict';

const {createRequire} = require('node:module');
const {createHash} = require('node:crypto');
const {resolve} = require('node:path');
const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
const {db} = sdk('./lib/src/core/firebase.js');
const {requireSignedIn, isAdminRole} = sdk('./lib/src/core/guards.js');
const {writeAudit} = sdk('./lib/src/core/audit.js');
const {accessPolicy} = sdk('./lib/src/nchat/privacy.js');
const {validateQuest} = sdk('./lib/src/quests/catalog.js');
const {asMillis, DAY_MS} = sdk('./lib/src/core/values.js');
const {calculateLevel} = sdk('./lib/src/watch/watchLogic.js');
const {guildLevel} = sdk('./lib/src/nchat/guild.js');
const {windowAt, periods} = sdk('./lib/src/quests/progress.js');
const {allow, canChat, integer, map, only, text, uidKey, valid} = require('./nova-access-common.cjs');
const {rankAt, rankThresholds, maxLegacyRank} = require('./badge-rank.cjs');

const weights = {
  user: {level: 100, xp: 1, achievements: 20, quests: 10, contribution: 3, world: 15, episodes: 0, seniority: 0},
  clan: {level: 100, xp: 1, contribution: 2, quests: 30, activity: 5},
  community: {active: 20, engagement: 1, events: 5, growth: 10, contribution: 2},
};
const pageSize = 30;
const number = v => integer(v, 0, 1000000000) ? v : 0;
const string = (v, limit = 120) => typeof v === 'string' && v.length <= limit ? v : '';
const photo = v => string(v, 2048).startsWith('data:') ? '' : string(v, 2048);
const country = data => string(data?.countryCode || data?.country, 64).trim().toUpperCase();
const users = db.collection('users');
const profileFields = ['displayName', 'nickname', 'username', 'role', 'anonymous', 'provider', 'standing', 'photoURL', 'avatar',
  'avatarUrl', 'avatarFrameId', 'frame', 'badge', 'badges', 'clanTag', 'clanId', 'xp', 'createdAt', 'episodesWatched',
  'verified', 'status', 'countryCode', 'country', 'deletedAt'];

function aggregate(kind, docs) {
  const rows = new Map();
  for (const doc of docs) {
    const data = doc.data();
    const {entity, actor} = data;
    if (!rows.has(entity)) rows.set(entity, {});
    const row = rows.get(entity);
    if (kind === 'community') {
      if (data.joined) (row.joins ??= new Set()).add(actor);
      if (data.engagement || data.events) (row.active ??= new Set()).add(actor);
    }
    for (const [key, value] of Object.entries(data)) {
      if (key !== 'at' && typeof value === 'number') row[key] = (row[key] ?? 0) + number(value);
    }
  }
  return rows;
}

// Cache only aggregate counters. Participant visibility, blocks, roster and
// privacy are evaluated again inside the request's read-only transaction.
const cache = new Map();
if (typeof db.onChange === 'function') {
  db.onChange(paths => {
    if (!cache.size) return;
    for (const path of paths) {
      if (path === '*') return cache.clear();
      if (!path.startsWith('nova_rank/') && !path.startsWith('world_seasons/')) continue;
      const prefix = path.startsWith('world_seasons/') ? 'clan:' : `${path.split('/')[1]}:`;
      for (const key of cache.keys()) if (key.startsWith(prefix)) cache.delete(key);
    }
  });
}
async function counters(tx, kind, start, end, now) {
  const key = `${kind}:${start}:${end}`;
  const saved = cache.get(key);
  if (saved && saved.until > now) return saved.rows;
  const root = db.collection('nova_rank').doc(kind);
  let query = !start && !end ? root.collection('total') : root.collection('daily');
  if (start) query = query.where('at', '>=', start);
  if (end) query = query.where('at', '<', end);
  const rows = aggregate(kind, (await tx.get(query)).docs);
  for (const [id, value] of cache) if (value.until <= now) cache.delete(id);
  cache.set(key, {rows, until: now + 15000});
  return rows;
}

function achievements(data, age) {
  const badges = new Set((Array.isArray(data.badges) ? data.badges : []).map(b => string(b).trim().toLowerCase()));
  return Number(age >= 30) + Number(age >= 365) + ['founding', 'early_supporter', 'beta_tester'].filter(k => badges.has(k)).length;
}

function metrics(kind, data, row, period, now, config, members) {
  const all = period === 'all';
  if (kind === 'user') {
    const createdAt = asMillis(data.createdAt);
    const age = createdAt ? Math.max(0, Math.floor((now - createdAt) / DAY_MS)) : 0;
    const xp = all ? number(data.xp) : number(row.earned);
    const level = calculateLevel(number(data.xp));
    return {xp, level: all ? level : level - calculateLevel(Math.max(0, number(data.xp) - xp)),
      achievements: number(row.achievements) + (all ? achievements(data, age) : 0), quests: number(row.completion),
      contribution: number(row.community) + number(row.event) * 2, world: number(row.world),
      episodes: all ? number(data.episodesWatched) : number(row.watch), seniority: all ? age : 0};
  }
  if (kind === 'clan') {
    const xp = all ? number(data.totalXp) : period === 'seasonal' && data.seasonId === `nova-${windowAt(period, now).start}` ?
      Math.max(number(data.seasonXp), number(row.earned)) : number(row.earned);
    const level = guildLevel(number(data.totalXp), config.levelXpUnit);
    return {xp, level: all ? level : level - guildLevel(Math.max(0, number(data.totalXp) - xp), config.levelXpUnit),
      quests: all ? number(data.wins) : number(row.victories), contribution: xp + number(row.donations), activity: number(row.actions)};
  }
  const active = members.filter(uid => row.active?.has(uid)).length;
  const growth = all ? Math.max(0, members.length - 1) : members.filter(uid => row.joins?.has(uid)).length;
  const engagement = number(row.engagement);
  const events = number(row.events);
  return {active, growth, engagement, events, contribution: engagement + 2 * events};
}

function rank(items, field) {
  const ordered = items.filter(item => item[field] > 0);
  ordered.sort((a, b) => b[field] - a[field] || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
  return ordered;
}

function score(values, metric, factors) {
  if (metric !== 'score') return values[metric];
  return Object.entries(factors).reduce((sum, [key, weight]) => sum + weight * values[key], 0);
}

async function roster(tx, uid, scope) {
  const ids = new Set([uid]);
  if (scope === 'friends') {
    const links = await tx.get(users.doc(uid).collection('friends').where('status', '==', 'accepted').select());
    for (const friend of links.docs) {
      if (!uidKey(friend.id)) continue;
      const [reverse, mine, theirs] = await tx.getAll(users.doc(friend.id).collection('friends').doc(uid),
        users.doc(uid).collection('blocks').doc(friend.id), users.doc(friend.id).collection('blocks').doc(uid));
      if (!mine.exists && !theirs.exists && reverse.get('status') === 'accepted') ids.add(friend.id);
    }
  }
  return ids;
}

async function participants(tx, kind, scope, ids) {
  if (kind === 'user') {
    if (scope === 'friends') {
      const result = [];
      const people = Array.from(ids);
      for (let i = 0; i < people.length; i += 100) {
        const refs = people.slice(i, i + 100).map(id => users.doc(id));
        result.push(...await tx.getAll(...refs, {fieldMask: profileFields}));
      }
      return result;
    }
    return (await tx.get(users.select(...profileFields))).docs;
  }
  if (kind === 'clan') return (await tx.get(db.collection('clans').select('name', 'tag', 'iconUrl', 'leaderUid', 'totalXp',
    'seasonId', 'seasonXp', 'countryCode', 'createdAt', 'deletedAt'))).docs;
  return (await tx.get(db.collection('chats').where('kind', '==', 'community').where('visibility', '==', 'public')
    .select('name', 'title', 'avatar', 'ownerId', 'participants', 'countryCode', 'publicSlug', 'createdAt', 'deletedAt', 'clanId'))).docs;
}

function preview(config, kind, period) {
  const prizes = config.rewards?.[kind]?.[period];
  if (!Array.isArray(prizes)) return [];
  return prizes.slice(0, 10).filter(p => map(p) && integer(p.rank, 1, 10000) && string(p.title))
    .map(p => ({rank: p.rank, title: p.title, titleId: string(p.titleId)}));
}

async function leaderboard(tx, uid, input) {
  const {kind, metric, period, scope, query = '', offset = 0} = input;
  valid(only(input, ['owner', 'kind', 'metric', 'period', 'scope', 'query', 'offset', 'rankVersion']) &&
    (input.rankVersion === undefined || input.rankVersion === 2) &&
    typeof kind === 'string' && Object.hasOwn(weights, kind) && periods.includes(period) &&
    ['global', 'regional', 'friends'].includes(scope) && text(query, 80) && integer(offset, 0, 100000000) &&
    typeof metric === 'string' && (metric === 'score' || Object.hasOwn(weights[kind], metric)) &&
    (metric !== 'seniority' || period === 'all'));
  const now = Date.now();
  const {start, end} = windowAt(period, now);
  const prior = start ? windowAt(period, start - 1) : {start: 0, end: windowAt('daily', now).start};
  const cutoff = start || prior.end;
  const [viewer, options, clans, badges] = await tx.getAll(users.doc(uid), db.doc('app_config/leaderboard'),
    db.doc('app_config/clans'), db.doc('app_config/nova_badges'));
  const thresholds = rankThresholds(badges.data());
  const maxRank = input.rankVersion === 2 ? thresholds.length - 1 : maxLegacyRank;
  allow(canChat(viewer.data()));
  const region = country(viewer.data());
  const config = options.data() ?? {};
  const factors = {...weights[kind]};
  for (const key of Object.keys(factors)) {
    const value = config.weights?.[kind]?.[key];
    if (integer(value, 0, 1000)) factors[key] = value;
  }
  const ids = await roster(tx, uid, scope);
  const current = await counters(tx, kind, start, end, now);
  const previous = start || kind === 'community' ? await counters(tx, kind, prior.start, prior.end, now) : null;
  const today = !start ? await counters(tx, kind, prior.end, prior.end + DAY_MS, now) : null;
  if (kind === 'clan' && period === 'seasonal') {
    for (const [at, rows] of [[start, current], [prior.start, previous]]) {
      const snapshot = await tx.get(db.collection(`world_seasons/nova-${at}/clans`).select('score'));
      for (const doc of snapshot.docs) {
        const earned = number(doc.get('score'));
        const row = rows.get(doc.id);
        if (earned > number(row?.earned)) rows.set(doc.id, {...row, earned});
      }
    }
  }
  const docs = await participants(tx, kind, scope, ids);
  const items = [];
  const requiredPrivacy = ['activityPrivacy', 'achievementPrivacy'];
  for (const [key, permission] of [['world', 'worldPrivacy'], ['episodes', 'watchingPrivacy']]) {
    if (kind === 'user' && (metric === key || (metric === 'score' && factors[key]))) requiredPrivacy.push(permission);
  }
  const levelConfig = clans.data() ?? {};
  for (const doc of docs) {
    const data = doc.data();
    const id = doc.id;
    if (!data || data.deletedAt || (kind === 'community' && data.clanId)) continue;
    const user = kind === 'user';
    if (user && (!uidKey(id) || !canChat(data) || id === 'orbs-verified-bot')) continue;
    const leader = kind === 'clan' ? data.leaderUid : data.ownerId;
    if (scope === 'regional') {
      const code = country(data) || (!user && uidKey(leader) ? country((await tx.get(users.doc(leader))).data()) : '');
      if (!region || region !== code) continue;
    }
    const members = Array.isArray(data.participants) ? data.participants : [];
    let mine = id === uid;
    let showAvatar = true;
    if (kind === 'community') {
      mine = members.includes(uid);
      if (scope === 'friends' && !members.some(member => ids.has(member))) continue;
    } else if (kind === 'clan') {
      const roster = doc.ref.collection('members');
      mine = viewer.get('clanId') === id && (await tx.get(roster.doc(uid))).exists;
      if (!mine && scope === 'friends' && !(await tx.get(roster.select())).docs.some(m => m.id !== uid && ids.has(m.id))) continue;
      if (period === 'all' && (metric === 'quests' || metric === 'score')) {
        const hall = await tx.get(doc.ref.collection('guild').doc('hall'));
        data.wins = number(hall.get('dailyWins')) + number(hall.get('weeklyWins'));
      }
    }
    const values = metrics(kind, data, current.get(id) ?? {}, period, now, levelConfig, members);
    const oldData = {createdAt: data.createdAt, badges: data.badges, seasonId: data.seasonId, seasonXp: data.seasonXp};
    const delta = (today ?? current).get(id) ?? {};
    if (user) {
      oldData.xp = Math.max(0, number(data.xp) - number(delta.earned));
      oldData.episodesWatched = Math.max(0, number(data.episodesWatched) - number(delta.watch));
    } else if (kind === 'clan') {
      oldData.totalXp = Math.max(0, number(data.totalXp) - number(delta.earned));
      oldData.wins = Math.max(0, number(data.wins) - number(delta.victories));
    }
    const previousTotals = previous?.get(id) ?? {};
    if (!previous) {
      for (const [key, value] of Object.entries(current.get(id) ?? {})) {
        previousTotals[key] = Math.max(0, value - number(delta[key]));
      }
    }
    const earlier = metrics(kind, oldData, previousTotals, period, cutoff - 1, levelConfig, members);
    if (today && kind === 'community') earlier.growth = Math.max(0, values.growth - (today.get(id)?.joins?.size ?? 0));
    const value = score(values, metric, factors);
    const previousValue = asMillis(data.createdAt) >= cutoff ? 0 : score(earlier, metric, factors);
    if (!value && !previousValue) continue;
    if (user && !mine) {
      const permits = await accessPolicy(tx, db, id, uid);
      if (!requiredPrivacy.every(permits)) continue;
      showAvatar = permits('avatarPrivacy');
    }
    const name = string(data.displayName || data.nickname || data.username || data.name || data.title) || id;
    const handle = string(data.username || data.tag || data.publicSlug);
    const tierXp = user && period !== 'seasonal' ? number(data.xp) : values.xp ?? values.contribution;
    items.push({id, name, handle, mine, showAvatar, rank: Math.min(rankAt(tierXp, thresholds), maxRank), value, prior: previousValue, data});
  }
  const old = new Map(rank(items, 'prior').map((row, index) => [row.id, index + 1]));
  const sorted = rank(items, 'value');
  const term = query.trim().replace(/^@/, '').toLowerCase();
  const page = [], shownAvatars = [];
  // Offsets alone cannot detect a removed or reordered row on an earlier page.
  // Hash only the viewer's public result, never hidden profile fields or counters.
  const revision = sorted.length > pageSize || offset ? createHash('sha256') : null;
  if (revision) revision.update(JSON.stringify([kind, period, scope, metric, term, start, factors]));
  let personal = null, matches = 0;
  for (const [index, row] of sorted.entries()) {
    const {id, name, handle, mine, value, data} = row;
    const position = index + 1;
    const movement = old.has(id) ? old.get(id) - position : null;
    const matched = !term || `${name} ${handle}`.toLowerCase().includes(term);
    const visible = matched && ++matches > offset && page.length < pageSize;
    if (!visible && !(mine && !personal) && !(matched && revision)) continue;
    const avatar = row.showAvatar ? photo(data.photoURL || data.avatarUrl || data.iconUrl || data.avatar) : '';
    const entry = {id, name, handle, mine, position, movement, value, avatar, rank: row.rank};
    if (kind === 'user') Object.assign(entry, {verified: data.verified === true || string(data.status).toLowerCase() === 'verified',
      avatarVisible: row.showAvatar, frame: row.showAvatar ? string(data.avatarFrameId ?? data.frame) : '', decoration: '',
      role: string(data.role), level: calculateLevel(number(data.xp)), clanTag: data.clanId ? string(data.clanTag) : '', badge: string(data.badge)});
    if (mine && !personal) personal = entry;
    if (kind === 'user' && row.showAvatar && (visible || entry === personal)) shownAvatars.push(entry);
    if (matched && revision) revision.update(JSON.stringify(entry));
    if (visible) page.push(entry);
  }
  if (shownAvatars.length) {
    const art = await tx.getAll(...shownAvatars.map(row => db.doc(`avatar_decorations/${row.id}`)), {fieldMask: ['id', 'validUntil']});
    for (const [i, doc] of art.entries()) {
      const id = string(doc.get('id'), 64);
      const expiry = doc.get('validUntil');
      if (id && id !== 'none' && (expiry == null || asMillis(expiry) > now)) shownAvatars[i].decoration = id;
    }
  }
  return {now, resetAt: end, region: scope === 'regional' ? region : '', personal, rows: page,
    revision: revision?.digest('hex') ?? '', weights: factors,
    next: offset + page.length < matches ? offset + page.length : null, rewards: preview(config, kind, period)};
}

function validateOptions(options) {
  valid(only(options, ['weights', 'rewards']));
  for (const field of ['weights', 'rewards']) {
    const groups = options[field] ?? {};
    valid(only(groups, Object.keys(weights)));
    for (const [kind, values] of Object.entries(groups)) {
      if (field === 'weights') {
        valid(only(values, Object.keys(weights[kind])) && Object.values(values).every(n => integer(n, 0, 1000)));
        continue;
      }
      valid(only(values, periods));
      for (const prizes of Object.values(values)) {
        valid(Array.isArray(prizes) && prizes.length <= 10 && prizes.every(p => only(p, ['rank', 'title', 'titleId']) &&
          integer(p.rank, 1, 10000) && text(p.title, 120) && p.title.trim() && text(p.titleId ?? '', 120)));
      }
    }
  }
}

async function configure(tx, uid, input) {
  const profile = (await tx.get(users.doc(uid))).data();
  allow(profile && profile.anonymous !== true && profile.standing !== 'suspended' &&
    isAdminRole(string(profile.role).trim().toLowerCase(), Array.isArray(profile.permissions) ?
      profile.permissions.map(v => string(v).toLowerCase()) : []));
  valid(only(input, ['owner', 'action', 'questId', 'config']) && map(input.config));
  const {questId, config} = input;
  const quest = questId !== undefined;
  if (quest) valid(validateQuest(questId, config));
  else validateOptions(config);
  const ref = quest ? db.collection('nchat_quests').doc(questId) : db.doc('app_config/leaderboard');
  tx.set(ref, config, {merge: !quest || config.enabled === false});
  writeAudit(tx, {category: 'entitlement', action: quest ? 'quest_configured' : 'leaderboard_configured', actorType: 'admin',
    actorUid: uid, subjectUid: null, refPath: ref.path, metadata: {fields: Object.keys(config)}});
  return {ok: true};
}

const novaLeaderboard = {async run(request) {
  const {uid} = requireSignedIn(request);
  allow(uidKey(uid) && request.data?.owner === uid);
  if (request.data.action === 'configure') return db.runTransaction(tx => configure(tx, uid, request.data));
  return db.runTransaction(tx => leaderboard(tx, uid, request.data), {readOnly: true});
}};

module.exports = {novaLeaderboard};
