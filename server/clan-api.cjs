'use strict';

const {randomInt} = require('node:crypto');
const {createRequire} = require('node:module');
const {resolve} = require('node:path');
const functions = createRequire(resolve(__dirname, '../functions/package.json'));
const {HttpsError, onCall} = functions('firebase-functions/v2/https');
const {FieldValue} = functions('firebase-admin/firestore');
const {db, REGION} = functions('./lib/src/core/firebase.js');
const {requireCaller} = functions('./lib/src/core/guards.js');
const {asBool, asMap, asMillis, asNonNegInt, asString, HOUR_MS} = functions('./lib/src/core/values.js');
const {staffRank, prepareRoomAction} = functions('./lib/src/nchat/moderation.js');
const {addActivity, canChat, guardRate, memberLimit, validId} = functions('./lib/src/nchat/policy.js');
const {guildLevel} = functions('./lib/src/nchat/guild.js');
const {validUrl} = functions('./lib/src/requests/policy.js');
const {mayAccess} = functions('./lib/src/nchat/privacy.js');
const {windowAt} = functions('./lib/src/quests/progress.js');
const {applyLedger, readWallet} = functions('./lib/src/orbs/ledger.js');
const {ClanPolicy} = require('../tools/clan_api.gs');
const {foundClan} = require('./progression-activity.cjs');
const {standingBlocks} = functions('./lib/src/nchat/standing.js');

const clans = db.collection('clans');
const chats = db.collection('chats');
const users = db.collection('users');
const names = db.collection('clan_names');
const tags = db.collection('clan_tags');
const invites = db.collection('clan_invites');
const cooldowns = db.collection('clan_cooldowns');
const seasons = db.collection('world_seasons');
const config = db.doc('app_config/clans');
const privacyTypes = ['public', 'invite', 'closed'];
const ranks = ['member', 'officer', 'viceLeader', 'leader'];
const labels = {leader: 'Leader', viceLeader: 'Vice Leader', officer: 'Officer'};
const emptyMembership = {clanId: '', clanTag: '', clanRole: ''};
const timestamp = () => FieldValue.serverTimestamp();
const number = (n, fallback) => Number.isSafeInteger(n) && n >= 0 ? n : fallback;
const deadline = hours => new Date(Date.now() + hours * HOUR_MS);
const membership = (clan, role) => ({clanId: clan.id, clanTag: clan.tag ?? '', clanRole: role});
const memberFields = (uid, role) => ({uid, role, joinedAt: timestamp(), xp: 0});
const invitations = clan => invites.where('clanId', '==', clan.id).select();

function fail(code, reason) {
  throw new HttpsError(code, reason);
}

function consistent(ok) {
  if (!ok) fail('aborted', 'conflict_retry');
}

function id(value, reason) {
  try {
    return validId(asString(value).trim());
  } catch (error) {
    if (!(error instanceof HttpsError)) throw error;
    fail('invalid-argument', reason);
  }
}

function clean(validator, value) {
  try {
    return validator(value);
  } catch (error) {
    if (!(error instanceof RangeError)) throw error;
    fail('invalid-argument', error.message);
  }
}

function image(raw = '') {
  if (typeof raw !== 'string') fail('invalid-argument', 'url_invalid');
  const url = clean(ClanPolicy.cleanUrl, raw);
  if (url && !validUrl(url)) fail('invalid-argument', 'url_invalid');
  return url;
}

async function loadClan(tx, clanId, optional = false) {
  const doc = await tx.get(clans.doc(id(clanId, 'clan_id_required')));
  if (doc.exists) return {...doc.data(), id: doc.id, ref: doc.ref};
  if (!optional) fail('not-found', 'clan_not_found');
}

async function requireRole({tx, user, uid, clan}, minimum) {
  const member = await tx.get(clan.ref.collection('members').doc(uid));
  const role = member.get('role');
  if (user.get('clanId') !== clan.id || ranks.indexOf(role) < ranks.indexOf(minimum) ||
      (role === 'leader') !== (clan.leaderUid === uid) || (member.get('uid') && member.get('uid') !== uid)) {
    fail('permission-denied', minimum === 'officer' ? 'not_officer' : 'not_leader');
  }
  return role;
}

