'use strict';

const {allow, valid, map, only, segment, uidKey, canChat, text, FieldValue} = require('./nova-access-common.cjs');
const {reportTypes} = require('./nchat-moderation-policy.cjs');
const {asMillis} = require('../functions/lib/src/core/values.js');
const {addActivity, member, rank, roomKinds, validId} = require('../functions/lib/src/nchat/policy.js');
const {isRestricted} = require('../functions/lib/src/nchat/posting.js');
const {mayAccess} = require('../functions/lib/src/nchat/privacy.js');
const {postKinds} = require('../functions/lib/src/nchat/board_content.js');
const {publishDirectory} = require('../functions/lib/src/nchat/directory.js');
const {enqueueNotification} = require('../functions/lib/src/nchat/outbox.js');
const {removeMember} = require('../functions/lib/src/nchat/callables.js');
const {remove} = require('../functions/lib/src/nchat/messages.js');
const {boardAddress, sourceFor, readableMessage, spaceReport} = require('../functions/lib/src/nchat/reporting.js');

const pageSize = 24;
const stamp = FieldValue.serverTimestamp;
const profilePost = (row, uid) => row && !row.deletedAt && !row.deleted && (!row.uid || row.uid === uid);
const profileTypes = ['profile_post', 'profile_comment'];

async function messageEvidence(ctx, {roomId, messageId}) {
  const {tx, db, actor, uid, now} = ctx;
  const ref = db.collection('chats').doc(validId(roomId));
  const room = (await tx.get(ref)).data();
  allow(room && roomKinds.includes(room.kind) && !room.clanId &&
    !(roomId.startsWith('discussion_') && room.kind === 'group' && !room.ownerId) &&
    !isRestricted(room, actor, now) && member(room, uid) && rank(room, actor) > rank(room, uid));
  const message = ref.collection('messages').doc(validId(messageId));
  const row = (await tx.get(message)).data();
  allow(readableMessage(room, row, actor, now) && row.senderId === uid);
  const source = sourceFor('message', row, {roomId, messageId});
  // Keep the authorized transaction reads separate from the persistable snapshot.
  ctx.messageScope = {source, ref, room, message, row};
  return source;
}

function snapshot(report) {
  const {source, type, convId, msgId, postId, profileId, target} = report;
  if (!map(source) || source.type !== type || !text(source.text, 1000) ||
      !(source.createdAt === null || Number.isSafeInteger(source.createdAt))) return null;
  const fields = ['type', 'text', 'createdAt'];
  if (profileTypes.includes(type)) {
    if (!uidKey(profileId) || (type === 'profile_post' && target !== profileId)) return null;
  } else if (type === 'clan') {
    if (!segment(report.clanId)) return null;
  } else if (type === 'member' && msgId === `user_${target}`) {
    if ([report.reporterId, target].sort().join('_') !== convId) return null;
  } else {
    if (!segment(convId) || source.roomId !== convId) return null;
    fields.push('roomId');
  }
  if (type === 'message') {
    if (!segment(msgId) || source.messageId !== msgId) return null;
    fields.push('messageId');
  }
  if (type.startsWith('board_') || profileTypes.includes(type)) {
    if (!segment(postId) || source.postId !== postId ||
        (type.endsWith('_comment') ? !segment(report.commentId) : report.commentId)) return null;
    fields.push('postId');
  }
  return only(source, fields) ? source : null;
}

async function legacyProfile({tx, db}, report) {
  const {profileId: owner, reporterId: viewer, target, type, postId, commentId} = report;
  if (!uidKey(owner) || !segment(postId) || (type === 'profile_comment' ? !segment(commentId) : commentId || owner !== target)) return null;
  const account = db.collection('users').doc(owner);
  const profile = (await tx.get(account)).data();
  if (!canChat(profile) || profile.deletedAt || !await mayAccess(tx, db, owner, viewer, 'boardPrivacy')) return null;
  const ref = account.collection('profileBoard').doc(postId);
  const post = (await tx.get(ref)).data();
  if (!profilePost(post, owner)) return null;
  if (viewer !== owner && post.privacy !== 'public' && (post.privacy !== 'friends' ||
      (await tx.get(account.collection('friends').doc(viewer))).get('status') !== 'accepted')) return null;
  if (type === 'profile_post') {
    if (post.updatedAt > asMillis(report.createdAt)) return null;
    return sourceFor(type, post, {postId});
  }
  const comment = (await tx.get(ref.collection('comments').doc(commentId))).data();
  if (!comment || comment.uid !== target || comment.deletedAt || comment.deleted) return null;
  const blocks = await tx.getAll(db.doc(`users/${viewer}/blocks/${target}`), db.doc(`users/${target}/blocks/${viewer}`));
  return blocks.some(doc => doc.exists) ? null : sourceFor(type, comment, {postId});
}

