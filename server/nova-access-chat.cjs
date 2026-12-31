'use strict';

const {isDeepStrictEqual: same} = require('node:util');
const {FieldValue, Timestamp, allow, valid, integer, list, text, bool, empty, member, uidKey, segment, exact,
  serverTime, timestamp, transform, roleOf, canChat, https} = require('./nova-access-common.cjs');
const {participant, supportAccess, callAccess} = require('./nova-access-reads.cjs');
const {mayAccess: mayMessage} = require('./nchat-privacy.cjs');
const {isNovaGreeting, greetingMetadata} = require('../functions/lib/src/nchat/greetings.js');
const {directPulse} = require('./progression-activity.cjs');
const {requirePremium} = require('./together-access.cjs');
const {attachmentBlocked, standingBlocks} = require('../functions/lib/src/nchat/standing.js');

async function checkPeer(ctx, peer) {
  const {uid} = ctx;
  allow(uidKey(peer) && peer !== uid && await ctx.chat());
  allow(peer === 'orbs-verified-bot' || canChat(await ctx.data(`users/${peer}`)));
  allow(!(await ctx.get(`users/${uid}/blocks/${peer}`)).exists && !(await ctx.get(`users/${peer}/blocks/${uid}`)).exists);
}

async function direct(ctx, write) {
  const {uid} = ctx;
  const {keys: [, id], data} = write;
  allow(exact(data, ['participants', 'kind', 'lastMessage', 'lastMessageType', 'lastSenderId', 'lastMessageAt', 'unread', 'pinnedMessageIds', 'hiddenFor']) &&
    data.kind === 'direct' && list(data.participants, 2) && data.participants.length === 2 && data.participants.includes(uid));
  const [first, second] = data.participants;
  const peer = first === uid ? second : first;
  await checkPeer(ctx, peer);
  allow(await mayMessage(ctx.tx, ctx.db, peer, uid, 'messagePrivacy'));
  allow(first < second && id === `${first}_${second}` && !/^(?:discussion_|support_)/.test(id) &&
    data.lastMessage === '' && data.lastMessageType === '' && data.lastSenderId === '' &&
    same(data.unread, {[uid]: 0, [peer]: 0}) && empty(data.pinnedMessageIds) && empty(data.hiddenFor));
  data.lastMessageAt = serverTime(data.lastMessageAt);
  ctx.charge('directChats', 20);
}

function hide(value, uid) {
  allow(exact(value, ['$op', 'value']) && same(value.value, [uid]) && ['union', 'remove'].includes(value.$op));
  return value.$op === 'union' ? FieldValue.arrayUnion(uid) : FieldValue.arrayRemove(uid);
}
function receipt(value, previous) {
  if (transform(value, 'now')) return FieldValue.serverTimestamp();
  const time = timestamp(value);
  allow(time.seconds >= 0 && time.toMillis() <= Date.now());
  if (previous instanceof Timestamp && time.valueOf() < previous.valueOf()) {
    // Dart converts timestamps via DateTime, which rounds off sub-microsecond precision.
    allow(time.seconds === previous.seconds && Math.floor(time.nanoseconds / 1000) === Math.floor(previous.nanoseconds / 1000));
    return previous;
  }
  return time;
}
async function chatPreference(ctx, room, key) {
  const base = `users/${ctx.uid}/nchatSettings`;
  async function values(scope) {
    const path = `${base}/${scope}`;
    // Settings writes are authorized and expanded before room updates in the same commit.
    return (ctx.writes.get(path)?.data ?? await ctx.data(path))?.values;
  }
  if (key === 'typing') {
    const override = (await values(`room_${room}`))?.typing;
    if (override !== undefined) return override;
  }
  const account = await values('account');
  if (account?.[key] !== undefined) return account[key];
  if (key === 'sendReadReceipts') {
    const prefs = ctx.chatPrefs ?? (await ctx.profile())?.nchatPrefs;
    return prefs?.sendReadReceipts !== false;
  }
  return true;
}
async function state(ctx, write) {
  const {uid} = ctx;
  const {before, data} = write;
  for (const [key, value] of Object.entries(data)) {
    switch (key) {
      case `unread.${uid}`:
        allow(value === 0);
        if (before.unread?.[uid] > 0) ctx.notifications.push(write.path);
        // Private cursor: deleting an old message must not consume a newer
        // unread when this member has disabled public read receipts.
        if (before.lastMessageAt instanceof Timestamp) data[`readThrough.${uid}`] = before.lastMessageAt;
        break;
      case `recording.${uid}`: case `typing.${uid}`:
        allow(!member(before.mutedMembers, uid));
        if (!transform(value, 'delete')) {
          await ctx.requireFeature('messages');
          if (key === `recording.${uid}`) await ctx.requireFeature('voice');
          if (before.kind && before.kind !== 'direct') await ctx.requireFeature('community');
        }
        data[key] = transform(value, 'delete') || !await chatPreference(ctx, write.keys[1], 'typing')
          ? FieldValue.delete() : serverTime(value);
        break;
      case `lastRead.${uid}`: case `lastDelivered.${uid}`: case `clearedAt.${uid}`:
        if (key === `lastRead.${uid}` && !await chatPreference(ctx, write.keys[1], 'sendReadReceipts')) {
          data[key] = FieldValue.delete();
        } else {
          data[key] = receipt(value, before[key.split('.')[0]]?.[uid]);
        }
        break;
      case 'hiddenFor': data[key] = hide(value, uid); break;
      default: allow(false);
    }
  }
}

