'use strict';

const {allow, valid, bool, only, text, list, integer, FieldValue} = require('../nova-access-common.cjs');
const {digest} = require('./core/request.cjs');
const {parseInput, kinds, safeUrl} = require('./core/catalog.cjs');
const {readingProgress, collectCinema} = require('../progression-activity.cjs');

const pageSize = 48;
const preferences = new Set(['enabled', 'personalized', 'share', 'reset', 'genres']);
const flags = new Set(['favorite', 'listed', 'following', 'hidden', 'rejected']);
const videoStatuses = ['watching', 'planToWatch', 'rewatching'];
const readStatuses = ['reading', 'planToRead', 'rereading'];
const readable = new Set(['manga', 'manhwa', 'manhua', 'comic', 'novel']);
const idOf = id => `i${digest(id)}`;
const unitKey = (id, unitId) => `u${digest(JSON.stringify([id, unitId]))}`;
const tags = value => list(value, 24) && value.every(t => text(t, 80) && t.trim());
const timestamp = value => integer(value, 1, Number.MAX_SAFE_INTEGER);

function validateItem(item) {
  valid(only(item, ['id', 'kind', 'title', 'poster', 'genres', 'authors', 'studios', 'episodeCount', 'chapterCount', 'status', 'year', 'collections']));
  if (Object.hasOwn(item, 'collections')) {
    valid(item.kind === 'series' && list(item.collections, 1) && item.collections[0] === 'asian-drama');
  }
  parseInput({action: 'detail', id: item.id});
  valid(kinds.has(item.kind) && text(item.title, 512) && item.title.trim() &&
    (item.poster === '' || text(item.poster, 2048) && safeUrl(item.poster)) &&
    tags(item.genres) && tags(item.authors) && tags(item.studios) &&
    integer(item.episodeCount, 0, 100000) && integer(item.chapterCount, 0, 100000) &&
    text(item.status, 80) && integer(item.year, 0, 9999));
}

function validateStatus(kind, value) {
  const statuses = readable.has(kind) ? readStatuses : videoStatuses;
  valid(['', 'completed', 'paused', 'dropped', ...statuses].includes(value));
}

function validate(change) {
  valid(only(change, ['key', 'at', 'value', 'item']) && timestamp(change.at));
  const {key, value, item} = change;
  if (preferences.has(key)) {
    valid(item === undefined && (key === 'genres' ? tags(value) : key === 'reset' ? value === true : bool(value)));
    return;
  }
  validateItem(item);
  if (flags.has(key)) return valid(bool(value));
  if (key === 'viewed') return valid(value === true);
  if (key === 'rating') return valid(integer(value, 0, 10));
  if (key === 'review') return valid(text(value, 1000));
  if (key === 'status') return validateStatus(item.kind, value);
  if (key === 'bookmark') {
    valid(readable.has(item.kind) && only(value, ['unitId', 'page', 'marked']) &&
      integer(value.page, 1, 3000) && bool(value.marked));
    parseInput({action: 'resolve', id: item.id, unitId: value.unitId});
    return;
  }
  valid(key === 'progress' && only(value, ['unitId', 'position', 'total', 'complete', 'fraction']));
  if (Object.hasOwn(value, 'fraction')) valid(readable.has(item.kind) && integer(value.fraction, 0, 1000000));
  parseInput({action: 'resolve', id: item.id, unitId: value.unitId});
  valid(integer(value.total, 0, 2147483647) && integer(value.position, readable.has(item.kind) ? 1 : 0, value.total || 2147483647) &&
    bool(value.complete) && (!value.complete || value.total > 0));
}

// All documents in a sync page share one owner-local sequence. Never advance a
// cursor past another device's changes, including those in the same millisecond.
function journal(ctx) {
  const {db, tx, uid} = ctx;
  const state = db.doc(`users/${uid}/contentSync/state`);
  const rows = state.collection('rows');
  const drafts = new Map(), dirty = new Set();
  async function load(key, initial) {
    if (!drafts.has(key)) drafts.set(key, (await tx.get(rows.doc(key))).data() ?? initial);
    return drafts.get(key);
  }
  async function commit() {
    if (!dirty.size) return;
    let sequence = (await tx.get(state)).get('sequence') ?? 0;
    for (const key of dirty) {
      const row = drafts.get(key);
      row.updatedAt = ++sequence;
      tx.set(rows.doc(key), row);
    }
    tx.set(state, {sequence});
  }
  return {rows, drafts, dirty, load, commit};
}

