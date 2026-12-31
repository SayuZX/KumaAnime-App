'use strict';

const {createRequire} = require('node:module');
const {resolve} = require('node:path');
const {randomBytes, randomInt, createHash} = require('node:crypto');
const {allow, valid, fail, identity, member, segment, uidKey, canChat, text, bool, integer, Timestamp,
  FieldValue, session} = require('./nova-access-common.cjs');
const {standingBlocks} = require('../functions/lib/src/nchat/standing.js');
const {groupPulse} = require('./progression-activity.cjs');
const {requirePremium} = require('./together-access.cjs');
const {bitrates, roomPolicy, visibleTo, options, inviteList} = require('./together-policy.cjs');
const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
const token = () => randomBytes(24).toString('base64url');
const isId = value => typeof value === 'string' && /^[a-zA-Z0-9_-]{32}$/.test(value);
const stamp = () => FieldValue.serverTimestamp();
const day = 86400000;
const ttl = 35000;
const videoEnabled = room => room.video || room.together;
const ticketLifetime = 5 * 60_000;
const missing = () => fail('not-found', 'room_closed');
const offline = () => Object.assign(new Error('sfu_unavailable'), {code: 'unavailable'});
const sessionLost = () => fail('aborted', 'room_session_lost');
const log = error => console.error('nova_room_worker', error.code ?? error.name);
const reminderId = (id, uid) => createHash('sha256').update(`${id}:${uid}`).digest('hex');

function serverConfig(env) {
  const raw = env.NOVA_JANUS_URL;
  if (!raw || !env.NOVA_JANUS_SECRET || !URL.canParse(raw)) return null;
  const url = new URL(raw);
  if (url.username || url.password || url.hash || url.search ||
      !(url.protocol === 'wss:' || (url.protocol === 'ws:' && ['localhost', '127.0.0.1', '[::1]'].includes(url.hostname)))) return null;
  return {url: url.href, secret: env.NOVA_JANUS_SECRET, admin: env.NOVA_JANUS_ADMIN_KEY};
}

// The gateway owns every Janus transaction, handle, PIN and private_id. Clients
// exchange only SDP and never choose a plugin, another user's feed or a room ID.
class VideoRoom {
  constructor(config, event) {
    this.config = config;
    this.event = event;
    this.requests = new Map();
    this.id = randomInt(1, 2 ** 46);
    this.pin = token();
    this.secret = token();
  }

  async open(room) {
    const socket = this.socket = new WebSocket(this.config.url, 'janus-protocol');
    socket.onmessage = message => this.receive(message.data);
    await new Promise((resolve, reject) => {
      const timer = setTimeout(() => { socket.close(); reject(offline()); }, 4000);
      socket.onopen = () => { clearTimeout(timer); resolve(); };
      socket.onerror = socket.onclose = () => {
        clearTimeout(timer);
        reject(offline());
        this.close();
      };
    });
    this.session = (await this.send('create')).data.id;
    this.control = await this.attach();
    await this.message(this.control, {request: 'create', room: this.id, pin: this.pin, secret: this.secret,
      description: room.together ? 'Nova Together' : 'Nova Direct', admin_key: this.config.admin,
      is_private: true, require_pvtid: true, lock_record: true, publishers: room.limit,
      bitrate: room.together ? bitrates[room.maxQuality] : 850000, bitrate_cap: true,
      opus_dtx: true, opus_fec: true, audiolevel_event: true, audio_active_packets: 20, audio_level_average: 25});
    this.keep = setInterval(() => this.send('keepalive').catch(() => this.close()), 20000).unref();
  }

  receive(data) {
    let message;
    try { message = JSON.parse(data); } catch { return this.close(); }
    const pending = this.requests.get(message.transaction);
    if (!pending) {
      if (message.janus === 'timeout') return this.close();
      this.event(message);
      return;
    }
    if (message.janus === 'ack' && pending.plugin) return;
    const result = message.plugindata?.data;
    if (message.janus === 'error' || result?.error_code || (pending.plugin && !result)) pending.reject(offline());
    else pending.resolve(message);
  }

  send(janus, payload = {}) {
    if (this.closed || this.socket?.readyState !== 1) return Promise.reject(offline());
    const transaction = token();
    let timer;
    return new Promise((resolve, reject) => {
      this.requests.set(transaction, {resolve, reject, plugin: janus === 'message'});
      timer = setTimeout(() => reject(offline()), 6000);
      this.socket.send(JSON.stringify({janus, apisecret: this.config.secret, transaction, session_id: this.session, ...payload}));
    }).finally(() => { clearTimeout(timer); this.requests.delete(transaction); });
  }

  async attach() {
    return (await this.send('attach', {plugin: 'janus.plugin.videoroom'})).data.id;
  }
  message(handle, body, jsep) {
    return this.send('message', {handle_id: handle, body, jsep});
  }
  async attachFor(peer) {
    const handle = await this.attach();
    if (peer.hub.people.get(peer.uid) !== peer) {
      await this.detach(handle);
      sessionLost();
    }
    return handle;
  }
  async publish(peer, sdp) {
    peer.publisher = await this.attachFor(peer);
    peer.audioMid = sdp.split(/^m=/m).find(section => section.startsWith('audio '))?.match(/^a=mid:([^\s]+)/m)?.[1];
    peer.bitrate = peer.reduced ? 250000 : Math.min(850000, bitrates[peer.room.maxQuality]);
    const result = await this.message(peer.publisher, {request: 'joinandconfigure', ptype: 'publisher',
      room: this.id, pin: this.pin, id: peer.feed, bitrate: peer.bitrate},
    {type: 'offer', sdp, trickle: false});
    peer.privateId = result.plugindata.data.private_id;
    if (!peer.privateId || !result.jsep?.sdp || result.jsep.type !== 'answer') throw offline();
    return result.jsep.sdp;
  }

