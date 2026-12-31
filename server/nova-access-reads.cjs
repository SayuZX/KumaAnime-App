'use strict';

const {allow, valid, map, list, integer, text, member, only, pick, parts, segment, timestamp, Timestamp,
  safeKey, fail, https} = require('./nova-access-common.cjs');
const {visibleProfile, mayAccess} = require('./nchat-privacy.cjs');
const {standingBlocks} = require('../functions/lib/src/nchat/standing.js');

const columns = names => names.split(' ');
const directoryFields = columns('kind name visibility avatar banner description welcome rules verification theme interests subscriberCount publicSlug lastMessageAt lastBoardAt verified');
const roomFields = [...directoryFields, ...columns('participants title avatarUrl bannerUrl ownerId requesterId requesterName admins moderators mutedMembers memberRoles customRoles roleNames lastMessageId lastMessage lastMessageType lastSenderId typing recording lastMentions lastRead lastDelivered pinnedMessageIds clanId waitingForStaff createdAt updatedAt slowModeSeconds postingPolicy restrictedUntil disappearSeconds lastMessageExpiresAt')];
const messageFields = columns('type text senderId senderName senderRole senderAvatar mediaUrl mediaQuality mime viewOnce noForward replyToId replyPreview replySenderId replySenderName reactions edited deleted createdAt expiresAt albumId forwardCaption subtype duration fileName fileSize forwardedFrom forwardedFromName forwardedMessageType clientMessageId eventKind width height waveform hideSender suppressNotification callType callStatus callId location poll pollVotes checklist checklistDone share');
const boardFields = columns('uid name avatar body title kind channelId createdAt feedAt pinnedAt announcedAt locked reactions commentCount options votes closed startsAt endsAt attending media channels categories updatedAt');
const requestFields = columns('requesterId uid requesterName category title altTitle japaneseTitle poster type count episodes year genre creator studio releaseStatus airingStatus reason synopsis description notes note contentId contentUrl url rejectionReason rejectReason timeline priorityScore trendingScore priority status progress votes commentCount createdAt updatedAt');
const callHistory = columns('callerId calleeId participants chatId convId callerName callerAvatar type status createdAt answeredAt endedAt endedBy');
const callFields = [...callHistory, ...columns('offer answer callerCameraOn calleeCameraOn offerRevision answerRevision restartRequested callerSharing calleeSharing callerMuted calleeMuted callerSeen calleeSeen')];
const clanFields = columns('id name nameKey tag iconUrl bannerUrl description motto emblem worldId reputation seasonId seasonXp achievements privacy autoAccept leaderUid memberCount totalXp chatId createdAt');
const commentFields = columns('uid nickname avatar text createdAt editedAt replyToId replyToName replyToText rootId depth replyCount likeCount shareCount deleted pinned');
const questFields = columns('title sponsor bannerUrl thumbUrl description multiplier reward endsAt sponsorVerified');
const decorationFields = columns('id validUntil effectId effectValidUntil nameplateId nameplateValidUntil');
const stickerFields = columns('fileUniqueId emoji format url thumbUrl order assetVersion animated width height');
const stickerMessageFields = columns('stickerId packId assetVersion format animated thumbnail');
const publicConfig = new Set(['clans', 'avatar_decorations', 'subscription_catalog', 'referral_event', 'nova_seasonal']);
const privateChildren = new Map([
  ['friends', ['status', 'since']], ['blocks', ['createdAt']], ['spaceInvites', ['expiresAt']],
  ['request_updates', ['read', 'at']], ['mutedChats', []], ['devices', []], ['stickerPacks', []],
  ['notifications', ['createdAt', 'read']], ['roomCalls', ['createdAt']], ['nchatSettings', []],
]);
const operators = new Set(['==', '!=', '>', '>=', '<', '<=', 'array-contains', 'array-contains-any', 'in']);
const arrayFields = new Set(['participants', 'interests', 'feedKeys', 'searchKeys']);
const timeFields = new Set(['createdAt', 'updatedAt', 'lastMessageAt', 'lastBoardAt', 'feedAt', 'pinnedAt', 'announcedAt', 'endsAt', 'since', 'at']);
const numberFields = new Set(['expiresAt', 'score', 'xp', 'episodesWatched', 'totalXp', 'votes', 'trendingScore', 'priorityScore']);
const readKeys = ['path', 'where', 'order', 'startAt', 'startAfter', 'endAt', 'limit', 'count'];
const paged = new Set(['nchat_directory', 'nchat_quests', 'clans', 'world_seasons/clans', 'nchat_channels/posts', 'anime_social/comments',
  'content_requests', 'content_requests/comments', 'chats/messages', 'chats/board', 'chats/board/comments', 'chats/activity']);
