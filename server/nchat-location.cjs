'use strict';

const {sha256} = require('../functions/lib/src/core/hash.js');
const {send} = require('../functions/lib/src/nchat/messages.js');
const {isRestricted} = require('../functions/lib/src/nchat/posting.js');
const {member, validId} = require('../functions/lib/src/nchat/policy.js');
const {mayAccess} = require('../functions/lib/src/nchat/privacy.js');
const {allow, valid, exact, fail, integer, uidKey, pick, canChat, session} = require('./nova-access-common.cjs');
const {unavailable} = require('./nova-access-reads.cjs');
const {leftSince, revoked} = require('./media/revocation.cjs');
const {standingBlocks} = require('../functions/lib/src/nchat/standing.js');

// A crashed sender, lost stop request or revoked OS permission must not expose
// a fix for the rest of an eight-hour share. Each accepted fix renews the lease.
const lease = 120000;
const locations = 'nchat_locations';
const active = (row, now) => row && row.dueAt > now && row.expiresAt > now;
const messagePath = row => `chats/${row.room}/messages/${row.messageId}`;
const locationId = id => typeof id === 'string' && /^[A-Za-z0-9]{20}$/.test(id);

function point(data) {
  valid(exact(data, ['lat', 'lng', 'accuracy']) && Number.isFinite(data.lat) && Math.abs(data.lat) <= 90 &&
    Number.isFinite(data.lng) && Math.abs(data.lng) <= 180 && Number.isFinite(data.accuracy) &&
    data.accuracy >= 0 && data.accuracy <= 100000);
  return data;
}

async function authorize(ctx, row, id, now) {
  const {uid, db, tx, dependencies} = ctx;
  const {sender, room, recipients} = row;
  allow(active(row, now) && (uid === sender || recipients.includes(uid)) && await ctx.chat());
  const get = path => {
    dependencies?.add(path);
    return ctx.data(path);
  };
  const chat = await get(`chats/${room}`);
  const message = await get(messagePath(row));
  allow(chat && member(chat, sender) && member(chat, uid) && !isRestricted(chat, sender, now) &&
    message?.senderId === sender && message.location?.session === id &&
    !unavailable(chat, sender, message) && !unavailable(chat, uid, message));
  allow(!revoked(await get(`nchat_security/${sender}`), row));
  for (const user of new Set([sender, uid])) {
    const profile = await get(`users/${user}`);
    allow(canChat(profile) && !profile.deletedAt && !await get(`chats/${room}/bans/${user}`));
    if (user === sender) allow(!standingBlocks(profile, 'media') && !standingBlocks(profile, 'messages'));
    if (chat.kind && chat.kind !== 'direct') {
      allow(!standingBlocks(profile, 'community'));
      dependencies?.add(`chats/${room}/activity`);
      allow(!await leftSince(db, tx, row, user));
    }
  }
  if ((chat.kind ?? 'direct') === 'direct') {
    const peer = recipients[0];
    const profile = await get(`users/${peer}`);
    allow(chat.participants.length === 2 && member(chat, peer) && peer !== sender && canChat(profile) && !profile.deletedAt);
    for (const user of [sender, peer]) {
      dependencies?.add(`users/${user}/blocks`);
      dependencies?.add(`users/${user}/friends`);
    }
    dependencies?.add(`users/${peer}/nchatSettings/account`);
    allow(await mayAccess(tx, db, peer, sender, 'messagePrivacy', dependencies));
  } else if (sender !== uid) {
    allow(!await get(`users/${sender}/blocks/${uid}`) && !await get(`users/${uid}/blocks/${sender}`));
  }
}

// No coordinate enters chat history, the inbox, push notifications, replies or
// forward previews. Only this document projection can return the latest fix.
async function locationGrant(ctx, id) {
  allow(locationId(id) && await ctx.chat());
  const row = await ctx.data(`${locations}/${id}`);
  if (!row) return {get: true};
  await authorize(ctx, row, id, Date.now());
  return {get: true, project: data => ({...pick(data, ['point', 'sender', 'room', 'messageId', 'expiresAt', 'updatedAt', 'dueAt']),
    ...(ctx.uid === data.sender ? {recipients: data.recipients} : {})})};
}