  async bandwidth(peer) {
    const bitrate = peer.sharing ? bitrates[peer.quality] : peer.reduced ? 250000 :
      Math.min(1800000, bitrates[peer.room.maxQuality]);
    if (bitrate === peer.bitrate) return;
    await this.message(peer.publisher, {request: 'configure', bitrate});
    peer.bitrate = bitrate;
  }

  async mute(peer, muted) {
    if (!peer.audioMid) fail('failed-precondition', 'audio_mid_missing');
    await this.message(this.control, {request: 'moderate', room: this.id, secret: this.secret,
      id: peer.feed, mid: peer.audioMid, mute: muted});
  }

  async visible(peer, feeds) {
    if (!peer.subscriber || !peer.bindings) return;
    const streams = [];
    const visible = new Set(feeds);
    for (const [mid, feed] of Object.entries(peer.bindings)) {
      if (visible.has(feed) !== peer.visible.has(feed)) streams.push({mid, send: visible.has(feed)});
    }
    if (streams.length) await this.message(peer.subscriber, {request: 'configure', streams});
    peer.visible = visible;
  }

  async subscribe(peer, current) {
    if (peer.pending) fail('failed-precondition', 'answer_required');
    if (!current.length) {
      const handle = peer.subscriber;
      if (!handle) return {};
      peer.subscriber = null;
      peer.feeds.clear();
      peer.bindings = null;
      await this.detach(handle);
      return {clear: true};
    }
    // One downlink, regardless of participant count. With autoupdate off,
    // departed feeds are detached by Janus without a competing SDP offer.
    const streams = [];
    const next = new Set();
    for (const other of current) {
      next.add(other.feed);
      if (!peer.feeds.has(other.feed)) streams.push({feed: other.feed});
    }
    const previous = peer.feeds;
    peer.feeds = next;
    if (!streams.length) {
      if (peer.bindings) for (const [mid, feed] of Object.entries(peer.bindings)) {
        if (!next.has(feed)) delete peer.bindings[mid];
      }
      return {};
    }
    const fresh = !peer.subscriber;
    if (fresh) peer.subscriber = await this.attachFor(peer);
    const answer = await this.message(peer.subscriber, fresh ? {request: 'join', ptype: 'subscriber',
      room: this.id, pin: this.pin, private_id: peer.privateId, use_msid: true, autoupdate: false, streams} :
      {request: 'subscribe', streams});
    if (answer.jsep?.type !== 'offer' || !answer.jsep.sdp) throw offline();
    const bindings = {}, audioBindings = {};
    for (const row of answer.plugindata.data.streams) {
      if (row.active === false || !next.has(row.feed_id)) continue;
      if (row.type === 'video') bindings[row.mid] = row.feed_id;
      if (row.type === 'audio') audioBindings[row.mid] = row.feed_id;
    }
    peer.visible = new Set(Object.values(bindings).filter(feed => !previous.has(feed) || peer.visible.has(feed)));
    peer.bindings = bindings;
    peer.pending = token();
    return {offer: answer.jsep.sdp, revision: peer.pending, fresh, bindings, audioBindings};
  }
  async listen(peer, revision, sdp) {
    valid(peer.pending && revision === peer.pending);
    await this.message(peer.subscriber, {request: 'start'}, {type: 'answer', sdp, trickle: false});
    peer.pending = null;
  }
  detach(handle) {
    return this.send('detach', {handle_id: handle});
  }
  async destroy() {
    if (!this.closed && this.control) {
      try {
        await this.message(this.control, {request: 'destroy', room: this.id, secret: this.secret});
        await this.send('destroy');
      } catch (error) { log(error); }
    }
    this.close();
  }
  close() {
    if (this.closed) return;
    this.closed = true;
    clearInterval(this.keep);
    for (const request of this.requests.values()) request.reject(offline());
    this.socket?.close();
    this.event({janus: 'closed'});
  }
}

function validateSdp(sdp, video, subscriber = false) {
  valid(typeof sdp === 'string' && sdp.startsWith('v=0') && sdp.length < 112000 && !sdp.includes('\0'));
  const media = [...sdp.matchAll(/^m=([^\s]+)/gm)].map(match => match[1]);
  valid(media.includes('audio') && media.every(kind => kind === 'audio' || video && kind === 'video'));
  if (!subscriber) valid(media.length === (video ? 2 : 1) && media.includes('video') === video);
}

async function access(ctx, convId, now) {
  valid(segment(convId));
  const {uid} = ctx;
  const chat = await ctx.data(`chats/${convId}`);
  allow(chat && ['group', 'community', 'direct'].includes(chat.kind) && !chat.deletedAt &&
    !convId.startsWith('discussion_') && member(chat.participants, uid) && !member(chat.mutedMembers, uid) &&
    !(chat.restrictedUntil?.[uid] > now) && !(await ctx.get(`chats/${convId}/bans/${uid}`)).exists);
  const profile = await ctx.profile();
  allow(canChat(profile));
  if (chat.kind === 'direct') allow(!standingBlocks(profile, 'calls'));
  else {
    allow(!standingBlocks(profile, 'rooms') && !standingBlocks(profile, 'community'));
    await requirePremium(ctx, now);
  }
  let manage = false;
  let moderator = false;
  let directPeer;
  if (chat.clanId) {
    allow(segment(chat.clanId) && chat.kind === 'group' && profile.clanId === chat.clanId);
    const prefix = `clans/${chat.clanId}`;
    const clan = await ctx.data(prefix);
    const record = await ctx.data(`${prefix}/members/${uid}`);
    allow(clan?.chatId === convId && (!record?.uid || record.uid === uid) &&
      ['leader', 'viceLeader', 'officer', 'member'].includes(record?.role) &&
      (record.role === 'leader') === (clan.leaderUid === uid) && !(await ctx.get(`${prefix}/bans/${uid}`)).exists);
    manage = moderator = record.role !== 'member';
  } else if (chat.kind === 'direct') {
    const peer = chat.participants.find(other => other !== uid);
    allow(chat.participants.length === 2 && uidKey(peer) && peer !== 'orbs-verified-bot');
    directPeer = peer;
    const other = await ctx.data(`users/${peer}`);
    allow(canChat(other) && !standingBlocks(other, 'calls') &&
      !(await ctx.get(`users/${peer}/blocks/${uid}`)).exists && !(await ctx.get(`users/${uid}/blocks/${peer}`)).exists);
  } else {
    const {permits, rank} = sdk('./lib/src/nchat/policy.js');
    manage = permits(chat, uid, 'channels');
    moderator = permits(chat, uid, 'moderate');
    allow(rank(chat, uid) >= (chat.postingPolicy === 'admins' ? 3 : chat.postingPolicy === 'moderators' ? 2 : 1));
  }
  return {chat, manage, moderator, profile, directPeer};
}

