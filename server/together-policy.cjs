'use strict';

const {createHmac} = require('node:crypto');
const {integer, list, valid, uidKey, member, allow, exact, canChat} = require('./nova-access-common.cjs');
const {validMedia} = require('./content_engine/party.cjs');
const {standingBlocks} = require('../functions/lib/src/nchat/standing.js');

const bitrates = [450000, 1000000, 2200000, 4200000, 7000000];
const number = value => /^\d+$/.test(value) ? Number(value) : NaN;
function endpoints(raw, pattern) {
  return (raw ?? '').split(',').map(value => value.trim()).filter(value => pattern.test(value));
}

function roomPolicy(env) {
  const maxParticipants = number(env.NOVA_ROOM_MAX_PARTICIPANTS);
  const maxConcurrent = number(env.NOVA_ROOM_MAX_CONCURRENT);
  const maxQuality = number(env.NOVA_ROOM_MAX_QUALITY);
  const measured = integer(maxParticipants, 2, 12) && integer(maxConcurrent, 1, 256) && integer(maxQuality, 0, 4);
  const stun = endpoints(env.NOVA_STUN_URLS, /^stuns?:[\w.-]+:\d{1,5}$/);
  const turn = endpoints(env.NOVA_TURN_URLS, /^turns?:[\w.-]+:\d{1,5}(?:\?transport=(?:tcp|udp))?$/);
  const secret = env.NOVA_TURN_SECRET;
  return {
    measured,
    maxParticipants: measured ? maxParticipants : 0,
    maxConcurrent: measured ? maxConcurrent : 0,
    maxQuality: measured ? maxQuality : 0,
    moderatorsOnly: env.NOVA_ROOM_CREATE === 'moderators',
    ice(uid, now) {
      const servers = [];
      if (stun.length) servers.push({urls: stun});
      if (turn.length && secret?.length >= 32) {
        // coturn REST credentials are valid for the allocation, not a reusable account.
        const username = `${Math.floor(now / 1000) + 3600}:${uid}`;
        const credential = createHmac('sha1', secret).update(username).digest('base64');
        servers.push({urls: turn, username, credential});
      }
      return {servers};
    },
  };
}

function visibleTo(room, uid, now) {
  return !(room.kicked?.[uid] > now) && (!room.private || room.creator === uid || member(room.invitees, uid));
}

async function inviteList(ctx, chat, room, ids) {
  valid(list(ids, room.limit - 1) && ids.every(uid => uidKey(uid) && uid !== room.creator));
  const next = [...new Set([...room.invitees, ...ids])];
  valid(next.length < room.limit);
  for (const uid of ids) {
    allow(member(chat.participants, uid) && !(await ctx.get(`users/${uid}/blocks/${ctx.uid}`)).exists &&
      !(await ctx.get(`users/${ctx.uid}/blocks/${uid}`)).exists);
    const profile = await ctx.data(`users/${uid}`);
    allow(canChat(profile) && !standingBlocks(profile, 'rooms') && !standingBlocks(profile, 'community'));
  }
  return next;
}

async function options(ctx, data, rights, policy) {
  if (rights.chat.kind === 'direct') {
    valid(!data.private && !data.invitees && !data.watchSeed && !data.wallpaper && data.limit == null);
    return {together: false, limit: 2};
  }
  const {limit = policy.maxParticipants, wallpaper = 'default', private: closed = false, invitees = []} = data;
  valid(integer(limit, 2, policy.maxParticipants) && typeof closed === 'boolean' &&
    ['default', 'aurora', 'sunset', 'ocean'].includes(wallpaper));
  valid(list(invitees, closed ? limit - 1 : 0));
  const details = {together: true, limit, wallpaper, private: closed, invitees: []};
  if (closed) details.invitees = await inviteList(ctx, rights.chat, {...details, creator: ctx.uid}, invitees);
  if (data.watchSeed !== undefined) {
    await ctx.requireFeature('together');
    valid(exact(data.watchSeed, ['contentId', 'unitId']));
    const {contentId, unitId} = data.watchSeed;
    valid(validMedia(data.watchSeed));
    details.watchSeed = {contentId, unitId};
  }
  return details;
}

module.exports = {bitrates, roomPolicy, visibleTo, options, inviteList};