const docOnly = {get: true};
const thumbnailHosts = new Set(['ucarecdn.com', 'res.cloudinary.com', 'firebasestorage.googleapis.com',
  'drive.usercontent.google.com', 'lh3.googleusercontent.com']);
const project = fields => data => pick(data, fields);
const existsOnly = {get: true, project: () => ({})};
const selfMap = (object, uid) => map(object) && Object.hasOwn(object, uid) ? {[uid]: object[uid]} : {};
const shape = keys => keys.filter((_, i) => i % 2 === 0).join('/');

function participant(room, uid) {
  return room && !room.deletedAt && member(room.participants, uid);
}
function permits(room, uid, permission) {
  if (!participant(room, uid)) return false;
  if (room.ownerId === uid || member(room.admins, uid) || (permission === 'moderate' && member(room.moderators, uid))) return true;
  const role = room.memberRoles?.[uid];
  return !!role && member(room.customRoles?.[role]?.permissions, permission);
}
async function supportAccess(ctx, room) {
  return room?.kind === 'support' && !room.deletedAt && (room.requesterId === ctx.uid || await ctx.staff());
}
function callAccess(data, uid) {
  return data && member(data.participants, uid) && (data.callerId === uid || data.calleeId === uid);
}

function cleared(room, uid, at) {
  const cutoff = room.clearedAt?.[uid];
  return cutoff instanceof Timestamp && (!(at instanceof Timestamp) || at.valueOf() <= cutoff.valueOf());
}
function unavailable(room, uid, data) {
  return !data || data.deleted || member(data.hiddenFor, uid) || cleared(room, uid, data.createdAt) ||
    (data.expiresAt instanceof Timestamp && data.expiresAt.toMillis() <= Date.now());
}
// A verified local original may be encrypted for a new audience. Its opaque
// locator is never forwardable, and a change to room policy takes effect on read.
function reshareAllowed(room, row, uid) {
  return !room.disappearSeconds && room.allowForwarding !== false && !room.protectedContent && !room.noForward &&
    !row.viewOnce && !row.expiresAt && !row.private && !row.restricted && row.allowForwarding !== false && !row.protectedContent &&
    ((row.senderId ?? row.sender) === uid || (room.kind ?? 'direct') === 'direct' || (room.visibility === 'public' && !room.clanId));
}
function projectRoom(room, uid, invitations) {
  const value = pick(room, roomFields);
  const hidden = member(room.lastHiddenFor, uid);
  if (hidden || member(room.hiddenFor, uid) || cleared(room, uid, room.lastMessageAt) ||
      (room.lastMessageExpiresAt instanceof Timestamp && room.lastMessageExpiresAt.toMillis() <= Date.now())) {
    value.lastMessage = '';
    value.lastMessageType = hidden ? 'deleted' : '';
    value.lastSenderId = '';
    value.lastMentions = [];
  }
  value.hiddenFor = member(room.hiddenFor, uid) ? [uid] : [];
  value.clearedAt = selfMap(room.clearedAt, uid);
  value.unread = room.kind === 'support' ? room.unread ?? {} : selfMap(room.unread, uid);
  if (invitations && room.privateToken && permits(room, uid, 'invite')) value.privateToken = room.privateToken;
  return value;
}

