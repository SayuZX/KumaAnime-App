'use strict';

const {createHash} = require('node:crypto');
const {allow, bool, exact, fail, https, identity, integer, map, session, valid} = require('./nova-access-common.cjs');
const {requirePremium} = require('./together-access.cjs');
const {validMedia} = require('./content_engine/party.cjs');
const {rulePath} = require('./content_engine/request-matches.cjs');
const {togetherActivity} = require('./progression-activity.cjs');

const day = 86_400_000;
const maxQueue = 24;
const maxHistory = 32;
const maxPosition = day;
const empty = {current: null, revision: 0, playing: false, position: 0, anchor: 0, speed: 1, duration: 0,
  queue: [], history: []};
const fields = {
  select: ['revision', 'contentId', 'unitId'], enqueue: ['contentId', 'unitId'], vote: ['key'], remove: ['key'],
  advance: ['revision'], ready: ['revision', 'enable'], buffer: ['revision', 'enable'],
  play: ['revision', 'position', 'countdown'], pause: ['revision', 'position'], seek: ['revision', 'position'],
  speed: ['revision', 'speed'], end: ['revision'], history: [],
};
const forEveryone = new Set(['enqueue', 'vote', 'ready', 'buffer', 'history']);
const media = ({contentId, unitId}) => ({contentId, unitId});
const live = (peer, at) => peer.authorized && peer.up && peer.expires > at && peer.hub.people.get(peer.uid) === peer;
const positionAt = (clock, at) => Math.min(maxPosition, clock.position + (clock.playing ?
  Math.floor(Math.max(0, at - clock.anchor) * clock.speed) : 0));
const byVotes = (a, b) => b.voters.length - a.voters.length;
const ordered = queue => queue.length > 1 ? queue.toSorted(byVotes) : queue;

function validate(data, clock) {
  valid(map(data) && typeof data.command === 'string' && Object.hasOwn(fields, data.command));
  const keys = fields[data.command];
  valid(exact(data, ['command', ...keys]));
  if (keys.includes('revision')) {
    valid(integer(data.revision, 0, Number.MAX_SAFE_INTEGER));
    if (data.revision !== clock.revision) fail('aborted', 'together_stale');
    if (data.command !== 'select' && data.command !== 'advance' && !clock.current) {
      fail('failed-precondition', 'together_empty');
    }
  }
  if (keys.includes('position')) valid(integer(data.position, 0, maxPosition));
  if (keys.includes('enable')) valid(bool(data.enable));
  if (keys.includes('key')) valid(typeof data.key === 'string' && /^[\w-]{43}$/.test(data.key));
  if (data.command === 'play') valid(integer(data.countdown, 0, 10));
  if (data.command === 'speed') valid(Number.isFinite(data.speed) && data.speed >= 0.5 && data.speed <= 2);
  if (data.command === 'select' || data.command === 'enqueue') {
    valid(validMedia(data));
    const key = createHash('sha256').update(JSON.stringify([data.contentId, data.unitId])).digest('base64url');
    if (data.command === 'enqueue') {
      if (clock.current?.key === key || clock.queue.some(item => item.key === key)) fail('already-exists', 'together_duplicate');
      if (clock.queue.length >= maxQueue) fail('resource-exhausted', 'together_full');
    }
    return {...media(data), key};
  }
  if (data.command === 'advance') {
    if (!clock.queue.length) fail('failed-precondition', 'together_empty');
    const {contentId, unitId, key} = ordered(clock.queue)[0];
    return {contentId, unitId, key};
  }
  if (data.command === 'ready' && data.enable) return clock.current;
}

function mutate(clock, uid, data, selection, duration, at) {
  const {command, position, key} = data;
  const {queue, history} = clock;
  const revision = clock.revision + 1;
  switch (command) {
    case 'select':
    case 'advance':
      return {...empty, revision, current: selection, duration, queue: queue.filter(item => item.key !== selection.key),
        history: [{...media(selection), at}, ...history.slice(0, maxHistory - 1)]};
    case 'end': return {...empty, revision, queue, history};
    case 'enqueue': return {...clock, queue: [...queue, {...selection, voters: [uid]}]};
    case 'vote':
    case 'remove': {
      const item = queue.find(row => row.key === key);
      if (!item) fail('not-found', 'together_unknown');
      if (command === 'remove') return {...clock, queue: queue.filter(row => row !== item)};
      const voters = item.voters.includes(uid) ? item.voters.filter(id => id !== uid) : [...item.voters, uid];
      if (voters.length > 256) fail('resource-exhausted', 'together_full');
      return {...clock, queue: queue.map(row => row === item ? {...item, voters} : row)};
    }
    case 'play': return {...clock, revision, position, playing: true, anchor: at + data.countdown * 1000};
    case 'pause': return {...clock, revision, position, playing: false, anchor: 0};
    case 'seek': return {...clock, revision, position, anchor: Math.max(clock.anchor, at)};
    case 'speed': return {...clock, revision, speed: data.speed, position: positionAt(clock, at), anchor: Math.max(clock.anchor, at)};
  }
}

