'use strict';

const {FieldValue, Timestamp, allow, valid, fail, map, list, text, only, exact, parts, integer, roleOf, serverTime,
  identity, session} = require('./nova-access-common.cjs');
const {reserve, loginEmail, profileWrite, userChild} = require('./nova-access-profiles.cjs');
const {read, readVersion, shape} = require('./nova-access-reads.cjs');
const {chatWrite, callWrite, folder, sender} = require('./nova-access-chat.cjs');
const {settingsWrite, projectSettings} = require('./nchat-settings.cjs');

async function readData(db, claims, spec, dependencies) {
  identity(claims);
  return db.runTransaction(async tx => {
    const ctx = await session(db, tx, claims);
    ctx.dependencies = dependencies;
    return read(ctx, spec);
  }, {readOnly: true});
}
async function lookupEmail(db, claims, handle) {
  identity(claims);
  return db.runTransaction(async tx => loginEmail(await session(db, tx, claims), handle));
}

function favorites(ctx, {keys, data, op, before}) {
  allow(keys[1] === ctx.uid && op !== 'delete' && exact(data, ['ids']));
  let ids = data.ids;
  if (map(ids)) {
    valid(exact(ids, ['$op', 'value']) && ['union', 'remove'].includes(ids.$op) && list(ids.value, 256));
    const current = new Set(before?.ids ?? []);
    for (const id of ids.value) {
      if (ids.$op === 'union') current.add(id);
      else current.delete(id);
    }
    ids = [...current];
  }
  valid(list(ids, 256) && ids.every(id => typeof id === 'string' && /^[a-z0-9][a-z0-9_-]{0,63}$/.test(id)));
  data.ids = ids;
}

function report(ctx, {data, before, op}) {
  allow(!before && op === 'set' && exact(data, ['type', 'animeId', 'title', 'category', 'details', 'reporterId', 'status', 'createdAt']) &&
    data.reporterId === ctx.uid && data.type === 'anime_metadata_correction' && data.status === 'pending');
  valid(integer(data.animeId, 1, Number.MAX_SAFE_INTEGER) && text(data.title, 512) && text(data.category, 128) && text(data.details, 4096));
  data.createdAt = serverTime(data.createdAt);
  ctx.charge('metadataReports', 5);
}
async function announcement(ctx, {keys, op, before, data}) {
  allow(keys[1] === 'official' && await ctx.chat() &&
    ['founder', 'owner', 'administrator', 'moderator', 'developer'].includes(roleOf(await ctx.profile())));
  if (op === 'delete') return;
  allow(!before && op === 'set' && exact(data, ['authorId', 'text', 'createdAt']) && data.authorId === ctx.uid);
  valid(text(data.text, 20000) && data.text.trim());
  data.createdAt = serverTime(data.createdAt);
  await ctx.requireFeature('spaces');
  await ctx.requireFeature('community');
  await ctx.requireFeature('board');
  ctx.charge('officialPosts', 10);
}
async function comment(ctx, {op, before, data}) {
  allow(!before && op === 'set' && exact(data, ['uid', 'nickname', 'avatar', 'text', 'createdAt']) && data.uid === ctx.uid);
  valid(text(data.text, 4096) && data.text.trim());
  const profile = await sender(ctx);
  data.nickname = profile.name || 'Otaku';
  data.avatar = profile.avatar.startsWith('data:') ? '' : profile.avatar;
  data.createdAt = serverTime(data.createdAt);
  await ctx.requireFeature('messages');
  ctx.charge('animeComments', 15);
}

// A vote and both aggregate deltas must agree with the same pre-commit vote.
function votes(ctx, {path, op, merge, data}) {
  const vote = ctx.writes.get(`${path}/votes/${ctx.uid}`);
  allow(vote && op === 'set' && merge && exact(data, ['likes', 'dislikes']));
  const previous = vote.before?.value ?? 0;
  const next = vote.op === 'delete' ? 0 : vote.data.value;
  allow(previous !== next && [0, 1, -1].includes(previous) && [0, 1, -1].includes(next));
  for (const [key, choice] of [['likes', 1], ['dislikes', -1]]) {
    const delta = Number(next === choice) - Number(previous === choice);
    const raw = data[key];
    allow(exact(raw, ['$op', 'value']) && raw.$op === 'increment' && raw.value === delta);
    data[key] = FieldValue.increment(delta);
  }
  ctx.charge('animeVotes', 60);
}
function vote(ctx, {keys, op, data}) {
  allow(keys[3] === ctx.uid && ctx.writes.has(`anime_social/${keys[1]}`) &&
    (op === 'delete' || (op === 'set' && exact(data, ['value']) && [1, -1].includes(data.value))));
}