async function chatGrant(ctx, keys, kind) {
  const [, id, , item, , child, , respondent] = keys;
  const {uid} = ctx;
  const room = await ctx.data(`chats/${id}`);
  if (room?.kind === 'support') {
    allow(await supportAccess(ctx, room));
    if (kind === 'chats/uploads') return {get: true, guard: data => data.ownerUid === uid};
    allow(kind === 'chats/messages');
  } else {
    allow(await ctx.chat());
    if (kind === 'chats/requests' && item === uid) return docOnly;
    allow(participant(room, uid));
  }
  switch (kind) {
    case 'chats/messages':
      return {fields: ['createdAt', 'type'], project: async (data, key) => {
        if (unavailable(room, uid, data)) {
          // Keep the cursor but never return a removed body, URL, sender or reaction.
          const tombstone = pick(data, ['createdAt', 'expiresAt']);
          tombstone.deleted = true;
          if (member(data.hiddenFor, uid) || cleared(room, uid, data.createdAt)) tombstone.hiddenFor = [uid];
          return tombstone;
        }
        const row = pick(data, messageFields);
        if (row.type === 'sticker') Object.assign(row, pick(data, stickerMessageFields));
        if (row.viewOnce) {
          row.viewedBy = uid === row.senderId ? data.viewedBy ?? [] : member(data.viewedBy, uid) ? [uid] : [];
        } else if (data.canReshare === true && reshareAllowed(room, data, uid)) {
          const decisions = ctx.forwardPolicy ??= new Map();
          if (!decisions.has(row.senderId)) decisions.set(row.senderId, row.senderId === uid ||
            await mayAccess(ctx.tx, ctx.db, row.senderId, uid, 'forwardPrivacy', ctx.dependencies));
          if (decisions.get(row.senderId)) row.canReshare = true;
        }
        if (!row.viewOnce && data.thumbnailUrl && ['image', 'video', 'gif'].includes(row.type) &&
            https(data.thumbnailUrl, 8192) && https(row.mediaUrl, 8192)) {
          const preview = new URL(data.thumbnailUrl);
          if (!preview.port && preview.origin === new URL(row.mediaUrl).origin &&
              (thumbnailHosts.has(preview.hostname) || preview.hostname.endsWith('.ucarecdn.com'))) {
            row.thumbnailUrl = data.thumbnailUrl;
          }
        }
        if (row.senderAvatar && row.senderId && row.senderId !== uid) {
          const decisions = ctx.avatarPolicy ??= new Map();
          if (!decisions.has(row.senderId)) decisions.set(row.senderId,
            await mayAccess(ctx.tx, ctx.db, row.senderId, uid, 'avatarPrivacy', ctx.dependencies));
          if (!decisions.get(row.senderId)) delete row.senderAvatar;
        }
        if (row.share?.kind === 'profile' && row.share.poster &&
            !await mayAccess(ctx.tx, ctx.db, row.share.refId, uid, 'avatarPrivacy', ctx.dependencies)) {
          row.share = {...row.share, poster:''};
        }
        if (row.replyToId && segment(row.replyToId) && row.replyToId !== key) {
          const source = await ctx.data(`chats/${id}/messages/${row.replyToId}`);
          if (unavailable(room, uid, source) || source.viewOnce) {
            delete row.replyPreview;
            delete row.replySenderName;
            delete row.replySenderId;
          }
        }
        if (data.poll?.anonymous || data.poll?.counts) delete row.pollVotes;
        return row;
      }};
    case 'chats/messages/votes':
      allow(child === uid);
      return {get: true, project: project(['picks'])};
    case 'chats/access':
      allow(item === 'link' && permits(room, uid, 'invite'));
      return {get: true, project: project(['token'])};
    case 'chats/requests': case 'chats/bans':
      allow(permits(room, uid, 'moderate'));
      return {fields: ['createdAt']};
    case 'chats/activity': return {fields: ['createdAt']};
    case 'chats/board':
      return {fields: ['channelId', 'feedAt', 'pinnedAt', 'announcedAt', 'endsAt'], project: project(boardFields)};
    case 'chats/board/comments':
      allow((await ctx.get(`chats/${id}/board/${item}`)).exists);
      return {fields: ['createdAt'], project: project(boardFields)};
    case 'chats/board/responses': case 'chats/board/comments/responses':
      allow((respondent ?? child) === uid && (await ctx.get(`chats/${id}/board/${item}`)).exists);
      if (respondent) allow((await ctx.get(`chats/${id}/board/${item}/comments/${child}`)).exists);
      return {get: true, project: project(['reaction', 'option', 'going'])};
    default: allow(false);
  }
}