async function roomFor(tx, clan, optional = false) {
  if (!clan.chatId && optional) return;
  const doc = await tx.get(chats.doc(validId(clan.chatId)));
  if (!doc.exists && optional) return;
  consistent(doc.get('clanId') === clan.id && doc.get('kind') === 'group' && !doc.get('deletedAt'));
  return doc;
}

async function activeScore(tx, clan) {
  if (clan.seasonId !== `nova-${windowAt('seasonal', Date.now()).start}`) return;
  const score = await tx.get(seasons.doc(validId(clan.seasonId)).collection('clans').doc(clan.id));
  if (score.exists) return score.ref;
}

// Early clans did not persist index keys. Never release a reservation now held by another clan.
async function reservation(tx, clan, collection, field) {
  const key = clan[`${field}Key`] || asString(clan[field]).toLowerCase().replace(/[^a-z0-9]/g, '');
  if (!key) return;
  const current = await tx.get(collection.doc(key));
  if (current.get('clanId') === clan.id) return current.ref;
}

async function create({tx, user, uid, data}) {
  const name = clean(ClanPolicy.cleanName, data.name);
  const tag = clean(ClanPolicy.cleanTag, data.tag);
  const privacy = privacyTypes.includes(data.privacy) ? data.privacy : 'public';
  const description = clean(ClanPolicy.cleanDescription, data.description);
  const motto = clean(ClanPolicy.cleanMotto, data.motto);
  const emblem = clean(ClanPolicy.cleanEmblem, data.emblem);
  const iconUrl = image(data.iconUrl);
  const bannerUrl = image(data.bannerUrl);
  const [cfg, cooldown, nameDoc, tagDoc] = await tx.getAll(config, cooldowns.doc(uid), names.doc(name.key), tags.doc(tag.key));
  if (asMillis(cooldown.get('createUnlockAt')) > Date.now()) fail('failed-precondition', 'create_cooldown');
  if (nameDoc.exists) fail('already-exists', 'name_taken');
  if (tagDoc.exists) fail('already-exists', 'tag_taken');
  if (user.get('clanId')) fail('failed-precondition', 'already_in_clan');

  const ref = clans.doc();
  const chat = chats.doc();
  const cost = number(cfg.get('createCost'), 250);
  if (cost) {
    const entryId = `clan_${ref.id}`;
    const wallet = await readWallet(tx, uid, [entryId]);
    if (wallet.state.balance < cost) fail('failed-precondition', 'insufficient_orbs');
    consistent(!wallet.entriesSeen.has(entryId) && Number.isSafeInteger(wallet.state.balance));
    applyLedger(tx, wallet, {uid, entryId, amount: -cost, kind: 'clan_registration', lockedDelta: 0,
      eventId: null, refType: 'clan', refId: ref.id, actorUid: uid});
  }
  const clan = {id: ref.id, name: name.name, nameKey: name.key, tag: tag.tag, tagKey: tag.key,
    description, motto, emblem, iconUrl, bannerUrl, privacy, autoAccept: privacy === 'public' && asBool(data.autoAccept),
    leaderUid: uid, createdBy: uid, createdAt: timestamp(), memberCount: 1, totalXp: 0, chatId: chat.id};
  tx.set(nameDoc.ref, {clanId: ref.id, name: name.name});
  tx.set(tagDoc.ref, {clanId: ref.id, tag: tag.tag});
  tx.create(ref, clan);
  foundClan(tx, db, uid, Date.now());
  tx.create(ref.collection('members').doc(uid), memberFields(uid, 'leader'));
  tx.update(user.ref, membership(clan, 'leader'));
  tx.create(chat, {kind: 'group', spaceVersion: 1, clanId: ref.id, name: clan.name, description, avatar: iconUrl,
    banner: bannerUrl, visibility: 'private', publicSlug: '', privateToken: '', ownerId: uid, participants: [uid],
    admins: [], subscriberCount: 1, roleNames: {[uid]: labels.leader}, unread: {[uid]: 0}, pinnedMessageIds: [],
    lastMessage: '', lastSenderId: '', lastMessageAt: timestamp(), createdAt: timestamp()});
  addActivity(tx, chat.id, uid, 'create');
  return {clanId: ref.id, chatId: chat.id, cost};
}