const writers = new Map([
  ['users', profileWrite], ['usernames', reserve], ['users/private', userChild], ['users/devices', userChild],
  ['users/stickerPacks', userChild], ['users/mutedChats', userChild], ['users/request_updates', userChild],
  ['users/notifications', userChild], ['users/nchatSettings', settingsWrite],
  ['chats', chatWrite], ['chats/messages', chatWrite], ['chats/uploads', chatWrite], ['nchat_folder_invites', folder],
  ['calls', callWrite], ['calls/callerCandidates', callWrite], ['calls/calleeCandidates', callWrite],
  ['nchat_channels/posts', announcement], ['reports', report], ['avatar_favorites', favorites],
  ['anime_social', votes], ['anime_social/votes', vote], ['anime_social/comments', comment],
]);
function parseWrites(items) {
  const writes = new Map();
  for (const item of items) {
    valid(only(item, ['op', 'path', 'data', 'merge']));
    const {path, op, data, merge} = item;
    const keys = parts(path, true);
    const writer = writers.get(shape(keys));
    allow(writer);
    valid(!writes.has(path) && ['set', 'update', 'delete'].includes(op));
    valid(!('merge' in item) || (op === 'set' && merge === true));
    valid(op === 'delete' ? !('data' in item) : map(data) && Object.keys(data).length > 0);
    writes.set(path, {path, keys, op, merge, writer, data: data && {...data}});
  }
  return writes;
}

async function commitData(db, claims, spec) {
  identity(claims);
  valid(only(spec, ['writes', 'reads']) && list(spec.writes, 500) && (!('reads' in spec) || list(spec.reads, 500)));
  const checks = new Map();
  for (const item of spec.reads ?? []) {
    valid(exact(item, ['path', 'version']) && !checks.has(item.path) && (item.version === null || text(item.version, 80)));
    checks.set(item.path, item.version);
  }
  valid(spec.writes.length || checks.size);
  return db.runTransaction(async tx => {
    const ctx = await session(db, tx, claims);
    ctx.writes = parseWrites(spec.writes);
    ctx.notifications = [];
    ctx.messages = new Map();
    ctx.uploads = new Map();
    ctx.roomRedactions = new Map();
    for (const [path, expected] of checks) {
      if (await readVersion(ctx, path) !== expected) fail('aborted', 'document_changed');
    }
    if (ctx.writes.size === 0) return {ok: true};
    for (const write of ctx.writes.values()) write.before = await ctx.data(write.path);
    // Authorize room summaries only once the matching messages and uploads have
    // been checked. No storage mutations are queued until every check succeeds.
    for (const write of ctx.writes.values()) {
      if (write.keys[0] !== 'chats' || write.keys.length !== 2) await write.writer(ctx, write);
    }
    for (const write of ctx.writes.values()) {
      if (write.keys[0] === 'chats' && write.keys.length === 2) await write.writer(ctx, write);
    }
    ctx.charge('dataCommits', 240);
    await ctx.applyRates();
    for (const {path, op, data, merge, before} of ctx.writes.values()) {
      const ref = db.doc(path);
      if (op === 'delete') tx.delete(ref);
      else if (op === 'update') {
        if (!before) fail('not-found', 'document_missing');
        tx.update(ref, data);
      } else if (merge) tx.set(ref, data, {merge: true});
      else tx.set(ref, data);
    }
    for (const [id, patch] of ctx.roomRedactions) {
      const path = `chats/${id}`;
      const unread = `unread.${ctx.uid}`;
      if (ctx.writes.get(path)?.data?.[unread] === 0) delete patch[unread];
      if (Object.keys(patch).length) tx.update(db.doc(path), patch);
    }
    projectSettings(ctx);
    if (process.env.NOVA_NCHAT_OUTBOX === '1') {
      for (const path of new Set(ctx.notifications)) tx.create(db.collection('nchat_outbox').doc(), {
        source: db.doc(path), ownerUid: ctx.uid, attempts: 0,
        dueAt: path.startsWith('calls/') ? Timestamp.fromMillis(0) : FieldValue.serverTimestamp(),
      });
    }
    return {ok: true};
  });
}

module.exports = {readData, commitData, lookupEmail};