function set(row, key, at, value) {
  if (at <= (row.times[key] ?? 0)) return false;
  row.times[key] = at;
  row[key] = value;
  return true;
}

function follow(ctx, row, locale) {
  const {db, tx, uid} = ctx;
  const root = db.doc(`nova_follows/${digest(row.id)}`);
  const member = root.collection('members').doc(uid);
  if (!row.following) return tx.delete(member);
  ctx.charge('contentFollow', 24);
  tx.set(root, {contentId: row.id}, {merge: true});
  tx.set(member, {uid, contentId: row.id, enabled: true, locale});
}

const trackedWishId = id => digest(`nova:${id}`).slice(0, 20);

async function projectWish(ctx, row, {metadata, progressChanged}) {
  const {db, tx, uid} = ctx;
  const {item} = row;
  const ref = db.doc(`users/${uid}/profileWishlist/${trackedWishId(item.id)}`);
  const old = (await tx.get(ref)).data();
  if (old && (old.shared?.type !== 'nova' || old.shared.ref !== item.id)) return false;
  if (!row.listed && !row.favorite) {
    if (!old || !metadata) return false;
    tx.delete(ref);
    return true;
  }
  // A public wishlist is not consent to publish automatic playback history.
  if (!metadata && (!old || old.privacy !== 'private')) return false;
  const total = item.kind === 'movie' ? 1 : readable.has(item.kind) ? item.chapterCount : item.episodeCount;
  const progress = Math.min(row.finished ?? 0, total || 100000);
  if (!metadata && old.progress === progress && old.total === total) return false;
  const shared = {type: 'nova', ref: item.id, source: item.kind, title: item.title, poster: item.poster, url: ''};
  const now = Date.now();
  if (metadata && item.kind === 'movie') await collectCinema(ctx, shared, old?.collection, now);
  tx.set(ref, {
    createdAt: now, privacy: 'private', collection: '', total, progress,
    ...old, ...(progressChanged && old?.privacy === 'private' ? {progress, total} : {}), shared,
    type: 'nova', duplicateKey: JSON.stringify(['nova', item.kind, item.id]),
    nameKey: item.title.toLowerCase(), favorite: row.favorite ?? false,
    watchStatus: row.status ?? '', version: (old?.version ?? 0) + 1, updatedAt: now,
  });
  return true;
}

// Called only from the authenticated profile editor, inside its transaction.
async function editTrackedWish(ctx, before, wish) {
  const shared = (before ?? wish).shared;
  const id = shared.ref, key = idOf(id);
  const log = journal(ctx);
  const row = await log.load(key, {id, type: 'item', times: {}});
  const at = Date.now();
  if (!row.item) {
    if (!wish) return;
    // A board share contains metadata, never a playback grant, review or
    // history. Preserve any richer library snapshot already on this account.
    row.item = {id, kind: shared.source, title: shared.title, poster: shared.poster,
      genres: [], authors: [], studios: [], status: '', year: 0,
      episodeCount: readable.has(shared.source) ? 0 : wish.total,
      chapterCount: readable.has(shared.source) ? wish.total : 0};
    validateItem(row.item);
    row.metaAt = at;
  }
  valid(row.item.kind === shared.source);
  const change = (field, value) => set(row, field, Math.max(at, (row.times[field] ?? 0) + 1), value);
  if (!wish) {
    change('listed', false);
    change('status', '');
    change('favorite', false);
  } else {
    if (!before || row.favorite !== wish.favorite) change('favorite', wish.favorite);
    if (!before || !row.listed && (!wish.favorite || wish.watchStatus)) change('listed', true);
    if ((row.status ?? '') !== wish.watchStatus) change('status', wish.watchStatus);
  }
  log.dirty.add(key);
  await log.commit();
}