function clearPresence(peer) {
  delete peer.together;
}

function clockFor(hub, at) {
  if (hub.clock.expiresAt <= at) {
    for (const other of hub.people.values()) clearPresence(other);
    hub.clock = {...empty, revision: hub.clock.revision + 1};
  }
  return hub.clock;
}

function state(peer, at) {
  const {hub, uid} = peer;
  const {current, revision, queue, speed, playing, anchor} = clockFor(hub, at);
  const ready = [], buffering = [];
  if (current) {
    for (const other of hub.people.values()) {
      if (other.together?.until > at && live(other, at)) {
        ready.push(other.uid);
        if (other.together.buffering) buffering.push(other.uid);
      }
    }
  }
  return {serverTime: at, revision, current, position: positionAt(hub.clock, at), playing,
    startsAt: playing && anchor > at ? anchor : 0, speed, ready, buffering,
    queue: ordered(queue).map(({contentId, unitId, key, voters}) =>
      ({contentId, unitId, key, votes: voters.length, voted: voters.includes(uid)}))};
}

const millis = date => typeof date === 'number' ? date : Date.parse(date);
function validity(row, at) {
  if (row.playable === false || row.encrypted === true || row.drm != null && row.drm !== false ||
      row.release != null && !(millis(row.release) <= at)) return 0;
  return row.expiresAt == null ? Number.MAX_SAFE_INTEGER : millis(row.expiresAt);
}

// The content engine has already checked the provider allowlist, stream licence,
// playable flag and DRM. Keep only timing bounds; never persist or share its URLs.
function bounds(unit, selection, at) {
  allow(unit?.id === selection.unitId && unit.provider === selection.contentId.split(':', 1)[0] &&
    Array.isArray(unit.sources) && unit.sources.length > 0);
  let last = 0;
  for (const source of unit.sources) {
    const until = validity(source, at);
    if (until > last && source.provider === unit.provider && source.license?.trim() &&
        ['mp4', 'webm', 'hls', 'dash'].includes(source.format) && https(source.url, 4096)) last = until;
  }
  const until = Math.min(validity(unit, at), last);
  allow(until > at);
  const duration = Math.round(unit.durationSeconds * 1000);
  return {until, duration: integer(duration, 1, maxPosition) ? duration : 0};
}