async function sender(ctx) {
  const profile = await ctx.profile();
  const name = profile?.displayName ?? profile?.nickname ?? profile?.username ?? ctx.claims.name ?? (ctx.registered ? 'Nova' : 'Guest');
  const avatar = profile?.photoURL || profile?.avatarUrl || profile?.avatar || '';
  return {name: text(name, 100) ? name.trim() : 'Nova', avatar: text(avatar, 2048) ? avatar.trim() : '',
    role: roleOf(profile) || (ctx.registered ? 'member' : 'guest')};
}
const supportFields = ['participants', 'requesterId', 'requesterName', 'ownerId', 'kind', 'name', 'description', 'avatar', 'visibility',
  'admins', 'moderators', 'roleNames', 'subscriberCount', 'verified', 'hiddenFor', 'pinnedMessageIds', 'unread', 'lastRead',
  'lastMessage', 'lastMessageType', 'lastSenderId', 'lastMessageAt', 'waitingForStaff', 'createdAt', 'updatedAt'];
async function createSupport(ctx, write) {
  const {uid} = ctx;
  const {keys: [, id], data} = write;
  allow(id === `support_${uid}` && exact(data, supportFields) && data.requesterId === uid && same(data.participants, [uid]) &&
    data.ownerId === '' && data.visibility === 'private' && empty(data.admins) && empty(data.moderators) &&
    data.subscriberCount === 1 && data.verified === true && data.name === 'Nova Support' && data.avatar === '' &&
    empty(data.hiddenFor) && empty(data.pinnedMessageIds) && same(data.unread, {[uid]: 0}) && exact(data.lastRead, []) &&
    data.lastMessage === '' && data.lastMessageType === 'text' && data.lastSenderId === '' && data.waitingForStaff === false);
  const profile = await sender(ctx);
  data.requesterName = profile.name || 'Nova';
  data.roleNames = {[uid]: profile.role};
  data.description = 'Chat pribadi dengan tim dukungan Nova.';
  for (const key of ['lastMessageAt', 'createdAt', 'updatedAt']) data[key] = serverTime(data[key], true);
}