async function update(ctx) {
  const {tx, clan, data, uid} = ctx;
  await requireRole(ctx, 'leader');
  const fields = {}, chatFields = {};
  if (data.motto !== undefined) fields.motto = clean(ClanPolicy.cleanMotto, data.motto);
  if (data.emblem !== undefined) fields.emblem = clean(ClanPolicy.cleanEmblem, data.emblem);
  if (data.name !== undefined) {
    const name = clean(ClanPolicy.cleanName, data.name);
    if (name.name !== clan.name) {
      fields.name = chatFields.name = name.name;
      fields.nameKey = name.key;
    }
  }
  if (data.description !== undefined) fields.description = chatFields.description = clean(ClanPolicy.cleanDescription, data.description);
  if (data.iconUrl !== undefined) fields.iconUrl = chatFields.avatar = image(data.iconUrl);
  if (data.bannerUrl !== undefined) fields.bannerUrl = chatFields.banner = image(data.bannerUrl);
  if (data.privacy !== undefined) {
    if (!privacyTypes.includes(data.privacy)) fail('invalid-argument', 'bad_privacy');
    fields.privacy = data.privacy;
  }
  const privacy = fields.privacy ?? clan.privacy;
  const autoAccept = privacy === 'public' && asBool(data.autoAccept, asBool(clan.autoAccept));
  if (autoAccept !== asBool(clan.autoAccept)) fields.autoAccept = autoAccept;
  if (!Object.keys(fields).length) return {clanId: clan.id, changed: false};

  const [chat, next, previous, score, requests, links] = await Promise.all([
    roomFor(tx, clan),
    fields.name && tx.get(names.doc(fields.nameKey)),
    fields.name && fields.nameKey !== clan.nameKey && reservation(tx, clan, names, 'name'),
    fields.name && activeScore(tx, clan),
    privacy !== 'public' && tx.get(clan.ref.collection('requests').select()),
    (privacy === 'closed' || fields.name) && tx.get(invitations(clan)),
  ]);
  if (next) {
    if (next.exists && next.get('clanId') !== clan.id) fail('already-exists', 'name_taken');
    if (previous && previous.id !== next.id) tx.delete(previous);
    tx.set(next.ref, {clanId: clan.id, name: fields.name});
    if (score) tx.update(score, {name: fields.name});
  }
  if (requests) for (const doc of requests.docs) tx.delete(doc.ref);
  if (links) for (const doc of links.docs) {
    if (privacy === 'closed') tx.delete(doc.ref);
    else tx.update(doc.ref, {clanName: fields.name});
  }
  if (chatFields.avatar !== undefined && chat.get('avatarUrl') !== undefined) chatFields.avatarUrl = FieldValue.delete();
  if (chatFields.banner !== undefined && chat.get('bannerUrl') !== undefined) chatFields.bannerUrl = FieldValue.delete();
  tx.update(clan.ref, fields);
  if (Object.keys(chatFields).length) tx.update(chat.ref, chatFields);
  addActivity(tx, chat.id, uid, 'clan.update');
  return {clanId: clan.id, changed: true};
}

// The member documents, not client mirrors or legacy chat counters, determine access and capacity.
async function rosterFor(tx, clan, members, optional = false) {
  const [chat, rows] = await Promise.all([roomFor(tx, clan, optional), members ?? tx.get(clan.ref.collection('members').select('role', 'uid'))]);
  if (!chat) return;
  const roles = new Map();
  for (const row of rows.docs) {
    const role = row.get('role');
    consistent(ranks.includes(role) && (!row.get('uid') || row.get('uid') === row.id) &&
      (role === 'leader') === (clan.leaderUid === row.id));
    roles.set(row.id, role);
  }
  consistent(roles.has(clan.leaderUid));
  return {chat, roles};
}