// Authorize the collection even if the query is empty. A predicate on a
// non-public field is a data disclosure even when that field is projected out.
async function grant(ctx, keys, query = {}) {
  const [collection, id, sub, item, , child] = keys;
  const {uid} = ctx;
  const kind = shape(keys);
  const has = (key, op, value) => query.where?.some(row => row[0] === key && row[1] === op && row[2] === value);
  if (collection === 'calls' || kind === 'users/roomCalls') await ctx.requireFeature('calls');
  else if (kind === 'chats/access') {
    await ctx.requireFeature('spaces');
    await ctx.requireFeature('community');
  }
  else if (collection === 'chats' || collection === 'clans' || collection === 'clan_invites' || collection === 'stickerCatalog' ||
      (collection.startsWith('nchat_') && collection !== 'nchat_security') ||
      (collection === 'users' && ['friends', 'spaceInvites', 'stickerPacks'].includes(sub))) await ctx.requireFeature('nchat');
  switch (kind) {
    case 'users':
      if (!id) allow(query.limit <= 200 || query.where?.some(row => row[0] === '__name__' && ['in', '=='].includes(row[1])));
      return {fields: ['username', 'displayName', 'nickname', 'episodesWatched', 'createdAt'],
        project: (data, key) => visibleProfile(ctx, data, key)};
    case 'usernames': return {get: true, project: project(['uid', 'username'])};
    case 'users/private':
      allow(id === uid && item === 'profile');
      return {get: true, project: project(['customStatus', 'socialLinks', 'note'])};
    case 'nchat_locations': return require('./nchat-location.cjs').locationGrant(ctx, id);
    case 'chats': {
      const chat = await ctx.chat();
      const staff = await ctx.staff();
      const profile = await ctx.profile();
      const invitations = !standingBlocks(profile, 'spaces') && !standingBlocks(profile, 'community');
      if (!id) allow((chat && has('participants', 'array-contains', uid)) || (staff && has('kind', '==', 'support')));
      return {fields: ['kind', 'participants'], guard: room => room.kind === 'support' ?
        !room.deletedAt && (room.requesterId === uid || staff) : chat && participant(room, uid),
      project: data => projectRoom(data, uid, invitations)};
    }
    case 'nchat_directory':
      allow((id || has('visibility', '==', 'public')) && await ctx.chat());
      return {fields: ['kind', 'visibility', 'name', 'publicSlug', 'interests', 'lastMessageAt', 'lastBoardAt'],
        guard: data => data.visibility === 'public' && !data.deletedAt && !data.clanId, project: project(directoryFields)};
    case 'nchat_slugs': case 'clan_names': case 'clan_tags': return existsOnly;
    case 'nchat_folder_invites': return {get: true, project: project(['ownerId', 'folderName', 'folderEmoji', 'folderColor', 'chats', 'createdAt'])};
    case 'calls': {
      if (!id) allow(has('callerId', '==', uid) || has('calleeId', '==', uid) || has('participants', 'array-contains', uid));
      // History and stale-call cleanup need no SDP. The incoming call listener
      // still needs the offer to answer without a separate round trip.
      const mask = !id && !has('status', '==', 'ringing') ? callHistory : undefined;
      return {fields: ['callerId', 'calleeId', 'status', 'participants', 'createdAt'], guard: data => callAccess(data, uid) ||
        (mask && data.participants == null && (data.callerId === uid || data.calleeId === uid)),
        mask, project: mask ? undefined : project(callFields)};
    }
    case 'calls/callerCandidates': case 'calls/calleeCandidates':
      allow(callAccess(await ctx.data(`calls/${id}`), uid));
      return {project: project(['candidate', 'sdpMid', 'sdpMLineIndex', 'revision'])};
    case 'clans': return {fields: ['privacy', 'nameKey', 'totalXp'], project: project(clanFields)};
    case 'clans/members':
      return {fields: ['xp'], project: (data, key) => key === uid ? data : pick(data, ['uid', 'role', 'joinedAt', 'xp'])};
    case 'clans/requests': case 'clans/bans':
      allow(item === uid || ['leader', 'viceLeader', 'officer'].includes((await ctx.data(`clans/${id}/members/${uid}`))?.role));
      return {fields: ['createdAt']};
    case 'clans/world': case 'clans/guild':
      allow(item === (sub === 'guild' ? 'hall' : 'state') && (await ctx.get(`clans/${id}/members/${uid}`)).exists);
      return docOnly;
    case 'clan_invites': return {get: true, project: project(['clanId', 'clanName', 'expiresAt'])};
    case 'world_seasons': allow(id === 'active'); return {get: true, project: project(['seasonId'])};
    case 'world_seasons/clans': return {fields: ['score'], project: project(['name', 'tag', 'score'])};
    case 'nchat_channels': allow(id === 'official'); return docOnly;
    case 'nchat_channels/posts': allow(id === 'official'); return {fields: ['createdAt']};
    case 'stickerCatalog': return {project: row => {
      const pack = pick(row, ['name', 'title', 'packFormat']);
      if (Array.isArray(row.stickers)) pack.stickers = row.stickers.filter(map).map(project(stickerFields));
      return pack;
    }};
    case 'nchat_quests': return {project: project(questFields)};
    case 'nchat_meta':
      if (id === 'moderation') {
        allow(ctx.registered && require('./nchat-moderation-policy.cjs').canModerate(await ctx.profile()));
        return {get: true, project: project(['revision'])};
      }
      allow(['rank_user','rank_clan','rank_community'].includes(id) && await ctx.chat());
      return {get:true, project:project(['updatedAt'])};
    case 'content_access': return {get: true, project: project(['earlyAccess', 'releaseAt'])};
    case 'app_config':
      if (id) allow(publicConfig.has(id));
      else allow(query.where?.some(([field, op, value]) => field === '__name__' &&
        ((op === '==' && publicConfig.has(value)) || (op === 'in' && list(value, publicConfig.size) && value.every(k => publicConfig.has(k))))));
      return {guard: (_, key) => publicConfig.has(key)};
    case 'nchat_security':
      allow(id === uid && ctx.registered);
      return {get: true, project: data => require('./nchat-security.cjs').sessionView(data, ctx.claims)};
    case 'avatar_decorations':
      return {get: true, project: async data => {
        if (!await mayAccess(ctx.tx, ctx.db, id, uid, 'avatarPrivacy', ctx.dependencies)) return {};
        return pick(data, decorationFields);
      }};
    case 'avatar_favorites': case 'entitlements': case 'billing_avatar_memberships': case 'clan_cooldowns':
    case 'orb_wallets': case 'quest_states': case 'verified_claims':
      allow(id === uid);
      return docOnly;
    case 'content_requests':
      return {fields: ['feedKeys', 'searchKeys', 'createdAt', 'updatedAt', 'priorityScore', 'trendingScore', 'votes'], project: project(requestFields)};
    case 'content_requests/comments': case 'anime_social/comments': return {fields: ['createdAt'], project: project(commentFields)};
    case 'content_requests/comments/likes': allow(child === uid); return existsOnly;
    case 'content_requests/votes': allow(item === uid); return existsOnly;
    case 'anime_social': return {get: true, project: project(['likes', 'dislikes'])};
    case 'anime_social/votes': allow(item === uid); return {get: true, project: project(['value'])};
    default:
      if (collection === 'chats') return chatGrant(ctx, keys, kind);
      if (collection === 'users' && keys.length <= 4 && privateChildren.has(sub)) {
        if (sub === 'blocks' && id !== uid && item === uid) return existsOnly;
        allow(id === uid);
        if (sub === 'devices') return {project: project(['platform', 'locale', 'notificationsAllowed', 'updatedAt'])};
        if (sub === 'friends') return {fields:privateChildren.get(sub),project:async (data, peer) => {
          const card = pick(data, ['uid','status','since']);
          const profile = await ctx.data(`users/${peer}`);
          if (!profile) return card;
          const view = await visibleProfile(ctx, profile, peer);
          card.nickname = view.nickname || view.displayName || view.username || '';
          card.username = view.username ?? '';
          const avatar = view.avatar || view.avatarUrl || view.photoURL;
          if (avatar) card.avatar = avatar;
          return card;
        }};
        return {fields: privateChildren.get(sub)};
      }
      allow(false);
  }
}