async function reportEvidence(ctx, report) {
  const {type, reporterId, target = '', convId, msgId, clanId, postId, commentId} = report;
  if (!uidKey(reporterId) || !reportTypes.includes(type) || (target && ctx.uid && ctx.uid !== target) ||
      (msgId !== undefined && typeof msgId !== 'string') ||
      (['clan', 'room'].includes(type) ? target !== '' : !uidKey(target) || target === reporterId)) return null;
  if (report.source !== undefined) return snapshot(report);

  // Pre-snapshot reports can only resolve the exact item the reporter can still see.
  const {db, tx, now} = ctx;
  const reportedAt = asMillis(report.createdAt);
  if (reportedAt === null) return null;
  const viewer = (await tx.get(db.collection('users').doc(reporterId))).data();
  if (!canChat(viewer) || viewer.deletedAt) return null;
  let source;
  if (profileTypes.includes(type)) source = await legacyProfile(ctx, report);
  else {
    const clan = type === 'clan';
    const id = clan ? clanId : convId;
    if (!segment(id)) return null;
    const board = type.startsWith('board_') ? {postId, commentId} :
      ['member', 'room'].includes(type) && !msgId && typeof report.reason === 'string' ? boardAddress(report.reason) : null;
    if (board && (!segment(board.postId) || (board.commentId && !segment(board.commentId)))) return null;
    if (type === 'board_post' && commentId) return null;
    if (type === 'message' ? !segment(msgId) || msgId.startsWith('user_') :
      msgId && (type !== 'member' || msgId !== `user_${target}`)) return null;
    const item = await spaceReport(tx, db, reporterId, id, {clan, msgId, target, ...board}, now, reportedAt);
    if (!item || (item.target !== target && !(board && type === 'room')) ||
        (item.source.type !== type && !(board && ['member', 'room'].includes(type)))) return null;
    source = item.source;
  }
  return source && source.createdAt !== null && source.createdAt <= reportedAt ? source : null;
}

async function publicBoard({tx, db, actor, uid, profile}) {
  if (!canChat(profile) || profile.deletedAt) return false;
  const [settings, blocked, reverse] = await tx.getAll(db.doc(`users/${uid}/nchatSettings/account`),
    db.doc(`users/${uid}/blocks/${actor}`), db.doc(`users/${actor}/blocks/${uid}`));
  const policy = settings.get('values') ?? {};
  return !blocked.exists && !reverse.exists && !policy.neverAllow?.includes(actor) &&
    (policy.boardPrivacy ?? 'everyone') === 'everyone';
}

async function publicPosts(ctx, {cursor}) {
  if (!await publicBoard(ctx)) return {rows: [], next: null};
  const {tx, db, uid} = ctx;
  let query = db.collection(`users/${uid}/profileBoard`).where('privacy', '==', 'public')
    .orderBy('createdAt', 'desc').orderBy('__name__', 'desc');
  if (cursor !== undefined) {
    const match = typeof cursor === 'string' && /^(\d{1,16}):([\w.:-]{1,256})$/.exec(cursor);
    valid(match && Number.isSafeInteger(+match[1]) && segment(match[2]));
    query = query.startAfter(+match[1], match[2]);
  }
  const {docs} = await tx.get(query.limit(pageSize + 1));
  const rows = [];
  for (const doc of docs.slice(0, pageSize)) {
    const row = doc.data();
    if (profilePost(row, uid)) rows.push({id: doc.id, ...sourceFor('profile_post', row)});
  }
  const last = docs[pageSize - 1];
  return {rows, next: docs.length > pageSize ? `${last.get('createdAt')}:${last.id}` : null};
}