function project(tx, clan, {chat, roles}, {leaderUid = clan.leaderUid, joining, demoted} = {}) {
  const room = chat.data();
  const retained = uid => uid !== joining && roles.has(uid);
  const participants = new Set(room.participants?.filter(retained));
  const admins = [], roleNames = {}, unread = {};
  for (const [uid, role] of roles) {
    unread[uid] = participants.has(uid) ? number(room.unread?.[uid], 0) : 0;
    participants.add(uid);
    if (role !== 'member') roleNames[uid] = labels[role];
    if (role === 'viceLeader' || role === 'officer') admins.push(uid);
  }
  const patch = {ownerId: leaderUid, participants: [...participants], subscriberCount: roles.size, admins, roleNames, unread};
  for (const key of ['mutedMembers', 'moderators', 'hiddenFor']) {
    if (room[key]) patch[key] = room[key].filter(uid => retained(uid) && (key !== 'moderators' || uid !== demoted));
  }
  for (const key of ['memberRoles', 'typing', 'recording', 'lastRead', 'readThrough', 'lastDelivered', 'clearedAt']) {
    if (room[key]) patch[key] = Object.fromEntries(Object.entries(room[key]).filter(([uid]) =>
      retained(uid) && (key !== 'memberRoles' || uid !== demoted)));
  }
  tx.update(clan.ref, {leaderUid, memberCount: roles.size});
  tx.update(chat.ref, patch);
}

async function admission(tx, clan, uid) {
  const [cfg, ban] = await tx.getAll(config, clan.ref.collection('bans').doc(uid));
  if (asMillis(ban.get('until')) > Date.now()) fail('failed-precondition', 'kick_cooldown');
  return cfg;
}

async function enroll({tx, clan, uid}, user) {
  const target = user.id;
  const cfg = await admission(tx, clan, target);
  const level = guildLevel(asNonNegInt(clan.totalXp), cfg.get('levelXpUnit'));
  const capacity = Math.min(memberLimit, number(cfg.get('maxCapacity'), 100),
    number(cfg.get('baseCapacity'), 20) + number(cfg.get('capacityPerLevel'), 5) * (level - 1));
  const roster = await rosterFor(tx, clan);
  consistent(!roster.roles.has(target));
  if (roster.roles.size >= capacity) fail('failed-precondition', 'clan_full');
  roster.roles.set(target, 'member');
  tx.create(clan.ref.collection('members').doc(target), memberFields(target, 'member'));
  tx.delete(clan.ref.collection('requests').doc(target));
  tx.update(user.ref, membership(clan, 'member'));
  project(tx, clan, roster, {joining: target});
  addActivity(tx, roster.chat.id, uid, 'clan.join', target);
}

async function join(ctx) {
  const {tx, clan, uid, user} = ctx;
  if (user.get('clanId')) fail('failed-precondition', 'already_in_clan');
  if (clan.privacy === 'invite') fail('failed-precondition', 'invite_required');
  if (clan.privacy !== 'public') fail('permission-denied', 'clan_closed');
  if (asBool(clan.autoAccept)) {
    await enroll(ctx, user);
    return {status: 'joined', clanId: clan.id};
  }
  const cfg = await admission(tx, clan, uid);
  const pending = clan.ref.collection('requests');
  const request = await tx.get(pending.doc(uid));
  if (!request.exists) {
    const limit = number(cfg.get('maxPendingRequests'), 50);
    if (!limit || (await tx.get(pending.select().limit(limit))).size >= limit) fail('failed-precondition', 'request_limit');
    tx.create(request.ref, {uid, createdAt: timestamp()});
  }
  return {status: 'requested', clanId: clan.id};
}

async function cancelRequest({tx, clan, uid}) {
  tx.delete(clan.ref.collection('requests').doc(uid));
  return {status: 'cancelled', clanId: clan.id};
}