function version(doc) {
  return doc.exists ? `${doc.updateTime.seconds}:${doc.updateTime.nanoseconds}` : null;
}
function encode(value) {
  if (value instanceof Timestamp) return {$time: [value.seconds, value.nanoseconds]};
  if (Array.isArray(value)) return value.map(encode);
  if (map(value)) {
    const output = {};
    for (const [key, entry] of Object.entries(value)) if (safeKey(key) && key !== '$time' && key !== '$op') output[key] = encode(entry);
    return output;
  }
  return typeof value === 'object' ? null : value;
}
function authorizeDoc(policy, doc) {
  if (!doc.exists) return;
  const data = doc.data();
  if (policy.guard) allow(policy.guard(data, doc.id));
  return data;
}
async function readVersion(ctx, path) {
  const keys = parts(path, true);
  const policy = await grant(ctx, keys);
  const doc = await ctx.get(path);
  authorizeDoc(policy, doc);
  return version(doc);
}
function scalar(field, value) {
  if (timeFields.has(field)) return timestamp(value);
  if (field === '__name__') valid(segment(value));
  else if (numberFields.has(field)) valid(Number.isFinite(value));
  else if (field === 'read') valid(typeof value === 'boolean');
  else valid(text(value, 512));
  return value;
}
function querySpec(spec) {
  valid(only(spec, readKeys) && (!('limit' in spec) || integer(spec.limit, 1, 2000)) && (!('count' in spec) || spec.count === true));
  const keys = parts(spec.path);
  if (keys.length % 2 === 0) valid(Object.keys(spec).length === 1);
  else {
    if ('where' in spec) valid(list(spec.where, 8) && spec.where.every(r => list(r, 3) && r.length === 3 && operators.has(r[1])));
    if ('order' in spec) valid(list(spec.order, 4) && spec.order.every(r => list(r, 2) && r.length === 2 && ['asc', 'desc'].includes(r[1])));
    valid(!('startAt' in spec && 'startAfter' in spec));
  }
  return keys;
}
async function read(ctx, spec) {
  const keys = querySpec(spec);
  const policy = await grant(ctx, keys, spec);
  let snapshots;
  if (keys.length % 2 === 0) {
    snapshots = [await ctx.get(spec.path)];
  } else {
    allow(!policy.get && (!spec.count || shape(keys) === 'users/friends'));
    let q = ctx.db.collection(spec.path);
    const fields = policy.fields ?? [];
    const order = spec.order ?? [];
    const conditions = spec.where ?? [];
    let arrays = 0, alternatives = 0;
    for (const [field, op, value] of conditions) {
      allow(field === '__name__' || fields.includes(field));
      const array = op === 'array-contains' || op === 'array-contains-any';
      valid(arrayFields.has(field) === array);
      if (array) valid(++arrays === 1);
      const many = op === 'in' || op === 'array-contains-any';
      if (many) valid(++alternatives === 1 && list(value, 30) && value.length);
      q = q.where(field, op, many ? value.map(v => scalar(field, v)) : scalar(field, value));
    }
    const ordered = new Set();
    for (const [field, direction] of order) {
      allow(field === '__name__' || fields.includes(field));
      valid(!arrayFields.has(field) && !ordered.has(field) && !ordered.has('__name__'));
      ordered.add(field);
      q = q.orderBy(field, direction);
    }
    for (const key of ['startAt', 'startAfter', 'endAt']) {
      if (!(key in spec)) continue;
      const values = spec[key];
      valid(list(values, order.length) && values.length);
      q = q[key](...values.map((v, i) => scalar(order[i][0], v)));
    }
    if (spec.path === 'users' && conditions.length === 1 && !order.length && spec.limit === 2 &&
        conditions[0][0] === 'username' && conditions[0][1] === '==' && typeof conditions[0][2] === 'string') {
      snapshots = await ctx.tx.usersByHandle(conditions[0][2].toLowerCase());
    } else {
      if (spec.limit) q = q.limit(spec.limit);
      if (spec.count) return {docs: [], count: (await ctx.tx.get(q.count())).data().count};
      if (policy.mask) q = q.select(...policy.mask);
      const bounded = !spec.limit && paged.has(shape(keys));
      snapshots = (await ctx.tx.get(bounded ? q.limit(2001) : q)).docs;
      if (bounded && snapshots.length > 2000) fail('resource-exhausted', 'query_too_large');
    }
  }
  const docs = [];
  for (const doc of snapshots) {
    const data = authorizeDoc(policy, doc);
    if (doc.exists) docs.push({path: doc.ref.path, version: version(doc), data: encode(policy.project ? await policy.project(data, doc.id) : data)});
  }
  return {docs};
}

module.exports = {read, readVersion, participant, supportAccess, callAccess, shape, unavailable, reshareAllowed};
