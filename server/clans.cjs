'use strict';

const {createRequire} = require('node:module');
const {resolve} = require('node:path');
const functions = createRequire(resolve(__dirname, '../functions/package.json'));
const {db} = functions('./lib/src/core/firebase.js');
const {FieldValue} = functions('firebase-admin/firestore');
const {sha256} = functions('./lib/src/core/hash.js');
const {worldIdentity, calendarAt, seasonDays} = functions('./lib/src/world/worldLogic.js');
const {addActivity, canChat, member} = functions('./lib/src/nchat/policy.js');
const {send} = functions('./lib/src/nchat/messages.js');
const {guildLevel, guildMission, hallTier} = functions('./lib/src/nchat/guild.js');
const {recordProgress} = functions('./lib/src/quests/progress.js');
const {ClanPolicy} = require('../tools/clan_api.gs');
const {foundClan} = require('./progression-activity.cjs');
const {standingBlocks} = functions('./lib/src/nchat/standing.js');

const days = seasonDays(process.env.NOVA_SEASON_DAYS);
const clans = db.collection('clans');
const chats = db.collection('chats');
const users = db.collection('users');
const seasons = db.collection('world_seasons');
const config = db.doc('app_config/clans');
const rank = ['Recruit', 'Member', 'Architect', 'Officer', 'Vice Leader', 'Leader'];
const roleNames = {leader: 'Leader', viceLeader: 'Vice Leader', officer: 'Officer', member: 'Member'};
const socialRole = {Leader: 'leader', 'Vice Leader': 'viceLeader', Officer: 'officer', Architect: 'member', Member: 'member', Recruit: 'member'};
const stale = 'Keanggotaan clan berubah. Data dimuat ulang, coba lagi.';
const unavailable = 'Clan ini terhubung ke server Nova World lain.';
const num = (n, fallback = 0) => Number.isSafeInteger(n) && n >= 0 ? n : fallback;
const valid = id => typeof id === 'string' && /^[\w.:-]{1,128}$/.test(id) && !['.', '..', 'constructor', 'prototype', '__proto__'].includes(id);
const profileRole = data => data.role === 'member' && ['Architect', 'Recruit'].includes(data.worldRole)
  ? data.worldRole : roleNames[data.role];
const fields = role => ({role: socialRole[role], worldRole: ['Architect', 'Recruit'].includes(role) ? role : ''});
const cap = (cfg, xp) => Math.min(num(cfg.maxCapacity, 100), num(cfg.baseCapacity, 20) +
  num(cfg.capacityPerLevel, 5) * (guildLevel(xp, cfg.levelXpUnit) - 1));

class ClanConflict extends Error {}
function requireClan(ok, message = stale) {
  if (!ok) throw new ClanConflict(message);
}

function charter(draft) {
  try {
    const name = ClanPolicy.cleanName(draft.name);
    const tag = ClanPolicy.cleanTag(draft.tag);
    return {name: name.name, nameKey: name.key, tag: tag.tag, tagKey: tag.key,
      description: ClanPolicy.cleanDescription(draft.description), motto: ClanPolicy.cleanMotto(draft.motto),
      emblem: ClanPolicy.cleanEmblem(draft.emblem)};
  } catch (error) {
    if (!(error instanceof RangeError)) throw error;
    throw new ClanConflict('Nama, tag, moto, atau deskripsi tidak diizinkan. Perbarui piagam clan.');
  }
}

// A role change, removal/rejoin (even in the same rank), transfer or closure
// invalidates a pending game command. Concurrent XP, cosmetics and chat do not.
function stamp(clan, roster) {
  return sha256(JSON.stringify([clan.chatId, clan.leaderUid, clan.privacy,
    [...roster].map(([id, m]) => [id, m.role, m.joinedAt?.toMillis?.() ?? (+m.joinedAt || 0)]).sort()]));
}