async function addMember(ctx) {
  const {tx, clan, uid, data} = ctx;
  await requireRole(ctx, 'officer');
  const target = id(data.uid, 'uid_required');
  let request;
  if (data.action === 'clan.respondRequest') {
    request = await tx.get(clan.ref.collection('requests').doc(target));
    if (!request.exists) fail('not-found', 'request_not_found');
    if (!asBool(data.accept)) {
      tx.delete(request.ref);
      return {status: 'rejected', uid: target};
    }
    if (clan.privacy !== 'public') fail('failed-precondition', 'clan_closed');
  } else {
    if (target === uid) fail('invalid-argument', 'self_action');
    if (!await mayAccess(tx, db, target, uid, 'clanInvitePrivacy')) fail('permission-denied', 'invite_restricted');
  }
  const user = await tx.get(users.doc(target));
  if (!user.exists) fail('not-found', 'user_not_found');
  const profile = user.data();
  if (!canChat(profile) || standingBlocks(profile, 'spaces') || standingBlocks(profile, 'community')) {
    fail('failed-precondition', 'target_not_signed_in');
  }
  if (user.get('clanId')) {
    // The applicant joined another clan. Commit removal of their stale request before reporting it.
    if (request) tx.delete(request.ref);
    return new HttpsError('failed-precondition', 'target_in_clan');
  }
  await enroll(ctx, user);
  return {status: 'joined', uid: target};
}

async function createInvite(ctx) {
  const {tx, clan, uid} = ctx;
  await requireRole(ctx, 'officer');
  if (clan.privacy === 'closed') fail('failed-precondition', 'clan_closed');
  const cfg = await tx.get(config);
  const alphabet = 'abcdefghjkmnpqrstuvwxyz23456789';
  let token = '';
  for (let i = 0; i < 12; i++) token += alphabet[randomInt(alphabet.length)];
  const expiresAt = deadline(number(cfg.get('inviteTtlHours'), 168));
  tx.create(invites.doc(token), {clanId: clan.id, clanName: clan.name, createdBy: uid, createdAt: timestamp(), expiresAt, uses: 0});
  return {token, expiresAt: expiresAt.toISOString(), link: `kumaanime://clan?invite=${token}`};
}

async function revokeInvites(ctx) {
  await requireRole(ctx, 'officer');
  const links = await ctx.tx.get(invitations(ctx.clan));
  for (const doc of links.docs) ctx.tx.delete(doc.ref);
  return {revoked: links.size};
}

async function joinWithInvite(ctx) {
  const {tx, user, data} = ctx;
  const token = asString(data.token).trim().toLowerCase();
  if (!/^[a-z0-9]{6,32}$/.test(token)) fail('invalid-argument', 'invite_invalid');
  const invite = await tx.get(invites.doc(token));
  if (!invite.exists) fail('not-found', 'invite_invalid');
  if (asMillis(invite.get('expiresAt')) <= Date.now()) fail('failed-precondition', 'invite_expired');
  const clan = await loadClan(tx, invite.get('clanId'), true);
  if (!clan || clan.privacy === 'closed') fail('not-found', 'invite_invalid');
  if (user.get('clanId')) fail('failed-precondition', 'already_in_clan');
  await enroll({...ctx, clan}, user);
  tx.update(invite.ref, {uses: FieldValue.increment(1)});
  return {status: 'joined', clanId: clan.id};
}

function remove({tx, clan, uid}, roster, user) {
  const target = user.id;
  roster.roles.delete(target);
  tx.delete(clan.ref.collection('members').doc(target));
  if (user.get('clanId') === clan.id) tx.update(user.ref, emptyMembership);
  addActivity(tx, roster.chat.id, uid, uid === target ? 'clan.leave' : 'clan.kick', target);
}

function assign({tx, clan}, roster, user, role) {
  consistent(user.get('clanId') === clan.id);
  roster.roles.set(user.id, role);
  tx.update(clan.ref.collection('members').doc(user.id), {role, worldRole: ''});
  tx.update(user.ref, membership(clan, role));
}

function transfer(ctx, roster, next, leaving) {
  const {tx, clan, user, uid} = ctx;
  assign(ctx, roster, next, 'leader');
  if (leaving) remove(ctx, roster, user);
  else assign(ctx, roster, user, 'officer');
  project(tx, clan, roster, {leaderUid: next.id});
  addActivity(tx, roster.chat.id, uid, 'clan.transfer', next.id);
}