function createTogether({db, now = Date.now, resolve, notify, authorize, role}) {
  const clocks = db.collection('nchat_together');
  const record = hub => clocks.doc(hub.id);

  async function restore(hub) {
    const saved = (await record(hub).get()).data();
    hub.clock = saved?.expiresAt > now() ? saved : empty;
  }

  async function maintain() {
    await db.runTransaction(async tx => {
      const expired = await tx.get(clocks.where('expiresAt', '<=', now()).select().limit(32));
      for (const row of expired.docs) tx.delete(row.ref);
    });
  }

  async function access(tx, peer, command) {
    allow(live(peer, now()) && identity(peer.claims) === peer.uid);
    const ctx = await session(db, tx, peer.claims);
    const profile = await ctx.profile();
    allow(await ctx.chat() && !profile.deletedAt && (!profile.uid || profile.uid === peer.uid));
    await ctx.requireFeature('together');
    await requirePremium(ctx, now());
    const rights = await authorize(ctx, peer.hub.id);
    allow(rights.room.rootId === peer.room.rootId && ['group', 'community'].includes(rights.chat.kind) && live(peer, now()));
    if (command && !forEveryone.has(command)) allow(['host', 'coHost'].includes(role(peer, rights)));
    return ctx;
  }

  function check(peer, data, clock) {
    allow(live(peer, now()));
    if (!forEveryone.has(data.command)) allow(peer.role === 'host' || peer.role === 'coHost');
    const current = clockFor(peer.hub, now());
    // Readiness may resolve concurrently with a vote, but never with a
    // different episode, seek, pause or other clock discontinuity.
    if (data.command === 'ready' ? current.revision !== clock.revision : current !== clock) fail('aborted', 'together_stale');
  }

  async function command(peer, data) {
    const {hub, uid} = peer;
    const clock = clockFor(hub, now());
    const selection = validate(data, clock);
    const op = data.command;
    check(peer, data, clock);
    const charge = ctx => {
      ctx.charge('together', 90);
      if (selection) ctx.charge('togetherResolve', 20);
      if (op === 'select' || op === 'advance') ctx.charge('togetherSelect', 8);
      return ctx.applyRates();
    };
    // Charge before contacting a provider (including failures). The room may
    // have closed or the caller may have lost their role while waiting for it.
    let rights;
    if (selection) {
      await db.runTransaction(async tx => charge(await access(tx, peer, op)));
      check(peer, data, clock);
      const resolved = await resolve(media(selection));
      check(peer, data, clock);
      rights = bounds(resolved, selection, now());
    }
    const next = await db.runTransaction(async tx => {
      const ctx = await access(tx, peer, op);
      if (!selection) await charge(ctx);
      else {
        const rule = await ctx.data(rulePath(selection.contentId));
        if (rule?.status === 'active' && (rule.hidden || rule.duplicateOf)) fail('not-found', 'unavailable_item');
      }
      check(peer, data, clock);
      const at = now();
      if (rights) allow(rights.until > at);
      if (op === 'buffer') allow(peer.together?.until > at);
      if (op === 'history' || op === 'ready' || op === 'buffer') return;
      const updated = mutate(clock, uid, data, selection, rights?.duration, at);
      updated.expiresAt = Math.min(at + 7 * day, peer.room.expiresAt || Infinity);
      tx.set(record(hub), updated);
      return updated;
    });
    if (next) {
      hub.clock = next;
      if (next.current !== clock.current) {
        for (const other of hub.people.values()) clearPresence(other);
      }
    } else if (op === 'ready') {
      if (data.enable && live(peer, now())) peer.together = {until: rights.until, buffering: false};
      else clearPresence(peer);
    } else if (op === 'buffer' && peer.together) {
      peer.together.buffering = data.enable;
      if (data.enable) delete peer.together.sample;
    }
    if (op === 'select' || op === 'advance') {
      // A push failure must not roll back a visible selection or block sync.
      notify(peer, next.current).catch(error => console.error('nova_together_notification', error.code ?? error.name));
    }
    const result = state(peer, now());
    if (op === 'history') result.history = clock.history;
    return result;
  }

  // Only credit the intersection of two independently observed SFU heartbeat
  // intervals on the same uninterrupted server clock. A client-reported seek,
  // readiness flag or playback position cannot contribute elapsed time.
  async function pulse(peer) {
    const presence = peer.together;
    if (!presence) return;
    const at = now();
    const clock = clockFor(peer.hub, at);
    const {people} = peer.hub;
    if (!live(peer, at) || presence.buffering || at >= presence.until || !clock.playing ||
        at < clock.anchor || !clock.duration || positionAt(clock, at) >= clock.duration) {
      delete presence.sample;
      return;
    }
    const sample = presence.sample;
    if (sample?.revision !== clock.revision || at < sample.last || at - sample.last > 7500) {
      presence.sample = {revision: clock.revision, first: at, last: at, through: at};
      return;
    }
    sample.last = at;
    if (at - sample.through < 15000) return;
    for (const other of people.values()) {
      if (other === peer || !live(other, at) || !(other.together?.until > at)) continue;
      const witness = other.together.sample;
      if (witness?.revision !== clock.revision || at - witness.last > 7500) continue;
      const from = Math.max(sample.through, witness.first);
      const until = Math.min(sample.last, witness.last);
      if (until - from < 15000) continue;
      try {
        await db.runTransaction(async tx => {
          const ctx = await access(tx, peer);
          await access(tx, other);
          if (peer.hub.clock.revision !== clock.revision || peer.together?.sample !== sample ||
              other.together?.sample !== witness) return;
          await togetherActivity(ctx, from, until);
        });
      } catch (error) {
        // A participant losing watch access must not disconnect another's call.
        if (!['permission-denied', 'not-found', 'unauthenticated'].includes(error.code)) throw error;
      }
      sample.through = until;
      return;
    }
  }

  return {restore, maintain, command, state: peer => state(peer, now()), leave: clearPresence, pulse};
}

module.exports = {createTogether};