function summary(clan, roster, cfg, current) {
  const xp = {};
  for (const [id, m] of roster) xp[id] = m.xp;
  return {stamp: stamp(clan, roster), xp, totalXp: num(clan.totalXp), clanLevel: guildLevel(num(clan.totalXp), cfg.levelXpUnit),
    reputation: num(clan.reputation),
    achievements: clan.achievements ?? [], capacity: cap(cfg, num(clan.totalXp)),
    seasonId: current, seasonXp: clan.seasonId === current ? num(clan.seasonXp) : 0};
}

function checkRoom(clan, room) {
  return room?.clanId === clan.id && !room.deletedAt && room.kind === 'group' && Array.isArray(room.participants);
}

async function readClan(tx, id) {
  const ref = clans.doc(id);
  const stateRef = ref.collection('world').doc('state');
  const [doc, state] = await tx.getAll(ref, stateRef);
  if (!doc.exists || !valid(doc.get('chatId'))) return null;
  const clan = {...doc.data(), id};
  const chat = chats.doc(clan.chatId);
  const [conversation, members] = await Promise.all([tx.get(chat), tx.get(ref.collection('members'))]);
  const room = conversation.data();
  if (!checkRoom(clan, room)) return null;
  const roster = new Map();
  for (const row of members.docs) {
    const data = row.data();
    const role = profileRole(data);
    if (!role || (data.uid && data.uid !== row.id) || (role === 'Leader') !== (row.id === clan.leaderUid)) return null;
    roster.set(worldIdentity(row.id).id, {uid: row.id, role, xp: num(data.xp), joinedAt: data.joinedAt});
  }
  if (!clan.leaderUid || !roster.has(worldIdentity(clan.leaderUid).id)) return null;
  return {clan, ref, chat, room, roster, stateRef, state: state.data()};
}

function membershipMismatch(clan, room, roster) {
  if (room.ownerId !== clan.leaderUid || room.participants.length !== roster.size || room.subscriberCount !== roster.size) return true;
  const participants = new Set(room.participants), admins = new Set(room.admins);
  for (const {uid, role} of roster.values()) {
    if (!participants.has(uid)) return true;
    if (role === 'Vice Leader' || role === 'Officer') {
      if (!admins.delete(uid)) return true;
    }
    if ((room.roleNames?.[uid] ?? '') !== (socialRole[role] === 'member' ? '' : role)) return true;
  }
  return admins.size > 0;
}

function roomFields(clan, room, roster) {
  const participants = [], admins = [], labels = {}, unread = {};
  for (const {uid, role} of roster.values()) {
    participants.push(uid);
    if (role === 'Officer' || role === 'Vice Leader') admins.push(uid);
    if (socialRole[role] !== 'member') labels[uid] = role;
    unread[uid] = num(room.unread?.[uid]);
  }
  const result = {participants, subscriberCount: participants.length, ownerId: clan.leaderUid,
    admins, roleNames: labels, unread};
  for (const key of ['moderators', 'mutedMembers']) {
    if (Array.isArray(room[key])) result[key] = room[key].filter(uid => participants.includes(uid));
  }
  for (const key of ['memberRoles', 'typing', 'lastRead', 'lastDelivered', 'clearedAt']) {
    if (room[key]) result[key] = Object.fromEntries(Object.entries(room[key]).filter(([uid]) => participants.includes(uid)));
  }
  return result;
}

function messagesFor(messages, room, uid) {
  const cleared = room.clearedAt?.[uid]?.toMillis?.() ?? 0;
  const visible = [];
  for (const doc of messages.docs) {
    const row = doc.data();
    const time = row.createdAt?.toMillis?.();
    if (!time || time <= cleared || row.type !== 'text' || row.deleted || row.hiddenFor?.includes(uid) ||
        typeof row.text !== 'string' || !row.text || typeof row.senderId !== 'string') continue;
    visible.push({channel: 'clan', at: Math.floor(time / 1000), name: worldIdentity(row.senderId).name,
      text: Array.from(row.text).slice(0, 500).join('')});
  }
  return visible.reverse();
}

