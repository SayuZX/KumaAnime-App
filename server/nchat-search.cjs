'use strict';

const {createRequire} = require('node:module');
const {resolve} = require('node:path');
const {allow, valid, session, identity, member, segment, uidKey, only, list, text, integer, timestamp, Timestamp, pick} = require('./nova-access-common.cjs');
const {participant} = require('./nova-access-reads.cjs');
const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
const batch = 32;
const page = 24;
const kinds = new Set(['messages', 'media', 'files', 'links', 'audio']);
const media = new Set(['image', 'video', 'gif', 'sticker']);
const links = /(?:https?:\/\/|www\.)\S+/i;
const millis = value => value instanceof Timestamp ? value.toMillis() : typeof value === 'number' ? value : Date.parse(value);

async function visibleRoom(ctx, id) {
  const room = await ctx.data(`chats/${id}`);
  if (!participant(room, ctx.uid) || room.kind === 'support' || id.startsWith('support_') || member(room.hiddenFor, ctx.uid)) return;
  if ((room.kind ?? 'direct') === 'direct') {
    const peer = room.participants.find(who => who !== ctx.uid);
    if (!uidKey(peer) || (await ctx.get(`users/${ctx.uid}/blocks/${peer}`)).exists) return;
  }
  return room;
}

function hit(ctx, id, room, doc, data) {
  if (!doc.exists) return;
  const msg = doc.data();
  const at = millis(msg.createdAt);
  if (msg.deleted || member(msg.hiddenFor, ctx.uid) || !Number.isFinite(at) ||
      at <= millis(room.clearedAt?.[ctx.uid]) || millis(msg.expiresAt) <= Date.now() ||
      at < data.from || at >= data.until) return;
  const body = [msg.text, msg.fileName, msg.poll?.question, msg.checklist?.title, msg.share?.title].filter(v => typeof v === 'string' && v);
  if ((data.kind === 'media' && !media.has(msg.type)) || (data.kind === 'files' && msg.type !== 'file') ||
      (data.kind === 'audio' && msg.type !== 'audio') || (data.kind === 'links' && !links.test(msg.text)) ||
      (data.term && !body.some(s => s.toLowerCase().includes(data.term)))) return;
  const result = {room: id, id: doc.id, type: msg.type, senderId: msg.senderId, text: body.join(' · '), createdAt: new Date(at).toISOString()};
  if (Number.isFinite(millis(msg.expiresAt))) result.expiresAt = new Date(millis(msg.expiresAt)).toISOString();
  return result;
}

// Cursors include nanoseconds and id. Equal timestamps and empty pages (e.g.
// all messages hidden) must not skip the rest of a history or repeat a row.
async function messages(ctx, data) {
  const {rooms, cursor} = data;
  valid(kinds.has(data.kind) && list(rooms, batch) && rooms.length && rooms.every(segment));
  valid(!cursor || (only(cursor, ['room', 'at', 'id']) && integer(cursor.room, 0, rooms.length - 1) &&
    (cursor.at ? segment(cursor.id) && timestamp(cursor.at) : !cursor.id)));
  const hits = [];
  let budget = 192;
  for (let i = cursor?.room ?? 0; i < rooms.length; i++) {
    const id = rooms[i];
    const room = await visibleRoom(ctx, id);
    if (!room) continue;
    let q = ctx.db.collection(`chats/${id}/messages`).orderBy('createdAt', 'desc').orderBy('__name__', 'desc');
    if (data.from !== undefined) q = q.where('createdAt', '>=', Timestamp.fromMillis(data.from));
    if (data.until !== undefined) q = q.where('createdAt', '<', Timestamp.fromMillis(data.until));
    if (cursor?.at && i === cursor.room) q = q.startAfter(timestamp(cursor.at), cursor.id);
    const rows = (await ctx.tx.get(q.limit(budget + 1))).docs;
    for (const [j, doc] of rows.entries()) {
      const result = hit(ctx, id, room, doc, data);
      if (result) hits.push(result);
      if (--budget && hits.length < page) continue;
      if (j + 1 < rows.length) {
        const time = doc.get('createdAt');
        return {hits, next: {room: i, at: {$time: [time.seconds, time.nanoseconds]}, id: doc.id}};
      }
      return {hits, next: i + 1 < rooms.length ? {room: i + 1} : null};
    }
  }
  return {hits};
}

async function saved(ctx, data) {
  valid(list(data.refs, page));
  const hits = [];
  for (const path of data.refs) {
    valid(typeof path === 'string');
    const parts = path.split('/');
    valid(parts.length === 2 && parts.every(segment));
    const [roomId, id] = parts;
    const room = await visibleRoom(ctx, roomId);
    if (!room) continue;
    const doc = await ctx.get(`chats/${roomId}/messages/${id}`);
    const result = hit(ctx, roomId, room, doc, data);
    if (result) hits.push(result);
  }
  return {hits};
}

