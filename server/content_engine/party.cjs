'use strict';

const {randomUUID} = require('node:crypto');
const {allow, valid, integer, text, segment, canChat} = require('../nova-access-common.cjs');
const {participant} = require('../nova-access-reads.cjs');
const {requirePremium} = require('../together-access.cjs');
const {standingBlocks} = require('../../functions/lib/src/nchat/standing.js');

// One live clock per host. Publishing another invitation invalidates the previous
// token without keeping a permanent record of viewing activity.
const lifetime = 8 * 60 * 60 * 1000;
const heartbeatGrace = 90_000;

function validMedia({contentId, unitId}) {
  return text(contentId, 512) && /^[a-z0-9_-]{1,48}:[\w.~-]+(?::[\w.~-]+)*$/.test(contentId) &&
    text(unitId, 512) && /^[\w.~-]+(?::[\w.~-]+)*$/.test(unitId);
}

async function roomAccess(ctx, roomId, host, now) {
  const room = await ctx.data(`chats/${roomId}`);
  allow(['group', 'community'].includes(room?.kind) && participant(room, ctx.uid) && participant(room, host) &&
    !(await ctx.get(`chats/${roomId}/bans/${ctx.uid}`)).exists);
  if (host !== ctx.uid) {
    const profile = await ctx.data(`users/${host}`);
    await requirePremium({...ctx, uid: host}, now);
    allow(canChat(profile) && !standingBlocks(profile, 'together') && !standingBlocks(profile, 'community') &&
      !(await ctx.get(`chats/${roomId}/bans/${host}`)).exists &&
      !(await ctx.get(`users/${host}/blocks/${ctx.uid}`)).exists &&
      !(await ctx.get(`users/${ctx.uid}/blocks/${host}`)).exists);
  }
}

async function handleParty(ctx, data) {
  allow(await ctx.chat());
  await ctx.requireFeature('together');
  await ctx.requireFeature('community');
  const {uid, db, tx} = ctx;
  const now = Date.now();
  await requirePremium(ctx, now);
  const doc = host => db.doc(`content_parties/${host}`);
  if (data.action === 'partyCreate') {
    valid(segment(data.roomId) && validMedia(data));
    await roomAccess(ctx, data.roomId, uid, now);
    ctx.charge('partyCreate', 6);
    const partyId = `${uid}.${randomUUID()}`;
    tx.set(doc(uid), {partyId, roomId: data.roomId, contentId: data.contentId, unitId: data.unitId,
      position: 0, playing: false, updated: now, endsAt: now + lifetime, expiresAt: now + heartbeatGrace});
    return {partyId};
  }
  valid(['partyState', 'partyUpdate'].includes(data.action) && typeof data.partyId === 'string' &&
    /^[A-Za-z0-9_-]{1,128}\.[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/.test(data.partyId));
  ctx.charge('partyClock', 60);
  const updating = data.action === 'partyUpdate';
  const host = data.partyId.split('.')[0];
  valid(segment(host));
  if (updating) allow(uid === host);
  const ref = doc(host);
  const state = await ctx.data(ref.path);
  if (!state || state.partyId !== data.partyId) return {ended: true};
  if (state.expiresAt <= now || (updating && data.ended === true)) {
    tx.delete(ref);
    return {ended: true};
  }
  await roomAccess(ctx, state.roomId, ref.id, now);
  valid(validMedia(state));
  if (updating) {
    valid(integer(data.position, 0, lifetime) && typeof data.playing === 'boolean');
    tx.update(ref, {position: data.position, playing: data.playing, updated: now,
      expiresAt: Math.min(state.endsAt, now + heartbeatGrace)});
    return {ended: false};
  }
  const {partyId, contentId, unitId, position, playing, updated} = state;
  return {partyId, contentId, unitId, playing, host: uid === ref.id,
    position: position + (playing ? Math.max(0, now - updated) : 0)};
}

module.exports = {handleParty, validMedia};