async function allowedDirect(ctx, chat, room) {
  if (chat.kind !== 'direct') return true;
  const recipient = chat.participants.find(id => id !== room.creator);
  return member(chat.participants, room.creator) && require('./nchat-privacy.cjs').mayAccess(
    ctx.tx, ctx.db, recipient, room.creator, room.video ? 'videoCallPrivacy' : 'callPrivacy');
}

async function sendReminder(job, room) {
  const {recipientPolicy} = sdk('./lib/src/notifications/center.js');
  const {targetsFor, deliverPush} = sdk('./lib/src/notifications/messageNotifications.js');
  const callback = !!job.callId;
  const policy = await recipientPolicy(job.uid, room.rootId, room.creator);
  if (policy.blocked || !policy.allows(callback || !room.together ? 'direct' : 'group', room.video ? 'video' : 'voice')) return;
  const targets = await targetsFor(job.uid, 'callNotifications');
  if (!targets.length) return;
  const delivery = await deliverPush(targets, (id, locked) => ({...policy.settings, kind: callback ? 'callReminder' : 'roomReminder',
    ...(callback ? {conversationKind: 'direct'} : {roomId: job.roomId}), recipientUid: job.uid,
    updateId: reminderId(callback ? `callback:${job.callId}` : job.eventId ?? job.roomId, job.uid),
    conversationId: room.rootId, callType: room.video ? 'video' : 'voice', preview: String(policy.preview && !locked),
    title: !callback && policy.preview && !locked ? room.title : 'NChat', protected: String(locked),
    body: callback ? (id ? 'Pengingat telepon balik' : 'Callback reminder') :
      job.together ? (id ? 'Temanmu memulai Watch Together' : 'A friend started Watch Together') :
      (id ? 'Panggilan terjadwal dimulai sekarang' : 'Your scheduled call is starting')}), 300000);
  if (delivery.transient) fail('unavailable', 'delivery_failed');
}