function hideMessage({tx, actor}, {ref, room, message, row}) {
  const hidden = FieldValue.arrayUnion(actor);
  tx.update(message, {hiddenFor: hidden});
  const patch = {};
  const at = asMillis(row.createdAt);
  const through = asMillis(room.readThrough?.[actor] ?? room.lastRead?.[actor]);
  if (room.lastMessageId ? room.lastMessageId === message.id :
    room.lastSenderId === row.senderId && at !== null && at === asMillis(room.lastMessageAt)) patch.lastHiddenFor = hidden;
  if (room.unread?.[actor] > 0 && at > (through ?? 0)) {
    patch[`unread.${actor}`] = room.unread[actor] - 1;
    if (room.unread[actor] === 1) enqueueNotification(tx, ref, actor);
  }
  if (Object.keys(patch).length) tx.update(ref, patch);
}

async function removeTree(tx, post, board) {
  const removeChildren = async collection => {
    for (const doc of (await tx.get(collection.select())).docs) tx.delete(doc.ref);
  };
  await removeChildren(post.collection(board ? 'responses' : 'reactions'));
  for (const comment of (await tx.get(post.collection('comments').select())).docs) {
    if (board) await removeChildren(comment.ref.collection('responses'));
    tx.delete(comment.ref);
  }
  tx.delete(post);
}

async function removePost(ctx, {reportId, postId}, source) {
  const {db, tx, uid, actor} = ctx;
  validId(postId);
  if (reportId) allow(source?.postId === postId && ['board_post', 'profile_post'].includes(source.type));
  else allow(!source && await publicBoard(ctx));
  const board = source?.type === 'board_post';
  const owner = board ? db.collection('chats').doc(validId(source.roomId)) : db.collection('users').doc(uid);
  const ref = owner.collection(board ? 'board' : 'profileBoard').doc(postId);
  const post = (await tx.get(ref)).data();
  allow(profilePost(post, uid) && (board ? post.uid === uid && postKinds.includes(post.kind) : reportId || post.privacy === 'public'));
  const evidence = sourceFor(board ? 'board_post' : 'profile_post', post, board ? {postId, roomId: owner.id} : {postId});
  // Profile clients choose their draft IDs. A recreated item is not the reported post.
  if (reportId) allow(source.createdAt !== null && source.createdAt === evidence.createdAt);
  if (board) {
    const room = (await tx.get(owner)).data();
    allow(room && !room.deletedAt && roomKinds.includes(room.kind));
    const lastBoardAt = stamp();
    tx.update(owner, {lastBoardAt});
    if (room.visibility === 'public') publishDirectory(tx, owner, {...room, lastBoardAt});
    addActivity(tx, owner.id, actor, 'board.remove', postId, post.kind);
  } else tx.update(owner, {socialRevision: stamp()});
  await removeTree(tx, ref, board);
  return source ?? evidence;
}

async function applyContent(ctx, data, source) {
  const {operation} = data;
  const {tx, db, actor, uid, profile, messageScope} = ctx;
  if (operation === 'removePost') return removePost(ctx, data, source);
  if (['deleteMessage', 'deleteEveryone', 'removeMember'].includes(operation)) {
    allow(!data.reportId && messageScope && messageScope.source === source && source.roomId === data.roomId &&
      source.messageId === data.messageId && messageScope.row.senderId === uid);
    const {ref, room} = messageScope;
    if (operation === 'deleteMessage') hideMessage(ctx, messageScope);
    else if (operation === 'deleteEveryone') await remove(tx, actor, room, ref, [data.messageId]);
    else {
      const patch = removeMember(room, uid);
      tx.update(ref, patch);
      tx.delete(db.doc(`users/${uid}/spaceInvites/${ref.id}`));
      if (room.visibility === 'public') publishDirectory(tx, ref, {...room, ...patch});
      addActivity(tx, ref.id, actor, 'kick', uid);
    }
    return source;
  }
  let patch;
  switch (operation) {
    case 'resetAvatar': patch = {photoURL: '', avatarUrl: '', avatar: ''}; break;
    case 'resetBanner': patch = {banner: '', bannerUrl: '', bannerSeed: 0}; break;
    case 'resetName': patch = {displayName: profile.username || uid, nickname: profile.username || uid}; break;
    case 'removeBio': patch = {bio: '', aboutMe: ''}; break;
    default: return null;
  }
  tx.update(db.collection('users').doc(uid), {...patch, updatedAt: stamp()});
  if (operation === 'resetAvatar' || operation === 'resetName') tx.set(db.doc('nchat_meta/rank_user'), {updatedAt: stamp()});
  return null;
}

module.exports = {messageEvidence, reportEvidence, applyContent, publicPosts};
