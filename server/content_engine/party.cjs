'use strict';

const {randomUUID} = require('node:crypto');
const {allow, valid, integer, text, segment, canChat} = require('../nova-access-common.cjs');
const {participant} = require('../nova-access-reads.cjs');
const {standingBlocks} = require('../../functions/lib/src/nchat/standing.js');

// One live clock per host. Publishing another invitation invalidates the previous
// token without keeping a permanent record of viewing activity.
const lifetime = 8 * 60 * 60 * 1000;
const heartbeatGrace = 90_000;

async function roomAccess(ctx, roomId, host) {
  const room = await ctx.data(`chats/${roomId}`);
  allow(participant(room, ctx.uid) && participant(room, host) && room.kind !== 'support');
  if (host !== ctx.uid) {
    const profile = await ctx.data(`users/${host}`);
    allow(canChat(profile) && !standingBlocks(profile, 'watch') &&
      !(await ctx.get(`users/${host}/blocks/${ctx.uid}`)).exists &&
      !(await ctx.get(`users/${ctx.uid}/blocks/${host}`)).exists);
  }
}

async function handleParty(ctx, data) {
  allow(await ctx.chat());
  await ctx.requireFeature('watch');
  const {uid, db, tx} = ctx;
  const now = Date.now();
  const doc = host => db.doc(`content_parties/${host}`);
  if (data.action === 'partyCreate') {
    valid(segment(data.roomId) && text(data.contentId, 512) && /^[a-z0-9_-]{1,48}:(?!\/\/)[^\\\s\x00-\x1f]+$/u.test(data.contentId) &&
      text(data.unitId, 512) && data.unitId.trim() && !/[\r\n\t]/.test(data.unitId));
    await roomAccess(ctx, data.roomId, uid);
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
  await roomAccess(ctx, state.roomId, ref.id);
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

module.exports = {handleParty};