function createCallRooms({db, env = process.env, now = Date.now, notify = sendReminder, resolveMedia}) {
  const config = serverConfig(env);
  const policy = roomPolicy(env);
  const together = require('./together.cjs').createTogether({db, now, role, resolve: resolveMedia,
    authorize: (ctx, id) => authorize(ctx, id, true), notify: notifyFriends});
  const rooms = db.collection('nchat_call_rooms');
  const reminders = db.collection('nchat_room_reminders');
  const presence = db.collection('nchat_room_presence');
  const hubs = new Map();
  const devices = new Map();
  const active = id => [...(hubs.get(id)?.people.values() ?? [])].filter(peer => peer.authorized && peer.up && peer.expires > now());
  const reminder = (id, uid) => reminders.doc(reminderId(id, uid));
  const history = (uid, id) => db.doc(`users/${uid}/roomCalls/${id}`);
  const watch = (claims, work) => db.runTransaction(async tx => work(await session(db, tx, claims)), {readOnly: true});

  async function notifyFriends(peer) {
    if (devices.get(peer.uid) !== peer || peer.hub.lastAlert > now() - 300000) return;
    peer.hub.lastAlert = now();
    const sender = (await db.doc(`users/${peer.uid}`).get()).data();
    if (sender?.shareActivity !== true || sender.nchatPrefs?.presence === 'offline' ||
        standingBlocks(sender, 'together') || standingBlocks(sender, 'rooms') || standingBlocks(sender, 'community')) return;
    const friends = await db.collection(`users/${peer.uid}/friends`).where('status', '==', 'accepted').select().get();
    const eventId = token();
    const {mayAccess} = require('./nchat-privacy.cjs');
    for (const {id: uid} of friends.docs) {
      if (devices.get(peer.uid) !== peer) break;
      if (peer.hub.people.has(uid) || !visibleTo(peer.room, uid, now())) continue;
      try {
        const claims = {uid, firebase: {sign_in_provider: 'notification'}};
        const room = await watch(claims, async ctx => {
          const {room} = await authorize(ctx, peer.hub.id, true);
          await ctx.requireFeature('together');
          allow((await ctx.data(`users/${uid}/friends/${peer.uid}`))?.status === 'accepted' &&
            !(await ctx.get(`users/${peer.uid}/blocks/${uid}`)).exists && !(await ctx.get(`users/${uid}/blocks/${peer.uid}`)).exists &&
            await mayAccess(ctx.tx, db, peer.uid, uid, 'watchingPrivacy'));
          return room;
        });
        await notify({uid, eventId, together: true, roomId: peer.hub.id}, {...room, creator: peer.uid});
      } catch (error) {
        if (!['permission-denied', 'not-found'].includes(error.code)) log(error);
      }
    }
  }

  async function finish(uid, historyId, at) {
    await db.runTransaction(async tx => {
      const ref = history(uid, historyId);
      const [before, record] = await tx.getAll(presence.doc(uid), ref);
      if (before.get('historyId') === historyId) tx.delete(before.ref);
      if (record.get('status') === 'ongoing') tx.update(ref, {status: 'ended', endedAt: Timestamp.fromMillis(at)});
    });
  }
  // Janus can report webrtcup between two client heartbeats, even just before
  // a departure. Persist once both the publisher and the authorization are live.
  function record(peer) {
    if (!peer.up || !peer.authorized || peer.recorded || devices.get(peer.uid) !== peer) return peer.recording;
    const {uid, historyId, room} = peer;
    const batch = db.batch();
    batch.create(history(uid, historyId), {convId: room.rootId, roomId: peer.hub.id, title: room.title,
      type: room.video ? 'video' : 'voice', status: 'ongoing', createdAt: stamp(), answeredAt: stamp(), endedAt: null});
    batch.set(presence.doc(uid), {historyId});
    peer.recorded = true;
    peer.recording = batch.commit().catch(error => {
      peer.recorded = false;
      throw error;
    });
    return peer.recording;
  }
  async function leave(peer, reconnect = false) {
    if (devices.get(peer.uid) !== peer) return;
    const {hub} = peer;
    if (hub.together) together.leave(peer);
    devices.delete(peer.uid);
    hub.people.delete(peer.uid);
    hub.byFeed.delete(peer.feed);
    if (hub.spotlight === peer.feed) hub.spotlight = null;
    if (!hub.closing && hub.together && hub.host === peer.uid) {
      hub.host = null;
      const current = active(hub.id);
      const next = current.find(other => other.role === 'coHost') ?? current[0];
      if (next) {
        hub.host = next.uid;
        next.role = 'host';
        next.manualMute = false;
        serialize(hub, () => restrict(next, false)).catch(() => hub.bridge.close());
      }
    }
    if (!hub.closing && hub.stage && ![...hub.people.values()].some(other => other.role === 'host')) {
      serialize(hub, async () => {
        if ([...hub.people.values()].some(other => other.role === 'host')) return;
        for (const other of hub.people.values()) {
          if (!other.manualMute) await restrict(other, false);
        }
        hub.stage = false;
      }).catch(() => hub.bridge.close());
    }
    const jobs = [];
    if (!hub.people.size) {
      hubs.delete(hub.id);
      jobs.push(hub.bridge.destroy());
    } else if (!hub.closing && !hub.bridge.closed) {
      for (const handle of [peer.subscriber, peer.publisher]) {
        if (handle) jobs.push(hub.bridge.detach(handle).catch(() => hub.bridge.close()));
      }
    }
    if (peer.recorded && !reconnect) {
      const at = Math.min(now(), peer.expires);
      jobs.push(Promise.resolve(peer.recording).then(() => finish(peer.uid, peer.historyId, at)));
    } else if (peer.recording) jobs.push(peer.recording);
    await Promise.all(jobs);
  }
  async function closeHub(hub) {
    if (!hub || hub.closing) return;
    hub.closing = true;
    await Promise.all([...hub.people.values()].map(peer => leave(peer)));
  }
  function onEvent(hub, event) {
    const data = event.plugindata?.data;
    if (event.janus === 'closed' || data?.videoroom === 'destroyed') {
      closeHub(hub).catch(log);
      return;
    }
    if (data?.videoroom === 'talking' || data?.videoroom === 'stopped-talking') {
      const peer = hub.byFeed.get(data.id);
      if (peer) peer.speaking = data.videoroom === 'talking';
      return;
    }
    for (const peer of hub.people.values()) {
      if (['hangup', 'detached'].includes(event.janus) && (peer.publisher === event.sender || peer.subscriber === event.sender)) {
        leave(peer).catch(log);
      } else if (event.janus === 'webrtcup' && peer.publisher === event.sender) {
        peer.up = true;
        record(peer)?.catch(log);
      }
    }
  }

  function withPolicy(room, rights) {
    const group = rights.chat.kind !== 'direct';
    return {...room, together: group, maxQuality: group ? policy.maxQuality : 1,
      limit: group ? Math.min(room.limit ?? policy.maxParticipants, policy.maxParticipants) : 2};
  }

  async function authorize(ctx, id, joining = false) {
    valid(isId(id));
    const room = await ctx.data(rooms.doc(id).path);
    if (!room || room.expiresAt && room.expiresAt <= now()) missing();
    const rights = await access(ctx, room.rootId, now());
    allow(visibleTo(room, ctx.uid, now()) && await allowedDirect(ctx, rights.chat, room));
    if (joining && room.startsAt > now()) fail('failed-precondition', 'room_early');
    return {room: withPolicy(room, rights), ...rights};
  }

  async function callbackRoom(ctx, id) {
    valid(segment(id));
    const call = await ctx.data(`calls/${id}`);
    allow(call && call.calleeId === ctx.uid && uidKey(call.callerId));
    const {chat} = await access(ctx, call.chatId, now());
    allow(chat.kind === 'direct' && member(chat.participants, call.callerId));
    return {call, room: {rootId: call.chatId, creator: call.callerId, video: call.type === 'video'}};
  }

  async function checkDirectBusy(ctx) {
    const calls = db.collection('calls').where('participants', 'array-contains', ctx.uid)
      .where('status', '==', 'ongoing').select('callerId', 'callerSeen', 'calleeSeen', 'answeredAt');
    const cutoff = now() - 75000;
    for (const row of (await ctx.tx.get(calls)).docs) {
      const seen = row.get(row.get('callerId') === ctx.uid ? 'callerSeen' : 'calleeSeen') ?? row.get('answeredAt');
      if (seen?.toMillis?.() > cutoff) fail('already-exists', 'room_busy');
    }
  }

  function serialize(hub, work) {
    const task = (hub.commands ?? Promise.resolve()).then(work);
    hub.commands = task.catch(() => {});
    return task;
  }

  function role(peer, rights) {
    if (peer.hub.together) {
      if (peer.hub.host === peer.uid) return 'host';
      return peer.coHost || rights.moderator && !peer.demoted ? 'coHost' : 'member';
    }
    if (peer.room.channel ? rights.manage : peer.room.creator === peer.uid || rights.moderator) return 'host';
    return peer.coHost ? 'coHost' : 'member';
  }

  async function restrict(peer, muted) {
    if (!!peer.restricted === muted) return;
    await peer.hub.bridge.mute(peer, muted);
    peer.restricted = muted;
    if (muted) peer.mic = false;
  }

  async function control(peer, claims, data) {
    const {hub, uid} = peer;
    const rights = await watch(claims, ctx => authorize(ctx, hub.id, true));
    if (devices.get(uid) !== peer || !peer.authorized || !peer.up || peer.expires <= now()) sessionLost();
    peer.role = role(peer, rights);
    if (data.action === 'together') {
      allow(hub.together);
      return together.command(peer, data.operation);
    }
    const {command, enable, feed} = data;
    if (command === 'hand') {
      valid(bool(enable));
      peer.hand = enable;
    } else if (command === 'reaction') {
      valid(['like', 'love', 'applause'].includes(data.reaction));
      if (peer.reactedAt != null && peer.reactedAt > now() - 1000) fail('resource-exhausted', 'room_throttled');
      peer.reactedAt = now();
      peer.reaction = data.reaction;
    } else if (command === 'stage') {
      allow(peer.role === 'host');
      valid(bool(enable));
      if (enable !== !!hub.stage) {
        const targets = [...hub.people.values()].filter(item => item.authorized && item.role === 'member' && !item.manualMute);
        for (const target of targets) {
          try { await restrict(target, enable); }
          catch (error) {
            // Never leave a partial speaker policy running after a failed Janus command.
            hub.bridge.close();
            throw error;
          }
        }
        hub.stage = enable;
      }
    } else {
      allow(peer.role !== 'member');
      valid(bool(enable) && Number.isSafeInteger(feed));
      const target = hub.byFeed.get(feed);
      if (!target?.up || !target.authorized || target.expires <= now()) fail('not-found', 'member_left');
      if (command === 'spotlight') {
        if (enable) hub.spotlight = feed;
        else if (hub.spotlight === feed) hub.spotlight = null;
      } else {
        allow(target !== peer && target.role !== 'host');
        if (command === 'transfer') {
          allow(hub.together && peer.role === 'host' && enable);
          await restrict(target, false);
          if (devices.get(target.uid) !== target || devices.get(uid) !== peer) sessionLost();
          hub.host = target.uid;
          target.manualMute = false;
          target.role = 'host';
          peer.coHost = true;
          peer.role = 'coHost';
        } else if (command === 'kick') {
          allow(hub.together && enable && (peer.role === 'host' || target.role === 'member'));
          await db.runTransaction(async tx => {
            const ctx = await session(db, tx, claims);
            const current = await authorize(ctx, hub.id, true);
            allow(devices.get(uid) === peer && devices.get(target.uid) === target &&
              role(peer, current) !== 'member' && target.uid !== current.room.creator);
            const kicked = Object.fromEntries(Object.entries(current.room.kicked ?? {}).filter(([, until]) => until > now()));
            kicked[target.uid] = now() + 300000;
            ctx.charge('roomKicks', 15);
            await ctx.applyRates();
            tx.update(rooms.doc(hub.id), {kicked});
          });
          await leave(target);
        } else if (command === 'coHost') {
          allow(peer.role === 'host');
          await restrict(target, !enable && !!hub.stage);
          target.manualMute = false;
          target.coHost = enable;
          target.demoted = !enable;
          target.role = enable ? 'coHost' : 'member';
        } else {
          valid(command === 'mute');
          allow(target.role === 'member');
          await restrict(target, enable);
          target.manualMute = enable;
          if (enable) hub.muted.add(target.uid);
          else hub.muted.delete(target.uid);
          if (!enable) target.hand = false;
        }
      }
    }
    return {};
  }

  function state(peer) {
    return {role: peer.role, hand: !!peer.hand, restricted: !!peer.restricted,
      reaction: peer.reactedAt > now() - 4500 ? peer.reaction : null};
  }

  async function join(claims, data, room, profile) {
    validateSdp(data.sdp, videoEnabled(room));
    valid(isId(data.device) && bool(data.reduced));
    if (!config || room.together && !policy.measured) fail('failed-precondition', 'sfu_not_configured');
    const {uid} = claims;
    const old = devices.get(uid);
    const id = data.id;
    const sameDevice = old?.device === data.device && old?.claims.auth_time === claims.auth_time &&
      old.claims.sessionKey === claims.sessionKey;
    const reconnect = sameDevice && old.recorded && old.hub.id === id && old.expires > now();
    if (old) {
      if (!sameDevice && old.expires > now()) fail('already-exists', 'room_busy');
      await leave(old, reconnect);
      if (devices.has(uid)) {
        if (reconnect) await finish(uid, old.historyId, now());
        fail('already-exists', 'room_busy');
      }
    }
    let hub = hubs.get(id);
    if (!hub) {
      if (room.together && [...hubs.values()].filter(item => item.together).length >= policy.maxConcurrent) {
        if (reconnect) await finish(uid, old.historyId, now());
        fail('resource-exhausted', 'room_limit');
      }
      hub = {id, together: room.together, people: new Map(), byFeed: new Map(), muted: new Set(),
        bridge: new VideoRoom(config, event => onEvent(hub, event))};
      hubs.set(id, hub);
      hub.ready = hub.bridge.open(room).then(() => room.together && together.restore(hub));
    }
    if (hub.people.size >= room.limit) {
      if (reconnect) await finish(uid, old.historyId, now());
      fail('resource-exhausted', 'room_full');
    }
    const name = [profile.displayName, profile.nickname, profile.username].find(value => text(value, 100) && value.trim()) ?? uid;
    const peer = {uid, hub, name, room, convId: room.rootId, clanId: profile.clanId, device: data.device,
      reduced: data.reduced, ticket: token(), rotateAt: now() + ticketLifetime,
      coHost: reconnect && old.coHost, demoted: reconnect && old.demoted, manualMute: hub.muted.has(uid),
      historyId: reconnect ? old.historyId : token(), recorded: !!reconnect,
      feed: randomInt(1, 2 ** 46),
      claims, expires: now() + ttl, connectedBy: now() + ttl, mic: false, camera: false, feeds: new Set()};
    devices.set(uid, peer);
    hub.people.set(uid, peer);
    hub.byFeed.set(peer.feed, peer);
    try {
      await hub.ready;
      if (devices.get(uid) !== peer) sessionLost();
      await watch(claims, async ctx => {
        for (const other of hub.people.values()) {
          if (other.uid === uid) continue;
          allow(!(await ctx.get(`users/${uid}/blocks/${other.uid}`)).exists &&
            !(await ctx.get(`users/${other.uid}/blocks/${uid}`)).exists);
        }
      });
      if (devices.get(uid) !== peer) sessionLost();
      const answer = await hub.bridge.publish(peer, data.sdp);
      await serialize(hub, async () => {
        const rights = await watch(claims, async ctx => {
          const current = await authorize(ctx, id, true);
          await checkDirectBusy(ctx);
          return current;
        });
        if (devices.get(uid) !== peer) sessionLost();
        if (hub.together && !hub.host) hub.host = uid;
        peer.role = role(peer, rights);
        peer.directPeer = rights.directPeer;
        if (peer.role === 'member' && (hub.stage || peer.manualMute)) await restrict(peer, true);
        if (devices.get(uid) !== peer) sessionLost();
        peer.authorized = true;
      });
      await record(peer);
      if (devices.get(uid) !== peer) sessionLost();
      return {ticket: peer.ticket, answer, feed: peer.feed, ...state(peer)};
    } catch (error) {
      await leave(peer);
      throw error;
    }
  }

  async function signal(claims, data) {
    const {uid} = claims;
    const peer = devices.get(uid);
    if (!peer || peer.hub.id !== data.id || !isId(data.ticket) ||
        !(peer.ticket === data.ticket && (!peer.room.together || peer.rotateAt + ttl > now()) ||
          peer.previousTicket === data.ticket && peer.previousUntil > now()) ||
        peer.claims.auth_time !== claims.auth_time || peer.claims.sessionKey !== claims.sessionKey) sessionLost();
    if (data.action === 'leave') { await leave(peer); return {}; }
    if (peer.expires <= now()) sessionLost();
    if (!peer.window || peer.window.until <= now()) peer.window = {until: now() + 10000, count: 0};
    if (++peer.window.count > 65) fail('resource-exhausted', 'room_throttled');
    if (data.action === 'control' || data.action === 'together') {
      if (peer.controlling) fail('aborted', 'signal_busy');
      peer.controlling = true;
      try {
        if (data.action === 'together' && data.operation?.command === 'ready') return await control(peer, claims, data);
        return await serialize(peer.hub, () => control(peer, claims, data));
      }
      finally { peer.controlling = false; }
    }
    if (peer.busy) fail('aborted', 'signal_busy');
    peer.busy = true;
    try {
      const rights = await watch(claims, ctx => authorize(ctx, data.id, true));
      const {room} = rights;
      if (devices.get(uid) !== peer) sessionLost();
      if (peer.hub.together && !peer.hub.host && peer.up) peer.hub.host = uid;
      if (peer.role === 'host' && role(peer, rights) !== 'host') sessionLost();
      peer.role = role(peer, rights);
      if (!peer.up && peer.connectedBy <= now()) sessionLost();
      peer.expires = now() + ttl;
      peer.claims = claims;
      const {bridge} = peer.hub;
      if (data.action === 'listen') {
        validateSdp(data.sdp, videoEnabled(room), true);
        await bridge.listen(peer, data.revision, data.sdp);
        return {};
      }
      valid(data.action === 'sync' && bool(data.mic) && bool(data.camera) && bool(data.sharing) &&
        (videoEnabled(room) || !data.camera) && (!data.sharing || room.together && !data.camera) &&
        bool(data.paused ?? false) && bool(data.deafened ?? false) && integer(data.quality ?? 1, 0, 4));
      peer.deafened = data.deafened ?? false;
      peer.mic = data.mic && !peer.restricted && !peer.deafened;
      peer.camera = data.camera;
      peer.sharing = data.sharing;
      peer.paused = peer.sharing && data.paused === true;
      peer.quality = Math.min(peer.reduced ? 0 : room.maxQuality, data.quality ?? 1);
      if (room.together) await bridge.bandwidth(peer);
      await record(peer);
      const roster = active(data.id).filter(other => other !== peer);
      await groupPulse(db, peer, roster, rights.chat.kind !== 'direct', now());
      const canWatch = room.together && !standingBlocks(rights.profile, 'together');
      if (canWatch) await together.pulse(peer);
      else if (room.together) together.leave(peer);
      const subscription = await bridge.subscribe(peer, roster);
      if (videoEnabled(room) && !subscription.offer && data.visible !== undefined) {
        valid(Array.isArray(data.visible) && data.visible.length <= room.limit && data.visible.every(Number.isSafeInteger));
        await bridge.visible(peer, data.visible);
      }
      if (devices.get(uid) !== peer) sessionLost();
      if (room.together && peer.rotateAt <= now()) {
        peer.previousTicket = peer.ticket;
        peer.previousUntil = now() + 15000;
        peer.ticket = token();
        peer.rotateAt = now() + ticketLifetime;
      }
      return {...subscription, active: !!peer.up, ...state(peer), stage: !!peer.hub.stage,
        ...(peer.previousTicket === data.ticket ? {ticket: peer.ticket} : {}), speaking: !!peer.speaking && peer.mic,
        togetherState: canWatch ? together.state(peer) : null,
        spotlight: peer.hub.spotlight ?? null, participants: roster.map(other => ({
        ...state(other), feed: other.feed, uid: other.uid, name: other.name, mic: other.mic, camera: other.camera,
        sharing: !!other.sharing, speaking: !!other.speaking && other.mic,
        quality: other.quality ?? 0, paused: !!other.paused, deafened: !!other.deafened,
      }))};
    } catch (error) {
      await leave(peer);
      throw error;
    } finally { peer.busy = false; }
  }

  function describe(id, room, uid, rights, remind) {
    const host = room.creator === uid || room.channel && rights.manage;
    const {together, limit, maxQuality} = withPolicy(room, rights);
    return {id, convId: room.rootId, title: room.title, video: room.video, channel: room.channel,
      host, creatorId: room.creator, together, limit, maxQuality, private: !!room.private, wallpaper: room.wallpaper ?? 'default',
      ...(host && room.private ? {invitees: room.invitees} : {}),
      ...(room.watchSeed && !standingBlocks(rights.profile, 'together') ? {watchSeed: room.watchSeed} : {}),
      startsAt: room.startsAt, expiresAt: room.expiresAt, remind, count: active(id).length,
      close: (room.channel ? rights.manage : rights.moderator || room.creator === uid)};
  }

  async function run(request) {
    const {auth, data} = request;
    const claims = auth?.token;
    const uid = identity(claims);
    allow(auth.uid === uid && claims.firebase.sign_in_provider !== 'anonymous' && data.owner === uid);
    const {action, id} = data;
    if (['sync', 'listen', 'leave', 'control', 'together'].includes(action)) return signal(claims, data);
    const result = await db.runTransaction(async tx => {
      const ctx = await session(db, tx, claims);
      allow(await ctx.chat());
      if (action === 'premium') {
        await requirePremium(ctx, now());
        return {active: true, maxQuality: bitrates.length - 1};
      }
      if (action === 'callback') {
        const {call} = await callbackRoom(ctx, id);
        const ref = reminder(`callback:${id}`, uid);
        const existing = await tx.get(ref);
        if (existing.exists) return {};
        allow(call.status === 'ringing' && call.createdAt?.toMillis?.() > now() - 45000);
        ctx.charge('callReminders', 8);
        await ctx.applyRates();
        tx.create(ref, {uid, callId: id, dueAt: now() + 900000});
        return {};
      }
      if (action === 'list' || action === 'create') {
        const rights = await access(ctx, data.convId, now());
        const query = rooms.where('rootId', '==', data.convId);
        const rows = (await tx.get(query)).docs.filter(row => !row.get('expiresAt') || row.get('expiresAt') > now());
        if (action === 'list') {
          const entries = [];
          for (const row of rows) {
            const room = row.data();
            if (!visibleTo(room, uid, now()) || !await allowedDirect(ctx, rights.chat, room)) continue;
            const remind = !!room.startsAt && (await ctx.get(reminder(row.id, uid).path)).exists;
            entries.push(describe(row.id, room, uid, rights, remind));
          }
          const group = rights.chat.kind !== 'direct';
          return {rooms: entries, serverTime: now(), manage: rights.manage, together: group,
            maxParticipants: group ? policy.maxParticipants : 2, maxQuality: group ? policy.maxQuality : 1,
            canCreate: !group || policy.measured && (!policy.moderatorsOnly || rights.moderator || rights.manage),
            enabled: !!config && (!group || policy.measured)};
        }
        if (rights.chat.kind !== 'direct') {
          if (!policy.measured) fail('failed-precondition', 'sfu_not_configured');
          if (policy.moderatorsOnly) allow(rights.moderator || rights.manage);
        }
        valid(bool(data.video) && bool(data.channel) && text(data.title, 64) && data.title.trim().length &&
          !/[\r\n\t]/u.test(data.title) && integer(data.startsAt, 0, now() + 366 * day));
        if (data.channel) allow(rights.manage && !data.video && !data.startsAt);
        if (data.startsAt && data.startsAt <= now()) fail('invalid-argument', 'room_past');
        if (rows.length >= 48 || (!rights.manage && rows.filter(row => row.get('creator') === uid).length >= 6)) {
          fail('resource-exhausted', 'room_limit');
        }
        const ref = rooms.doc(token());
        const settings = await options(ctx, data, rights, policy);
        const room = {rootId: data.convId, creator: uid, title: data.title.trim(), video: data.video, channel: data.channel,
          ...settings, createdAt: stamp(), startsAt: data.startsAt,
          expiresAt: data.channel ? null : data.startsAt ? data.startsAt + day : now() + (settings.private ? 8 * 3600000 : 7 * day)};
        allow(await allowedDirect(ctx, rights.chat, room));
        ctx.charge('roomCreates', 8);
        await ctx.applyRates();
        tx.create(ref, room);
        if (room.startsAt) tx.create(reminder(ref.id, uid), {uid, roomId: ref.id, dueAt: room.startsAt});
        return describe(ref.id, room, uid, rights, !!room.startsAt);
      }
      const rights = await authorize(ctx, id, action === 'join' || action === 'ice');
      const {room} = rights;
      if (action === 'ice') {
        allow(room.together && policy.measured);
        ctx.charge('roomIce', 30);
        await ctx.applyRates();
        return policy.ice(uid, now());
      }
      if (action === 'invite') {
        allow(room.private && (room.creator === uid || room.channel && rights.manage));
        const invitees = await inviteList(ctx, rights.chat, room, data.invitees);
        ctx.charge('roomInvites', 15);
        await ctx.applyRates();
        tx.update(rooms.doc(id), {invitees});
        return {};
      }
      if (action === 'resolve') return {convId: room.rootId};
      if (action === 'close') {
        allow(room.channel ? rights.manage : room.creator === uid || rights.moderator);
        tx.delete(rooms.doc(id));
        tx.delete(db.doc(`nchat_together/${id}`));
        return {};
      }
      if (action === 'remind') {
        valid(bool(data.enable) && room.startsAt > now());
        if (data.enable) tx.set(reminder(id, uid), {uid, roomId: id, dueAt: room.startsAt});
        else tx.delete(reminder(id, uid));
        return {};
      }
      valid(action === 'join');
      await checkDirectBusy(ctx);
      ctx.charge('roomJoins', 12);
      await ctx.applyRates();
      return rights;
    }, {readOnly: action === 'list' || action === 'resolve' || action === 'premium'});
    if (action === 'join') return join(claims, data, result.room, result.profile);
    if (action === 'close') await closeHub(hubs.get(id));
    return result;
  }

  async function deliver(row) {
    const job = row.data();
    const claims = {uid: job.uid, firebase: {sign_in_provider: 'notification'}};
    try {
      if (job.callId) {
        const {call, room} = await watch(claims, ctx => callbackRoom(ctx, job.callId));
        if (job.dueAt > now() - 300000 && !call.answeredAt && ['missed', 'cancelled', 'declined'].includes(call.status)) {
          await notify(job, room);
        }
      } else {
        const {room} = await watch(claims, ctx => authorize(ctx, job.roomId));
        if (room.startsAt > now() - 300000 && (await row.ref.get()).exists) await notify(job, room);
      }
    } catch (error) {
      if (!['permission-denied', 'not-found'].includes(error.code)) {
        log(error);
        const attempts = (job.attempts ?? 0) + 1;
        if (attempts < 4) {
          await row.ref.update({attempts, dueAt: now() + attempts * 15000});
          return;
        }
      }
    }
    await row.ref.delete();
  }
  async function maintain() {
    await together.maintain();
    const due = await reminders.where('dueAt', '<=', now()).limit(24).get();
    await Promise.all(due.docs.map(deliver));
    const expired = await rooms.where('expiresAt', '>', 0).where('expiresAt', '<=', now()).limit(32).get();
    if (!expired.empty) {
      const batch = db.batch();
      for (const row of expired.docs) {
        batch.delete(row.ref);
        batch.delete(db.doc(`nchat_together/${row.id}`));
      }
      await batch.commit();
    }
  }
  function start() {
    let stopped = false, timer;
    presence.get().then(result => Promise.all(result.docs.map(row => {
      if (devices.get(row.id)?.historyId !== row.get('historyId')) return finish(row.id, row.get('historyId'), now());
    }))).catch(log);
    async function poll() {
      try { await maintain(); } catch (error) { log(error); }
      if (!stopped) timer = setTimeout(poll, 12000).unref();
    }
    poll();
    const sweep = setInterval(() => {
      for (const peer of devices.values()) if (peer.expires <= now()) leave(peer).catch(log);
    }, 3000).unref();
    const unsubscribe = db.onChange(paths => {
      for (const peer of devices.values()) {
        const {uid, hub, convId, clanId} = peer;
        for (const path of paths) {
          if (path.startsWith(`users/${uid}/blocks/`) && hub.people.has(path.split('/')[3])) {
            db.doc(path).get().then(row => row.exists && leave(peer)).catch(log);
          }
        }
        if (!paths.some(path => path === '*' || path === `users/${uid}` || path === `nchat_call_rooms/${hub.id}` ||
          path === `chats/${convId}` || path === `chats/${convId}/bans/${uid}` || path === `nchat_security/${uid}` ||
          path === `entitlements/${uid}` || (peer.directPeer && path === `users/${peer.directPeer}`) ||
          clanId && (path === `clans/${clanId}` || path === `clans/${clanId}/members/${uid}` ||
            path === `clans/${clanId}/bans/${uid}`))) continue;
        const check = paths.includes(`nchat_security/${uid}`) ?
          require('./nchat-security.cjs').checkNChatSession(peer.claims) : Promise.resolve();
        check.then(() => watch(peer.claims, ctx => authorize(ctx, hub.id, true))).then(rights => {
          if (hub.together && standingBlocks(rights.profile, 'together')) together.leave(peer);
        }).catch(() => leave(peer)).catch(log);
      }
    });
    return () => {
      stopped = true;
      clearTimeout(timer);
      clearInterval(sweep);
      unsubscribe();
      for (const hub of hubs.values()) closeHub(hub).catch(log);
    };
  }
  return {run, start, maintain, busy: uid => devices.get(uid)?.expires > now()};
}

let handler;
function service(catalog) {
  if (handler) return handler;
  const db = sdk('./lib/src/core/firebase.js').db;
  return handler = createCallRooms({db, resolveMedia: async ({contentId, unitId}) => {
    catalog ??= require('./content_engine/index.cjs').contentService(db);
    const input = {action: 'resolve', id: contentId, unitId};
    return (await catalog.read(input, AbortSignal.timeout(10000))).result;
  }});
}
module.exports = {createCallRooms, nchatCallRoom: {
  run: request => service().run(request), start: catalog => service(catalog).start(), busy: uid => handler?.busy(uid) ?? false,
}};