async function requests(ctx, data) {
  valid(list(data.rooms, batch) && data.rooms.every(segment));
  const rooms = [];
  for (const id of data.rooms) {
    const room = await visibleRoom(ctx, id);
    if (!room || (room.kind ?? 'direct') !== 'direct' || !room.lastSenderId || room.lastSenderId === ctx.uid ||
        millis(room.lastMessageAt) <= millis(room.clearedAt?.[ctx.uid])) continue;
    const peer = room.participants.find(who => who !== ctx.uid);
    if ((await ctx.data(`users/${ctx.uid}/friends/${peer}`))?.status === 'accepted') continue;
    const sent = ctx.db.collection(`chats/${id}/messages`).where('senderId', '==', ctx.uid).limit(1);
    if (!(await ctx.tx.get(sent)).docs.length) rooms.push(id);
  }
  return {rooms};
}

// Only return user IDs. Profile hydration follows the standard privacy-aware
// read path rather than serializing user documents or private fields here.
async function directory(ctx, data) {
  const people = data.action === 'people';
  const collection = ctx.db.collection(people ? 'users' : 'nchat_directory');
  const term = data.query.trim();
  valid(term.length > 0);
  const first = String.fromCodePoint(data.term.codePointAt(0));
  const variants = new Set([term, data.term, first.toUpperCase() + data.term.slice(first.length)]);
  const scans = [[people ? 'username' : 'publicSlug', data.term]];
  for (const field of people ? ['displayName', 'nickname'] : ['name']) {
    for (const prefix of variants) scans.push([field, prefix]);
  }
  const {cursor} = data;
  valid(!cursor || (only(cursor, ['scan', 'value', 'id']) && integer(cursor.scan, 0, scans.length - 1) &&
    (cursor.id === undefined || (segment(cursor.id) && text(cursor.value, 512)))));
  const rows = new Map();
  const add = async doc => {
    if (!doc.exists || rows.has(doc.id)) return;
    if (people) {
      if (ctx.uid !== doc.id && uidKey(doc.id) && !(await ctx.get(`users/${ctx.uid}/blocks/${doc.id}`)).exists) rows.set(doc.id, doc.id);
      return;
    }
    const room = doc.data();
    if (room.visibility !== 'public' || room.deletedAt || room.clanId || (data.kind && data.kind !== room.kind)) return;
    rows.set(doc.id, {id: doc.id, ...pick(room, ['kind', 'name', 'visibility', 'avatar', 'description', 'subscriberCount', 'publicSlug', 'verified'])});
  };
  if (people && !cursor && uidKey(term)) await add(await ctx.get(`users/${term}`));
  for (let i = cursor?.scan ?? 0; i < scans.length; i++) {
    const [field, prefix] = scans[i];
    let q = collection.where(field, '>=', prefix).where(field, '<', `${prefix}\uf8ff`).orderBy(field).orderBy('__name__');
    if (!people) q = q.where('visibility', '==', 'public');
    if (cursor?.id && i === cursor.scan) q = q.startAfter(cursor.value, cursor.id);
    const docs = (await ctx.tx.get(q.limit(page + 1))).docs;
    for (const [j, doc] of docs.entries()) {
      await add(doc);
      if (rows.size < page && j < page - 1) continue;
      const next = j + 1 < docs.length ? {scan: i, value: doc.get(field), id: doc.id} :
        i + 1 < scans.length ? {scan: i + 1} : null;
      return {rows: [...rows.values()], next};
    }
  }
  return {rows: [...rows.values()]};
}

async function search(db, claims, payload) {
  const uid = identity(claims);
  allow(payload.owner === uid);
  const data = {...payload};
  valid(text(data.query ?? '', 160));
  data.term = (data.query ?? '').trim().toLowerCase();
  for (const v of [data.from, data.until]) if (v !== undefined) valid(integer(v, 0, 253402300799999));
  return db.runTransaction(async tx => {
    const ctx = await session(db, tx, claims);
    allow(await ctx.chat());
    switch (data.action) {
      case 'messages': return messages(ctx, data);
      case 'saved': return saved(ctx, data);
      case 'requests': return requests(ctx, data);
      case 'people': case 'directory':
        if (data.action === 'directory') await ctx.requireFeature('community');
        valid(typeof data.query === 'string');
        return directory(ctx, data);
      default: valid(false);
    }
  }, {readOnly: true});
}

const nchatSearch = {run: ({auth, data}) => search(sdk('./lib/src/core/firebase.js').db, auth.token, data)};
module.exports = {nchatSearch, search};