const uploads = new Map([['image', ['img', 5]], ['audio', ['aud', 10]], ['video', ['vid', 50]], ['file', ['doc', 20]]]);
function supportUpload(ctx, write) {
  const {uid} = ctx;
  const {op, data, before, keys: [, id, , key]} = write;
  if (before) {
    allow(op === 'update' && exact(data, ['used', 'usedByMessageId', 'usedAt']) && data.used === true &&
      before.ownerUid === uid && before.used === false && before.conversationId === id && uidKey(data.usedByMessageId));
    const path = `chats/${id}/messages/${data.usedByMessageId}`;
    allow(ctx.writes.has(path) && !ctx.uploads.has(path));
    ctx.uploads.set(path, before);
    data.usedAt = serverTime(data.usedAt, true);
    return;
  }
  allow(op === 'set' && exact(data, ['ownerUid', 'conversationId', 'clientUploadId', 'kind', 'mediaUrl', 'fileName', 'fileSize', 'mimeType', 'used', 'createdAt']) &&
    uidKey(data.clientUploadId) && key === `u_${uid}_${data.clientUploadId}` && data.ownerUid === uid && data.conversationId === id && data.used === false);
  valid(uploads.has(data.kind) && text(data.fileName, 512) && data.fileName.trim() && !/[\\/\x00-\x1f]/.test(data.fileName) &&
    text(data.mimeType, 128) && data.mimeType.trim() && https(data.mediaUrl, 4096));
  const [folder, mb] = uploads.get(data.kind);
  const path = `chat_media/${id}/${folder}/${uid}_${data.clientUploadId}_${data.fileName}`;
  const url = new URL(data.mediaUrl);
  const match = /^\/v0\/b\/([^/]+)\/o\/([^/]+)$/.exec(url.pathname);
  valid(integer(data.fileSize, 1, mb * 1048576) && url.host === 'firebasestorage.googleapis.com' && match);
  if (process.env.GCLOUD_PROJECT) allow(match[1] === `${process.env.GCLOUD_PROJECT}.appspot.com`);
  let object;
  try { object = decodeURIComponent(match[2]); } catch { valid(false); }
  allow(object === path);
  data.createdAt = serverTime(data.createdAt, true);
  ctx.charge('supportUploads', 20);
}
const messageFields = ['senderId', 'senderName', 'senderRole', 'senderAvatar', 'clientMessageId', 'type', 'text', 'mediaUrl', 'fileName',
  'fileSize', 'replyToId', 'replyPreview', 'replySenderId', 'replySenderName', 'reactions', 'edited', 'deleted', 'hiddenFor', 'suppressNotification', 'createdAt'];
const voiceMessageFields = [...messageFields, 'subtype', 'duration', 'waveform'];
async function supportMessage(ctx, write) {
  const {data, op, path, before, keys: [, id, , messageId]} = write;
  const roomPath = `chats/${id}`;
  const voice = data?.type === 'audio' && data.subtype === 'voice';
  allow(!before && op === 'set' && ctx.writes.has(roomPath) && !ctx.messages.has(roomPath) && exact(data, voice ? voiceMessageFields : messageFields) &&
    data.senderId === ctx.uid && messageId === data.clientMessageId && uidKey(messageId) &&
    data.replyPreview === '' && data.replySenderId === '' && data.replySenderName === '' && exact(data.reactions, []) &&
    data.edited === false && data.deleted === false && empty(data.hiddenFor) && data.suppressNotification === false);
  valid(text(data.text, 4096) && (data.type === 'text' ? data.text.trim() :
    data.type === 'sticker' ? !data.text && isNovaGreeting(data.mediaUrl) : uploads.has(data.type)));
  if (data.type === 'sticker') Object.assign(data, greetingMetadata(data.mediaUrl));
  if (voice) valid(integer(data.duration, 1, 3600) && list(data.waveform, 1024) &&
    data.waveform.every(sample => integer(sample, 0, 255)));
  if (data.replyToId !== '') {
    valid(segment(data.replyToId));
    const reply = await ctx.data(`${roomPath}/messages/${data.replyToId}`);
    allow(reply && !reply.deleted && !member(reply.hiddenFor, ctx.uid));
  }
  const profile = await sender(ctx);
  data.senderName = profile.name;
  data.senderAvatar = profile.avatar;
  data.senderRole = profile.role;
  data.createdAt = serverTime(data.createdAt, true);
  ctx.messages.set(roomPath, write);
  ctx.charge('supportMessages', 40);
  ctx.notifications.push(path);
}