function clanBridge(root) {
  const instance = root.id;
  const identities = root.collection('identities');
  const active = new Map();
  const currentSeason = now => calendarAt(now, days, false).seasonId;
  const bound = ({clan, state}) => clan.worldId === `clan:${clan.id}` && state?.instance === instance;

  // The reverse identity is private to the adapter, never in a game packet or
  // client snapshot. Signatures of offline founders survive a process restart.
  async function login(uid, expires) {
    const id = worldIdentity(uid).id;
    const ref = identities.doc(id);
    await db.runTransaction(async tx => {
      const doc = await tx.get(ref);
      if (!doc.exists) tx.create(ref, {uid});
      else requireClan(doc.get('uid') === uid);
    });
    active.set(id, {uid, expires});
  }

  function account(id) {
    const auth = active.get(id);
    requireClan(auth && auth.expires * 1000 > Date.now(), 'Sesi berakhir. Masuk kembali ke Nova.');
    return auth.uid;
  }

  async function sync(ids, invited) {
    const now = Date.now();
    for (const [id, token] of active) if (token.expires * 1000 <= now) active.delete(id);
    const viewers = ids.filter(id => active.has(id)).map(id => [id, active.get(id).uid]);
    if (!viewers.length) return {profiles: {}, groups: {}};
    return db.runTransaction(async tx => {
      const profiles = {}, groups = {}, requests = new Map();
      const docs = await tx.getAll(...viewers.map(([, uid]) => users.doc(uid)));
      for (const [i, doc] of docs.entries()) {
        const [id] = viewers[i];
        const user = doc.data();
        const eligible = canChat(user) && !standingBlocks(user, 'spaces') && !standingBlocks(user, 'community');
        const status = profiles[id] = {eligible, id: ''};
        if (!user?.clanId) continue;
        status.blocked = 'Keanggotaan tidak cocok. Periksa clan di NChat.';
        if (!eligible || !valid(user.clanId)) continue;
        if (!requests.has(user.clanId)) requests.set(user.clanId, []);
        requests.get(user.clanId).push(id);
      }
      // An outstanding game invitation may be accepted while the inviting
      // guild is offline. Rehydrate only the private server-side roster.
      for (const id of invited) if (valid(id) && !requests.has(id)) requests.set(id, []);
      if (!requests.size) return {profiles, groups};
      const cfg = (await tx.get(config)).data() ?? {};
      const season = currentSeason(Date.now());
      await Promise.all([...requests].map(async ([id, members]) => {
        const data = await readClan(tx, id);
        if (!data) return;
        const {clan, state, room, chat, roster} = data;
        if ((state || clan.worldId) && !bound(data)) {
          for (const viewer of members) profiles[viewer].blocked = unavailable;
          return;
        }
        const allowed = members.filter(viewer => roster.get(viewer)?.uid === active.get(viewer)?.uid);
        if (!allowed.length && (!bound(data) || members.length)) return;
        const repair = membershipMismatch(clan, room, roster) || clan.memberCount !== roster.size;
        if (repair) {
          const profilesToRepair = await tx.getAll(...[...roster.values()].map(m => users.doc(m.uid)));
          if (profilesToRepair.some(doc => doc.get('clanId') !== id)) return;
        }
        if (allowed.length) {
          const messages = await tx.get(chat.collection('messages').orderBy('createdAt', 'desc').limit(20));
          for (const viewer of allowed) {
            const uid = roster.get(viewer).uid;
            profiles[viewer] = {eligible: true, id, messages: member(room, uid) ? messagesFor(messages, room, uid) : []};
          }
        }
        const names = {}, roles = {};
        for (const [wid, m] of roster) {
          names[wid] = worldIdentity(m.uid).name;
          roles[wid] = m.role;
        }
        groups[id] = {...summary(clan, roster, cfg, season), id, names, members: roles,
          leader: worldIdentity(clan.leaderUid).id, name: clan.name, tag: clan.tag ?? '', motto: clan.motto ?? '',
          description: clan.description ?? '', emblem: clan.emblem || 'sun', privacy: clan.privacy || 'private',
          repair,
          linked: !!state, revision: state?.revision ?? 0};
      }));
      return {profiles, groups};
    });
  }

  async function message({id, actor, text, key}) {
    const uid = account(actor);
    requireClan(valid(id) && typeof text === 'string' && text.trim() && Array.from(text).length <= 180 &&
      !/[\r\n]/.test(text) && /^[a-f0-9]{32}$/.test(key));
    return db.runTransaction(async tx => {
      const ref = clans.doc(id);
      const [doc, state, profile, membership] = await tx.getAll(ref, ref.collection('world').doc('state'),
        users.doc(uid), ref.collection('members').doc(uid));
      const clan = {...doc.data(), id};
      requireClan(doc.exists && valid(clan.chatId) && bound({clan, state: state.data()}) &&
        membership.exists && profile.get('clanId') === id && canChat(profile.data()));
      const chat = chats.doc(clan.chatId);
      const room = (await tx.get(chat)).data();
      requireClan(checkRoom(clan, room) && member(room, uid) && !room.mutedMembers?.includes(uid), 'Kamu tidak dapat mengirim pesan di clan ini.');
      return send(tx, uid, chat, room, {clientMessageId: `world_${key}`, message: {type: 'text', text}});
    });
  }

  async function createClan(tx, draft, now) {
    const identity = charter(draft);
    const ref = clans.doc(draft.id);
    const chat = chats.doc();
    const nameRef = db.collection('clan_names').doc(identity.nameKey);
    const tagRef = db.collection('clan_tags').doc(identity.tagKey);
    const [existing, name, tag] = await tx.getAll(ref, nameRef, tagRef);
    requireClan(!existing.exists && !name.exists && !tag.exists, 'Nama atau tag sudah digunakan. Perbarui piagam clan.');
    const clan = {id: ref.id, ...identity, chatId: chat.id, createdAt: now, privacy: 'invite', autoAccept: false,
      iconUrl: '', bannerUrl: '', totalXp: 0, reputation: 0};
    const room = {kind: 'group', clanId: ref.id, name: clan.name, description: clan.description, visibility: 'private',
      avatar: '', publicSlug: '', privateToken: '', lastMessage: '', lastSenderId: '', lastMessageAt: now,
      pinnedMessageIds: [], createdAt: now};
    return {clan, ref, chat, room, roster: new Map(), stateRef: ref.collection('world').doc('state'), nameRef, tagRef};
  }

  async function prepare(tx, update, cfg, now, revision, season) {
    const {id, create, actions, actors, xp} = update;
    requireClan(valid(id));
    const data = create ? await createClan(tx, update, now) : await readClan(tx, id);
    requireClan(data);
    const {clan, ref, chat, room, roster, state, stateRef} = data;
    if (!create) {
      requireClan(bound(data) || (!clan.worldId && !state && update.attach), unavailable);
      requireClan((state?.revision ?? 0) === update.revision && stamp(clan, roster) === update.stamp);
    }
    const outdated = clan.memberCount !== roster.size;
    const repair = !create && membershipMismatch(clan, room, roster);
    const previous = new Map(roster);
    const incoming = new Set(create ? Object.keys(create) : []);
    for (const action of actions) if (action.op === 'clan.answer') incoming.add(action.actor);
    const applicants = new Map();
    if (incoming.size) {
      const links = await tx.getAll(...[...incoming].map(wid => identities.doc(wid)));
      for (const doc of links) {
        const uid = doc.get('uid');
        requireClan(uid && worldIdentity(uid).id === doc.id && !previous.has(doc.id));
        applicants.set(doc.id, uid);
      }
    }
    const involved = new Set([...actors, ...incoming, ...Object.keys(xp)]);
    for (const {target} of actions) if (target) involved.add(target);
    if (repair) for (const wid of roster.keys()) involved.add(wid);
    const ids = [...involved].map(wid => previous.get(wid)?.uid ?? applicants.get(wid));
    requireClan(ids.length && ids.every(Boolean));
    const profiles = await tx.getAll(...ids.map(uid => users.doc(uid)));
    for (const doc of profiles) {
      const wid = worldIdentity(doc.id).id;
      const joining = incoming.has(wid);
      requireClan(joining ? !doc.get('clanId') : doc.get('clanId') === id);
      if (joining || actors.includes(wid) || Object.hasOwn(xp, wid)) {
        const profile = doc.data();
        requireClan(canChat(profile) && !standingBlocks(profile, create ? 'createSpaces' : 'spaces') &&
          !standingBlocks(profile, 'community'), 'Semua pendiri dan anggota aktif memerlukan akun NChat.');
      }
    }
    if (create) {
      requireClan(id.startsWith(`nova-${instance}-`) && incoming.size >= 3 && incoming.size <= 24);
      for (const [wid, uid] of applicants) {
        const role = create[wid];
        requireClan(role === 'Member' || role === 'Leader');
        if (role === 'Leader') {
          requireClan(!clan.leaderUid);
          clan.leaderUid = clan.createdBy = uid;
          const cooldown = await tx.get(db.collection('clan_cooldowns').doc(uid));
          requireClan(!(cooldown.get('createUnlockAt')?.toMillis() > +now), 'Tunggu masa jeda pendirian clan berakhir.');
        }
        roster.set(wid, {uid, role, joinedAt: now, xp: 0});
      }
      requireClan(clan.leaderUid && roster.size <= cap(cfg, 0), 'Kapasitas clan tidak cukup untuk semua pendiri.');
    }
    const bans = [], events = [];
    for (const {op, actor, target, role} of actions) {
      const source = roster.get(actor), other = roster.get(target);
      if (op === 'clan.answer') {
        const uid = applicants.get(actor);
        requireClan(uid && !source && other && rank.indexOf(other.role) >= 3 && clan.privacy !== 'closed' && !bans.some(ban => ban.uid === uid));
        const ban = await tx.get(ref.collection('bans').doc(uid));
        requireClan(!(ban.get('until')?.toMillis() > +now), 'Masa jeda setelah dikeluarkan belum berakhir.');
        requireClan(roster.size < cap(cfg, num(clan.totalXp)), 'Clan sudah penuh.');
        roster.set(actor, {uid, role: 'Recruit', xp: 0, joinedAt: now});
        events.push([uid, op, '']);
        continue;
      }
      requireClan(source);
      events.push([source.uid, op, other?.uid ?? '', role ?? '']);
      if (op === 'clan.leave') {
        requireClan(source.role !== 'Leader');
        roster.delete(actor);
        continue;
      }
      const authority = rank.indexOf(source.role);
      requireClan(other && authority >= 3 && authority > rank.indexOf(other.role));
      if (op === 'clan.kick') {
        roster.delete(target);
        bans.push({uid: other.uid, by: source.uid, createdAt: now, until: new Date(+now + num(cfg.kickCooldownHours, 24) * 3600000)});
      } else if (op === 'clan.transfer') {
        requireClan(source.role === 'Leader');
        roster.set(actor, {...source, role: 'Vice Leader'});
        roster.set(target, {...other, role: 'Leader'});
        clan.leaderUid = other.uid;
      } else {
        requireClan(op === 'clan.role' && rank.includes(role) && rank.indexOf(role) < authority);
        roster.set(target, {...other, role});
      }
    }
    let gain = 0;
    for (const [wid, points] of Object.entries(xp)) {
      requireClan((roster.has(wid) || previous.has(wid)) && num(points) === points);
      gain += points;
      if (roster.has(wid)) roster.get(wid).xp += points;
    }
    const hallRef = ref.collection('guild').doc('hall');
    const mission = gain ? guildMission((await tx.get(hallRef)).data() ?? {}, gain, +now) : null;
    const reputation = num(clan.reputation) + num(update.rep) + (mission?.bonus ?? 0);
    const level = hallTier(reputation);
    const achievements = new Set([...(clan.achievements ?? []), ...update.achievements]);
    if (guildLevel(num(clan.totalXp) + gain, cfg.levelXpUnit) >= 5) achievements.add('clan_level_5');
    const stats = {worldId: `clan:${id}`, emblem: clan.emblem || 'sun', leaderUid: clan.leaderUid,
      memberCount: roster.size, totalXp: num(clan.totalXp) + gain, reputation, achievements: [...achievements],
      seasonId: season, seasonXp: (clan.seasonId === season ? num(clan.seasonXp) : 0) + gain};
    const scoreChanged = gain || create || clan.seasonId !== season || !state || state.name !== clan.name;
    const changed = scoreChanged || update.rep || actions.length || achievements.size !== (clan.achievements?.length ?? 0);
    Object.assign(clan, stats);
    const result = {...summary(clan, roster, cfg, season), revision};
    return {id, result, write: () => {
      if (create) {
        tx.create(data.nameRef, {clanId: id, name: clan.name});
        tx.create(data.tagRef, {clanId: id, tag: clan.tag});
        tx.create(ref, clan);
        foundClan(tx, db, clan.createdBy, +now);
        tx.create(chat, {...room, ...roomFields(clan, room, roster)});
        addActivity(tx, chat.id, clan.createdBy, 'guild.found');
      } else {
        if (changed || outdated) tx.update(ref, stats);
        if (repair || actions.length) tx.update(chat, roomFields(clan, room, roster));
      }
      for (const [wid, before] of previous) {
        if (roster.has(wid)) continue;
        tx.delete(ref.collection('members').doc(before.uid));
        tx.update(users.doc(before.uid), {clanId: '', clanTag: '', clanRole: ''});
      }
      for (const [wid, m] of roster) {
        const before = previous.get(wid);
        const memberRef = ref.collection('members').doc(m.uid);
        if (!before) {
          tx.create(memberRef, {uid: m.uid, ...fields(m.role), joinedAt: now, xp: m.xp, supplies: m.xp});
          tx.delete(ref.collection('requests').doc(m.uid));
        } else if (before.role !== m.role || xp[wid]) {
          tx.update(memberRef, {...fields(m.role), xp: m.xp, ...(xp[wid] ? {supplies: FieldValue.increment(xp[wid])} : {})});
        }
        if (!before || before.role !== m.role) {
          tx.update(users.doc(m.uid), {clanId: id, clanTag: clan.tag ?? '', clanRole: socialRole[m.role]});
        }
      }
      for (const ban of bans) tx.set(ref.collection('bans').doc(ban.uid), ban);
      for (const event of events) addActivity(tx, chat.id, ...event);
      if (mission) {
        tx.set(hallRef, mission.patch, {merge: true});
        let victories = Number('dailyWins' in mission.patch) + Number('weeklyWins' in mission.patch);
        for (const [wid, amount] of Object.entries(xp)) {
          if (!amount) continue;
          const {uid} = roster.get(wid) ?? previous.get(wid);
          recordProgress(tx, uid, 'clan', +now, {amount, clan: id, victories});
          victories = 0;
        }
      }
      tx.set(stateRef, {...update.state, instance, revision, level, name: clan.name});
      if (scoreChanged) tx.set(seasons.doc(season).collection('clans').doc(id), {name: clan.name, tag: clan.tag ?? '', score: stats.seasonXp});
    }};
  }

  async function project(tx, changes, revision) {
    if (!changes.length) return {};
    const now = new Date();
    const season = currentSeason(+now);
    const activeRef = seasons.doc('active');
    const [cfg, calendar] = await tx.getAll(config, activeRef);
    const enrolling = new Set();
    const affected = new Set();
    for (const change of changes) {
      requireClan(!affected.has(change.id));
      affected.add(change.id);
      const joining = Object.keys(change.create ?? {});
      for (const action of change.actions) if (action.op === 'clan.answer') joining.push(action.actor);
      for (const id of joining) {
        requireClan(!enrolling.has(id));
        enrolling.add(id);
      }
    }
    const plans = await Promise.all(changes.map(update => prepare(tx, update, cfg.data() ?? {}, now, revision, season)));
    const ack = {};
    for (const plan of plans) {
      plan.write();
      ack[plan.id] = plan.result;
    }
    if (calendar.get('seasonId') !== season) tx.set(activeRef, {seasonId: season});
    return ack;
  }

  return {login, sync, project, message};
}

module.exports = {clanBridge, ClanConflict};