async function start(ctx, data, ref, previous, now) {
  const {db, tx, uid, claims} = ctx;
  valid(integer(data.minutes, 1, 480) && Array.isArray(data.recipients) && data.recipients.length > 0 &&
    data.recipients.length <= 1000 && data.recipients.every(uidKey));
  const fix = point(data.point);
  const room = validId(data.room);
  const chatRef = db.doc(`chats/${room}`);
  const chat = await ctx.data(chatRef.path);
  allow(chat && member(chat, uid) && ['direct', 'group', 'community'].includes(chat.kind ?? 'direct') &&
    !await ctx.data(`chats/${room}/bans/${uid}`) && !(await ctx.profile()).deletedAt &&
    !revoked(await ctx.data(`nchat_security/${uid}`), {session: claims.auth_time, sessionKey: claims.sessionKey}));
  const audience = new Set(data.recipients);
  if (audience.size !== chat.participants.length - 1 || audience.has(uid) ||
      !chat.participants.every(user => user === uid || audience.has(user))) {
    fail('failed-precondition', 'recipients_changed');
  }
  if (previous) {
    allow(previous.sender === uid && previous.room === room && previous.sessionKey === claims.sessionKey &&
      previous.session === claims.auth_time);
    await authorize(ctx, previous, ref.id, now);
    return pick(previous, ['messageId', 'expiresAt']);
  }
  if ((chat.kind ?? 'direct') === 'direct') {
    const peer = await ctx.data(`users/${data.recipients[0]}`);
    allow(canChat(peer) && !peer.deletedAt);
  }
  const clientMessageId = `location_${ref.id}`;
  const messageId = `client_${sha256(`${uid}\0${clientMessageId}`)}`;
  const msg = chatRef.collection('messages').doc(messageId);
  if ((await ctx.get(msg.path)).exists) fail('failed-precondition', 'location_ended');
  const expiresAt = now + data.minutes * 60000;
  const profile = await ctx.profile();
  const avatar = profile.photoURL || profile.avatarUrl || profile.avatar;
  await send(tx, uid, chatRef, chat, {clientMessageId, message: {type: 'text',
    text: data.locale === 'id' ? 'Lokasi terkini' : 'Live location'}});
  tx.update(msg, {subtype: 'location', noForward: true, location: {session: ref.id, expiresAt},
    ...(typeof avatar === 'string' && avatar.startsWith('https://') && avatar.length <= 4096 ? {senderAvatar: avatar} : {})});
  tx.create(ref, {room, sender: uid, messageId, recipients: [...audience], snapshot: now * 1000,
    session: claims.auth_time, sessionKey: claims.sessionKey, point: fix, sequence: 0,
    updatedAt: now, expiresAt, dueAt: Math.min(now + lease, expiresAt)});
  return {messageId, expiresAt};
}

async function end(db, tx, ref, row) {
  const message = db.doc(messagePath(row));
  if ((await tx.get(message)).get('location.session') === ref.id) {
    tx.update(message, {location: {ended: true}});
  }
  tx.delete(ref);
}

function createLocations(db, clock = Date.now) {
  async function run({auth: {uid, token}, data}) {
    allow(uid === token.uid && data.owner === uid && token.firebase?.sign_in_provider !== 'anonymous');
    valid(locationId(data.id));
    const ref = db.doc(`${locations}/${data.id}`);
    return db.runTransaction(async tx => {
      const ctx = await session(db, tx, token);
      const row = await ctx.data(ref.path);
      const now = clock();
      if (data.action === 'stop') {
        if (row) {
          allow(row.sender === uid);
          await end(db, tx, ref, row);
        }
        return {stopped: true};
      }
      allow(await ctx.chat() && token.sessionKey && integer(token.auth_time, 1, Number.MAX_SAFE_INTEGER));
      await ctx.requireFeature('media');
      if (data.action === 'start') return start(ctx, data, ref, row, now);
      allow(row?.sender === uid);
      await authorize(ctx, row, ref.id, now);
      if (data.action === 'revoke') {
        valid(uidKey(data.recipient));
        const recipients = row.recipients.filter(user => user !== data.recipient);
        if (recipients.length) tx.update(ref, {recipients});
        else await end(db, tx, ref, row);
        return {stopped: !recipients.length};
      }
      valid(data.action === 'update' && integer(data.sequence, 1, Number.MAX_SAFE_INTEGER));
      allow(row.sessionKey === token.sessionKey && row.session === token.auth_time);
      if (data.sequence <= row.sequence) return {updatedAt: row.updatedAt};
      if (now - row.updatedAt < 3000) fail('resource-exhausted', 'location_rate');
      tx.update(ref, {point: point(data.point), sequence: data.sequence, updatedAt: now,
        dueAt: Math.min(now + lease, row.expiresAt)});
      return {updatedAt: now};
    });
  }
  async function expire() {
    const due = await db.collection(locations).where('dueAt', '<=', clock()).select().limit(100).get();
    for (const {ref} of due.docs) {
      await db.runTransaction(async tx => {
        const row = (await tx.get(ref)).data();
        if (row && !active(row, clock())) await end(db, tx, ref, row);
      });
    }
  }
  function maintain() {
    let stopped = false, timer;
    async function sweep() {
      try { await expire(); }
      catch (error) { console.error('nchat_location_expiry', error.code ?? error.name); }
      if (!stopped) timer = setTimeout(sweep, 10000).unref();
    }
    void sweep();
    return () => { stopped = true; clearTimeout(timer); };
  }
  return {run, expire, maintain};
}

module.exports = {createLocations, locationGrant};