// A support message, its preview and any upload consumption are one operation.
// Derive the other account's unread counter, never accept a stand-alone edit.
async function supportPreview(ctx, write) {
  const {uid} = ctx;
  const {data, before, path} = write;
  const message = ctx.messages.get(path);
  if (!message) {
    allow(exact(data, [`unread.${uid}`, `lastRead.${uid}`]) && data[`unread.${uid}`] === 0);
    data[`lastRead.${uid}`] = await chatPreference(ctx, write.keys[1], 'sendReadReceipts')
      ? serverTime(data[`lastRead.${uid}`], true) : FieldValue.delete();
    if (before.lastMessageAt instanceof Timestamp) data[`readThrough.${uid}`] = before.lastMessageAt;
    if (before.unread?.[uid] > 0) ctx.notifications.push(path);
    return;
  }
  const row = message.data;
  const media = ctx.uploads.get(message.path);
  const greeting = row.type === 'sticker';
  allow(row.type === 'text' || greeting ? !media : media?.kind === row.type);
  allow((greeting || row.mediaUrl === (media?.mediaUrl ?? '')) && row.fileName === (media?.fileName ?? '') && row.fileSize === (media?.fileSize ?? 0));
  const requester = before.requesterId;
  const staff = await ctx.staff();
  const unread = {...before.unread};
  if (staff && requester !== uid) unread[requester] = (unread[requester] ?? 0) + 1;
  else unread[uid] = 0;
  allow(exact(data, ['lastMessage', 'lastMessageType', 'lastSenderId', 'lastMessageAt', 'updatedAt', 'waitingForStaff', 'unread']) &&
    data.lastSenderId === uid && data.lastMessage === (row.text || row.type) && data.lastMessageType === row.type &&
    same(data.unread, unread) && data.waitingForStaff === !staff);
  data.lastMessageAt = serverTime(data.lastMessageAt, true);
  data.updatedAt = serverTime(data.updatedAt, true);
}
async function chatWrite(ctx, write) {
  const {keys: [, id, sub], path, before, op, data} = write;
  await ctx.requireFeature('nchat');
  if (!sub && !before) {
    await ctx.requireFeature('messages');
    allow(op === 'set' && !ctx.messages.has(path));
    return data.kind === 'support' ? createSupport(ctx, write) : direct(ctx, write);
  }
  const room = sub ? await ctx.data(`chats/${id}`) : before;
  if (room?.kind === 'support') {
    allow(await supportAccess(ctx, room));
    if (sub) {
      await ctx.requireFeature('messages');
      const attachment = sub === 'uploads' ? before ?? data : data;
      if (attachment && attachment.type !== 'text') {
        await ctx.requireFeature('media');
        allow(!attachmentBlocked(await ctx.profile(), attachment));
      }
    }
    if (sub === 'uploads') return supportUpload(ctx, write);
    if (sub === 'messages') return supportMessage(ctx, write);
    allow(!sub && op === 'update');
    return supportPreview(ctx, write);
  }
  allow(await ctx.chat() && participant(room, ctx.uid) && op === 'update' && before);
  if (!sub) return state(ctx, write);
  allow(sub === 'messages' && exact(data, ['hiddenFor']));
  const hiding = data.hiddenFor?.$op === 'union';
  data.hiddenFor = hide(data.hiddenFor, ctx.uid);
  const uid = ctx.uid;
  const latest = room.lastMessageId ? room.lastMessageId === write.keys[3] :
    room.lastSenderId === before.senderId && before.createdAt instanceof Timestamp &&
      room.lastMessageAt instanceof Timestamp && before.createdAt.isEqual(room.lastMessageAt);
  const through = room.readThrough?.[uid] ?? room.lastRead?.[uid];
  const unread = hiding !== member(before.hiddenFor, uid) && before.senderId !== uid &&
      !before.deleted && (!hiding || room.unread?.[uid] > 0) &&
    before.createdAt instanceof Timestamp && (!(through instanceof Timestamp) || through.valueOf() < before.createdAt.valueOf());
  if (!latest && !unread) return;
  const patch = ctx.roomRedactions.get(id) ?? {};
  if (latest) patch.lastHiddenFor = data.hiddenFor;
  if (unread) {
    const key = `unread.${uid}`;
    patch[key] = Math.max(0, (patch[key] ?? room.unread?.[uid] ?? 0) + (hiding ? -1 : 1));
    if (patch[key] === 0) ctx.notifications.push(`chats/${id}`);
  }
  ctx.roomRedactions.set(id, patch);
}