async function manage(ctx) {
  const {tx, clan, uid, data} = ctx;
  const kick = data.action === 'clan.kick';
  const change = data.action === 'clan.setRole';
  const target = id(data.uid, 'uid_required');
  if (kick && target === uid) fail('invalid-argument', 'self_action');
  const actor = await requireRole(ctx, kick ? 'officer' : change ? 'viceLeader' : 'leader');
  if (target === uid) fail('invalid-argument', 'self_action');
  const role = data.role;
  if (change && (!ranks.includes(role) || role === 'leader')) fail('invalid-argument', 'bad_role');
  const roster = await rosterFor(tx, clan);
  const current = roster.roles.get(target);
  if (!current) fail('not-found', 'member_not_found');
  if (ranks.indexOf(current) >= ranks.indexOf(actor) || (change && ranks.indexOf(role) >= ranks.indexOf(actor))) {
    fail('permission-denied', kick ? 'cannot_kick_role' : 'not_leader');
  }
  if (change && current === role) return {uid: target, role, changed: false};
  const user = await tx.get(users.doc(target));
  if (kick) {
    const record = await prepareRoomAction(tx, uid, ctx.user.data(), target, 'clan.kick', clan.ref.path, data.reason);
    const cfg = await tx.get(config);
    record?.();
    remove(ctx, roster, user);
    tx.set(clan.ref.collection('bans').doc(target), {uid: target, by: uid, createdAt: timestamp(),
      until: deadline(number(cfg.get('kickCooldownHours'), 24))});
    project(tx, clan, roster);
    return {status: 'kicked', uid: target};
  }
  if (change) {
    assign(ctx, roster, user, role);
    project(tx, clan, roster, {demoted: role === 'member' ? target : undefined});
    addActivity(tx, roster.chat.id, uid, 'clan.role', target, role);
    return {uid: target, role, changed: true};
  }
  transfer(ctx, roster, user, false);
  return {leaderUid: target};
}

function successor(members) {
  const joined = row => Math.floor(asMillis(row.get('joinedAt')) ?? 0);
  let best;
  for (const row of members.docs) {
    const role = row.get('role');
    if (role !== 'officer' && role !== 'viceLeader') continue;
    if (!best || (ranks.indexOf(role) - ranks.indexOf(best.get('role')) ||
      asNonNegInt(row.get('xp')) - asNonNegInt(best.get('xp')) ||
      joined(best) - joined(row) || (row.id < best.id ? 1 : -1)) > 0) best = row;
  }
  return best;
}

async function leave(ctx) {
  const {tx, user, uid, data} = ctx;
  const clanId = user.get('clanId');
  if (!clanId) fail('failed-precondition', 'not_in_clan');
  consistent(data.clanId === undefined || data.clanId === clanId);
  const clan = await loadClan(tx, clanId, true);
  const result = {status: 'left', clanId};
  if (!clan) {
    tx.update(user.ref, emptyMembership);
    return result;
  }
  ctx.clan = clan;
  const members = await tx.get(clan.ref.collection('members').select('uid', 'role', 'xp', 'joinedAt'));
  const actor = members.docs.find(row => row.id === uid);
  if (!actor) {
    if (members.docs.some(row => row.id === clan.leaderUid)) {
      const roster = await rosterFor(tx, clan, members, true);
      if (roster?.chat.get('participants')?.includes(uid)) project(tx, clan, roster);
    }
    tx.update(user.ref, emptyMembership);
    return result;
  }
  consistent((actor.get('role') === 'leader') === (clan.leaderUid === uid));
  if (uid !== clan.leaderUid) {
    const roster = await rosterFor(tx, clan, members);
    remove(ctx, roster, user);
    project(tx, clan, roster);
    return result;
  }
  const next = successor(members);
  if (next) {
    const roster = await rosterFor(tx, clan, members);
    transfer(ctx, roster, await tx.get(users.doc(next.id)), true);
    return {...result, newLeader: next.id};
  }
  if (!asBool(data.confirmDisband)) fail('failed-precondition', 'leader_must_confirm_disband');
  await closeClan(tx, clan, false, members);
  return {status: 'disbanded', clanId};
}