async function tracking(ctx, data) {
  allow(ctx.registered && data.account === ctx.uid && data.owner === ctx.uid);
  valid(only(data, ['action', 'owner', 'account', 'locale', 'after', 'changes']) && data.action === 'track.sync');
  const {changes, after, locale} = data;
  valid(integer(after, 0, Number.MAX_SAFE_INTEGER) && list(changes, 4) && ['en', 'id'].includes(locale));
  ctx.charge('contentSync', 100);
  const log = journal(ctx);
  const prefs = await log.load('prefs', {type: 'prefs', times: {}});
  const now = Date.now();
  const wishes = new Map();
  let chapters;
  function markWish(id, field) {
    if (!wishes.has(id)) wishes.set(id, {});
    wishes.get(id)[field] = true;
  }
  for (const change of changes) {
    validate(change);
    const at = Math.min(now + 60000, change.at);
    const {key, value, item} = change;
    if (preferences.has(key)) {
      if (set(prefs, key, at, value)) {
        if (key === 'reset') set(prefs, 'genres', at, []);
        log.dirty.add('prefs');
      }
      continue;
    }
    const id = item.id, itemKey = idOf(id);
    if (key === 'bookmark') {
      // A private, explicit bookmark is not permission to record reading
      // history. Keep per-page tombstones so stale offline adds cannot win.
      const ukey = unitKey(id, value.unitId);
      const unit = await log.load(ukey, {id, type: 'unit', unitId: value.unitId});
      const marks = unit.marks ??= {};
      if (at > Math.abs(marks[value.page] ?? 0)) {
        marks[value.page] = value.marked ? at : -at;
        unit.marksAt = Math.max(unit.marksAt ?? 0, at);
        log.dirty.add(ukey);
      }
      continue;
    }
    const row = await log.load(itemKey, {id, type: 'item', times: {}});
    if (row.item) valid(row.item.kind === item.kind);
    if ((key === 'viewed' || key === 'progress') && (!prefs.enabled || at < prefs.times.enabled)) continue;
    if (key === 'progress') {
      const ukey = unitKey(id, value.unitId);
      const unit = await log.load(ukey, {id, type: 'unit', unitId: value.unitId});
      if (at <= (unit.at ?? 0)) continue;
      const delta = Number(value.complete) - Number(unit.complete === true);
      Object.assign(unit, value, {at});
      if (readable.has(item.kind)) {
        // Page-only clients cannot preserve the previous device's strip offset.
        unit.fraction = value.fraction ?? 0;
        (chapters ??= new Map()).set(ukey, {item, value});
      }
      log.dirty.add(ukey);
      set(row, 'last', at, value.unitId);
      if (delta) {
        row.finished = (row.finished ?? 0) + delta;
        if (row.listed || row.favorite) markWish(id, 'progressChanged');
      }
    } else {
      if (!set(row, key, at, value)) continue;
      if (key === 'following') follow(ctx, row, locale);
      if (key === 'status' && value) set(row, 'listed', at, true);
      if (key === 'listed' && !value) set(row, 'status', at, '');
      if (['listed', 'favorite', 'status'].includes(key)) markWish(id, 'metadata');
    }
    if (!row.item || at >= row.metaAt) {
      const collections = item.collections ?? row.item?.collections;
      row.item = collections && !item.collections ? {...item, collections} : item;
      row.metaAt = at;
    }
    log.dirty.add(itemKey);
  }
  if (chapters) await readingProgress(ctx, chapters, now);
  if (wishes.size && await ctx.chat()) {
    let changed = false;
    for (const [id, fields] of wishes) {
      if (await projectWish(ctx, log.drafts.get(idOf(id)), fields)) changed = true;
    }
    if (changed) ctx.tx.update(ctx.db.doc(`users/${ctx.uid}`), {socialRevision: FieldValue.serverTimestamp()});
  }
  const result = await ctx.tx.get(log.rows.where('updatedAt', '>', after).orderBy('updatedAt').limit(pageSize + 1));
  await log.commit();
  const rows = new Map(result.docs.slice(0, pageSize).map(doc => [doc.id, doc.data()]));
  const more = result.docs.length > pageSize;
  let cursor = result.docs[Math.min(pageSize, result.docs.length) - 1]?.get('updatedAt') ?? after;
  for (const [key, row] of log.drafts) {
    if (!row.updatedAt) continue;
    rows.set(key, row);
    if (!more) cursor = Math.max(cursor, row.updatedAt);
  }
  return {rows: [...rows.values()], after: cursor, more, extendedProgress: true};
}

module.exports = {tracking, editTrackedWish, trackedWishId, validateStatus};