async function folder(ctx, write) {
  await ctx.requireFeature('spaces');
  await ctx.requireFeature('community');
  const {data, op, keys: [, id], before} = write;
  allow(await ctx.chat() && !before && op === 'set' && /^[a-z0-9]{10}$/.test(id) &&
    exact(data, ['ownerId', 'folderName', 'folderEmoji', 'folderColor', 'chats', 'createdAt']) && data.ownerId === ctx.uid);
  valid(text(data.folderName, 128) && text(data.folderEmoji, 64) && text(data.folderColor, 32) && list(data.chats, 100) && data.chats.length);
  for (const entry of data.chats) {
    valid(exact(entry, ['slug', 'name', 'kind']) && segment(entry.slug));
    const slug = await ctx.data(`nchat_slugs/${entry.slug}`);
    allow(segment(slug?.communityId));
    const room = await ctx.data(`chats/${slug.communityId}`);
    allow(participant(room, ctx.uid) && room.visibility === 'public' && room.publicSlug === entry.slug &&
      entry.name === (room.name ?? '') && entry.kind === (room.kind ?? 'group'));
  }
  data.createdAt = serverTime(data.createdAt);
  ctx.charge('folderInvites', 10);
}

const active = ['ringing', 'ongoing'];
function description(data, type) {
  return exact(data, ['type', 'sdp']) && data.type === type && text(data.sdp, 100000) && data.sdp.length > 0;
}
async function callWrite(ctx, write) {
  const {uid} = ctx;
  const {op, before, data, path, keys: [, id, sub]} = write;
  await ctx.requireFeature('calls');
  if (sub) {
    const call = await ctx.data(`calls/${id}`);
    allow(['callerCandidates', 'calleeCandidates'].includes(sub) && callAccess(call, uid));
    if (op === 'delete') {
      allow(!active.includes(call.status) || sub === (call.callerId === uid ? 'callerCandidates' : 'calleeCandidates'));
      return;
    }
    allow(!before && op === 'set' && active.includes(call.status) && sub === (call.callerId === uid ? 'callerCandidates' : 'calleeCandidates'));
    allow(!standingBlocks(await ctx.data(`users/${uid === call.callerId ? call.calleeId : call.callerId}`), 'calls'));
    ctx.charge('iceCandidates', 180);
    const revision = 'revision' in data ? data.revision : 0;
    const fields = ['candidate', 'sdpMid', 'sdpMLineIndex'];
    if ('revision' in data) fields.push('revision');
    allow(revision === (call.offerRevision ?? 0));
    valid(exact(data, fields) && integer(revision, 0, 65535) && text(data.candidate, 4096) && data.candidate.length > 0 &&
      (data.sdpMid === null || text(data.sdpMid, 128)) && (data.sdpMLineIndex === null || integer(data.sdpMLineIndex, 0, 65535)));
    return;
  }
  async function busy(account) {
    if (require('./call-rooms.cjs').nchatCallRoom.busy(account)) return true;
    const dialing = ctx.db.collection('calls').where('callerId', '==', account)
      .where('status', '==', 'ringing').select('createdAt');
    if ((await ctx.tx.get(dialing)).docs.some(snapshot => snapshot.id !== id &&
        snapshot.get('createdAt')?.toMillis?.() > Date.now() - 45000)) return true;
    const calls = ctx.db.collection('calls').where('participants', 'array-contains', account)
      .where('status', '==', 'ongoing').select('callerId', 'callerSeen', 'calleeSeen', 'answeredAt');
    const cutoff = Date.now() - 75000;
    return (await ctx.tx.get(calls)).docs.some(snapshot => {
      const seen = snapshot.get(snapshot.get('callerId') === account ? 'callerSeen' : 'calleeSeen');
      return (seen ?? snapshot.get('answeredAt'))?.toMillis?.() > cutoff;
    });
  }
  allow(op !== 'delete');
  if (!before || data.status === 'ongoing') {
    const pending = [...ctx.writes.values()].filter(item => item.keys[0] === 'calls' && item.keys.length === 2 &&
      (item.data?.status === 'ringing' || item.data?.status === 'ongoing'));
    allow(pending.length === 1);
    if (await busy(uid)) require('./nova-access-common.cjs').fail('already-exists', 'call_busy');
  }
  if (!before) {
    allow(op === 'set' && exact(data, ['callerId', 'calleeId', 'participants', 'chatId', 'type', 'status', 'offer', 'createdAt']) &&
      data.callerId === uid && data.calleeId !== 'orbs-verified-bot' && same(data.participants, [uid, data.calleeId]) &&
      data.status === 'ringing' && segment(data.chatId));
    await checkPeer(ctx, data.calleeId);
    allow(!standingBlocks(await ctx.data(`users/${data.calleeId}`), 'calls'));
    const room = await ctx.data(`chats/${data.chatId}`);
    allow(participant(room, uid) && (room.kind ?? 'direct') === 'direct' && room.participants.length === 2 && participant(room, data.calleeId));
    valid(['voice', 'video'].includes(data.type) && description(data.offer, 'offer'));
    const {mayAccess} = require('./nchat-privacy.cjs');
    allow(await mayAccess(ctx.tx, ctx.db, data.calleeId, uid, data.type === 'video' ? 'videoCallPrivacy' : 'callPrivacy'));
    data.createdAt = serverTime(data.createdAt);
    if (await busy(data.calleeId)) {
      data.status = 'busy';
      data.endedAt = FieldValue.serverTimestamp();
      delete data.offer;
    }
    ctx.charge('outgoingCalls', 10);
    ctx.notifications.push(path);
    return;
  }
  allow(op === 'update' && callAccess(before, uid) && active.includes(before.status));
  const caller = before.callerId === uid;
  const ringing = before.status === 'ringing';
  if (data.status === undefined || data.status === 'ongoing') {
    allow(!standingBlocks(await ctx.data(`users/${caller ? before.calleeId : before.callerId}`), 'calls'));
  }
  switch (data.status) {
    case undefined: {
      const role = caller ? 'caller' : 'callee';
      const camera = `${role}CameraOn`;
      const sharing = `${role}Sharing`;
      const muted = `${role}Muted`;
      const seen = `${role}Seen`;
      if (exact(data, [camera]) || exact(data, [muted]) || exact(data, [sharing])) {
        allow(exact(data, [muted]) ? bool(data[muted]) :
          before.type === 'video' && (bool(data[camera]) || (!ringing && bool(data[sharing]))));
        if (data[sharing] === true) await requirePremium(ctx, Date.now());
        ctx.charge('callMedia', 90);
        return;
      }
      if (exact(data, [seen])) {
        if (ringing) {
          allow(!caller && !before.calleeSeen && before.createdAt?.toMillis?.() > Date.now() - 45000);
        }
        data[seen] = serverTime(data[seen]);
        if (!ringing) await directPulse(ctx, before, Date.now());
        ctx.charge('callPresence', 12);
        return;
      }
      allow(!ringing);
      const offer = before.offerRevision ?? 0;
      const answer = before.answerRevision ?? 0;
      if (caller) {
        allow(exact(data, ['offer', 'offerRevision']) && description(data.offer, 'offer') &&
          offer === answer && data.offerRevision === offer + 1 && data.offerRevision <= 65535);
      } else if (exact(data, ['restartRequested'])) {
        allow(offer === answer && data.restartRequested === offer + 1 && data.restartRequested !== before.restartRequested);
      } else {
        allow(exact(data, ['answer', 'answerRevision']) && description(data.answer, 'answer') &&
          answer < offer && data.answerRevision === offer);
      }
      ctx.charge('iceRenegotiation', 20);
      return;
    }
    case 'ongoing':
      allow(ringing && !caller && exact(data, ['status', 'answer', 'answeredAt']) && description(data.answer, 'answer'));
      allow(before.createdAt?.toMillis?.() >= Date.now() - 50000 && !await busy(before.callerId));
      data.answeredAt = serverTime(data.answeredAt);
      if (before.calleeSeen) data.calleeSeen = FieldValue.delete();
      ctx.notifications.push(path);
      break;
    case 'busy': case 'declined':
      allow(ringing && !caller && exact(data, ['status']));
      data.endedAt = FieldValue.serverTimestamp();
      data.endedBy = uid;
      ctx.notifications.push(path);
      break;
    case 'missed':
      allow(ringing && exact(data, ['status', 'endedAt']) && before.createdAt?.toMillis?.() <= Date.now() - 40000);
      data.endedAt = serverTime(data.endedAt);
      ctx.notifications.push(path);
      break;
    case 'cancelled': case 'ended':
      allow(exact(data, ['status', 'endedBy', 'endedAt']) && data.endedBy === uid &&
        (data.status === 'cancelled' ? ringing && caller : !ringing || !caller));
      data.endedAt = serverTime(data.endedAt);
      ctx.notifications.push(path);
      break;
    default: allow(false);
  }
  if (!active.includes(data.status)) {
    data.offer = FieldValue.delete();
    data.answer = FieldValue.delete();
  }
}

module.exports = {chatWrite, folder, callWrite, sender};