async function closeClan(tx, clan, moderated, members) {
  const [roster, profiles, chat, cfg, name, tag, score, requests, bans, links] = await Promise.all([
    members ?? tx.get(clan.ref.collection('members').select()),
    tx.get(users.where('clanId', '==', clan.id).select()),
    roomFor(tx, clan, true), tx.get(config), reservation(tx, clan, names, 'name'), reservation(tx, clan, tags, 'tag'),
    activeScore(tx, clan), tx.get(clan.ref.collection('requests').select()), tx.get(clan.ref.collection('bans').select()),
    tx.get(invitations(clan)),
  ]);
  for (const profile of profiles.docs) tx.update(profile.ref, emptyMembership);
  for (const group of [roster, requests, bans, links]) for (const doc of group.docs) tx.delete(doc.ref);
  for (const ref of [name, tag, score, chat?.ref]) if (ref) tx.delete(ref);
  if (clan.leaderUid) tx.set(cooldowns.doc(validId(clan.leaderUid)), {
    uid: clan.leaderUid, clanId: clan.id, reason: moderated ? 'moderated' : 'disbanded',
    createUnlockAt: deadline(number(cfg.get('disbandCooldownHours'), 72)),
  });
  tx.delete(clan.ref.collection('world').doc('state'));
  tx.delete(clan.ref.collection('guild').doc('hall'));
  tx.delete(clan.ref);
}

async function disband({tx, clan, user, uid, data}) {
  const leader = uid === clan.leaderUid && user.get('clanId') === clan.id &&
    (await tx.get(clan.ref.collection('members').doc(uid))).get('role') === 'leader';
  if (!leader && (uid === clan.leaderUid || !staffRank(user.data()))) fail('permission-denied', 'not_leader');
  const record = leader ? null : await prepareRoomAction(tx, uid, user.data(), clan.leaderUid,
    'clan.disband', clan.ref.path, data.reason);
  await closeClan(tx, clan, !leader);
  record?.();
  return {status: 'disbanded', clanId: clan.id, moderated: !leader};
}

const handlers = {
  'clan.create': create, 'clan.update': update, 'clan.join': join, 'clan.cancelRequest': cancelRequest,
  'clan.respondRequest': addMember, 'clan.addMember': addMember, 'clan.createInvite': createInvite,
  'clan.revokeInvites': revokeInvites, 'clan.joinWithInvite': joinWithInvite, 'clan.kick': manage,
  'clan.setRole': manage, 'clan.transfer': manage, 'clan.leave': leave, 'clan.disband': disband,
};

const nchatClan = onCall({region: REGION, enforceAppCheck: true}, async request => {
  const {uid, anonymous} = requireCaller(request);
  const data = asMap(request.data);
  if (anonymous) fail('permission-denied', 'login_required');
  if (data.owner !== uid) fail('permission-denied', 'account_changed');
  validId(uid);
  if (typeof data.action !== 'string' || !Object.hasOwn(handlers, data.action)) fail('not-found', 'unknown_action');
  const handler = handlers[data.action];
  try {
    // Count rejected attempts too. Check eligibility under the membership transaction's lock.
    await db.runTransaction(tx => guardRate(tx, uid, 'clan', 40, 60000));
    const result = await db.runTransaction(async tx => {
      const user = await tx.get(users.doc(uid));
      const profile = user.data();
      if (!canChat(profile)) fail('permission-denied', 'login_required');
      if (handler !== leave && handler !== cancelRequest && (standingBlocks(profile, 'community') ||
          standingBlocks(profile, handler === create ? 'createSpaces' : 'spaces') ||
          ((handler === create || handler === update) && (data.iconUrl || data.bannerUrl) && standingBlocks(profile, 'media')))) {
        fail('permission-denied', 'not_allowed');
      }
      const ctx = {tx, uid, user, data};
      if (handler !== create && handler !== joinWithInvite && handler !== leave) ctx.clan = await loadClan(tx, data.clanId);
      return handler(ctx);
    });
    if (result instanceof HttpsError) throw result;
    return result;
  } catch (error) {
    if (error.code === 'resource-exhausted' && error.message === 'too_many_requests') fail('resource-exhausted', 'busy_try_again');
    if (error.code === 6 || error.code === 10) fail('aborted', 'conflict_retry');
    throw error;
  }
});

module.exports = {nchatClan};
