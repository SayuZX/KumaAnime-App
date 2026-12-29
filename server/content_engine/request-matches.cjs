'use strict';

const {active, feedKeys, titleKey} = require('../../functions/lib/src/requests/policy.js');
const {canChat, FieldValue, https, integer, map, text, Timestamp, uidKey} = require('../nova-access-common.cjs');
const {parseInput} = require('./core/catalog.cjs');
const {digest} = require('./core/request.cjs');
const rulePath = id => `content_moderation/${digest(JSON.stringify([id]))}`;

const animeTypes = new Map([
  ['TV', 'tv'], ['TV SHORT', 'tv'], ['TV SERIES', 'tv'], ['MOVIE', 'animeMovie'],
  ['OVA', 'ova'], ['ONA', 'ona'], ['SPECIAL', 'special'], ['TV SPECIAL', 'special'],
]);
const reading = new Set(['comic', 'manga', 'manhwa', 'manhua', 'novel']);
const names = value => Array.isArray(value) ? value.filter(s => text(s, 512)) : [];
const normalize = value => value.normalize('NFKC').toLowerCase().trim().replace(/\s+/gu, ' ');
const until = expiry => expiry == null ? Infinity : typeof expiry === 'number' ? expiry :
  typeof expiry === 'string' ? Date.parse(expiry) : NaN;

function accessible(unit) {
  return map(unit) && unit.playable !== false && unit.encrypted !== true &&
    (unit.drm == null || unit.drm === false) && until(unit.expiresAt) > Date.now() &&
    (unit.release == null || until(unit.release) <= Date.now());
}

function mediaUntil(unit, item) {
  if (!accessible(unit)) return 0;
  if (reading.has(item.kind)) {
    return unit.license && Array.isArray(unit.pages) && unit.pages.length &&
      (!unit.pageCount || unit.pageCount === unit.pages.length) && unit.pages.every(p => https(p, 4096))
      ? until(unit.expiresAt) : 0;
  }
  if (!Array.isArray(unit.sources)) return 0;
  let latest = 0;
  for (const source of unit.sources) {
    if (accessible(source) && source.license && ['hls', 'dash', 'mp4', 'webm'].includes(source.format) &&
        https(source.url, 4096) && source.url !== item.trailer && until(source.expiresAt) > Date.now()) {
      latest = Math.max(latest, until(source.expiresAt));
    }
  }
  return Math.min(latest, until(unit.expiresAt));
}

function candidate(item) {
  if (!accessible(item)) return;
  const category = item.kind === 'movie' ? 'film' : item.kind;
  const format = typeof item.format === 'string' ? item.format : item.mediaFormat;
  const type = category === 'anime' ? animeTypes.get(typeof format === 'string' ? format.toUpperCase().replaceAll('_', ' ') : '') : item.kind;
  if (!type || !integer(item.year, 1800, 2200) || !https(item.url, 2048)) return;
  if (typeof item.status === 'string' && ['upcoming', 'planned', 'not_yet_released', 'unreleased'].includes(item.status.toLowerCase())) return;
  const single = type === 'movie' || type === 'animeMovie';
  const count = reading.has(item.kind) ? item.chapterCount : item.episodeCount;
  const creators = reading.has(item.kind) ? item.authors : category === 'film' ? item.directors : item.studios;
  const titles = names([item.title, item.originalTitle, ...names(item.aliases).slice(0, 10)]);
  return {item, single, category, type, count: type === 'movie' ? item.duration : single ? 1 : count,
    creators: normalize(names(creators).join(', ')), titles: new Set(titles.map(normalize))};
}

function exact(request, match) {
  return request.category === match.category && request.type === match.type && request.year === match.item.year &&
    text(request.title, 160) && match.titles.has(normalize(request.title)) &&
    (!request.creator || text(request.creator, 160) && match.creators === normalize(request.creator)) &&
    (!request.count || request.count === match.count) && !request.notes;
}

// The public request key is a coarse index, not proof of identity. Never use fuzzy
// search as evidence, nor issue provider searches with a member's private notes.
async function pending(db, tx, items) {
  const byTitle = new Map();
  for (const item of items) {
    const match = candidate(item);
    if (!match) continue;
    for (const title of match.titles) {
      const key = titleKey(match.category, title);
      if (!key) continue;
      if (!byTitle.has(key)) byTitle.set(key, new Map());
      byTitle.get(key).set(item.id, match);
    }
  }
  const result = [];
  const keys = [...byTitle.keys()];
  for (let offset = 0; offset < keys.length; offset += 30) {
    const batch = keys.slice(offset, offset + 30);
    const requests = await tx.get(db.collection('content_requests').where('duplicateKey', 'in', batch));
    for (const snapshot of requests.docs) {
      const request = snapshot.data();
      if (!active.includes(request.status) || !uidKey(request.requesterId)) continue;
      const matches = [...byTitle.get(request.duplicateKey).values()].filter(item => exact(request, item));
      if (matches.length !== 1) continue;
      const uid = request.requesterId;
      const {item} = matches[0];
      const [marker, profile, rule] = await tx.getAll(db.doc(`request_records/${snapshot.id}`), db.doc(`users/${uid}`),
        db.doc(rulePath(item.id)));
      if (!marker.exists || !canChat(profile.data()) || rule.get('hidden') || rule.get('duplicateOf') ||
          rule.get('year') && rule.get('year') !== item.year || rule.get('title') && rule.get('title') !== item.title) continue;
      result.push({snapshot, request, match: matches[0]});
    }
  }
  return result;
}

function complete(db, tx, {snapshot, request, match}) {
  const uid = request.requesterId;
  const {id: contentId, url: contentUrl} = match.item;
  const event = {status: 'completed', progress: 100, at: Timestamp.now(), reason: ''};
  const timeline = Array.isArray(request.timeline) ? request.timeline : [];
  tx.update(snapshot.ref, {contentUrl, contentId, status: event.status, progress: event.progress, updatedAt: event.at,
    feedKeys: feedKeys(request.category, event.status, uid), timeline: [...timeline, event]});
  const source = db.collection(`users/${uid}/request_updates`).doc();
  tx.create(source, {...event, contentId, requestId: snapshot.id, title: request.title, read: false});
  if (process.env.NOVA_NCHAT_OUTBOX === '1') {
    tx.create(db.collection('nchat_outbox').doc(), {source, attempts: 0, dueAt: FieldValue.serverTimestamp()});
  }
}

function fullListing(match, units) {
  if (match.single) return units.length === 1;
  if (!integer(match.count, 1, 10000) || units.length !== match.count) return false;
  const ids = new Set(), seasons = new Map();
  for (const unit of units) {
    if (!map(unit) || !integer(unit.number, 1, match.count) || !text(unit.id, 512) || !unit.id) return false;
    const season = unit.season ?? 0;
    if (!integer(season, 0, 10000)) return false;
    if (!seasons.has(season)) seasons.set(season, new Set());
    const numbers = seasons.get(season);
    if (numbers.has(unit.number)) return false;
    numbers.add(unit.number);
    ids.add(unit.id);
  }
  return ids.size === match.count && [...seasons.values()].every(numbers => numbers.size === Math.max(...numbers));
}

async function fulfillRequests(db, tx, items) {
  if (!items.some(item => Array.isArray(item.sources) && item.sources.length ||
      Array.isArray(item.units) && item.units.some(unit => unit?.sources?.length || unit?.pages?.length))) return;
  for (const row of await pending(db, tx, items)) {
    const {match} = row;
    const {item} = match;
    const units = Array.isArray(item.units) ? item.units : [];
    if (match.single && mediaUntil(item, item) || fullListing(match, units) && units.every(unit => mediaUntil(unit, item))) {
      complete(db, tx, row);
    }
  }
}

// Verify at most one candidate and two unresolved units per sync. Keep only
// expiry/position evidence, invalidating it when the provider's unit list changes.
async function verifyRequests(engine, items, signal) {
  const {db} = engine;
  const previews = items.filter(item => map(item) && (item.playable === true || item.resolvable === true));
  if (!previews.length || signal?.aborted) return;
  const visible = await engine.moderate(db, previews);
  const rows = await db.runTransaction(tx => pending(db, tx, visible), {readOnly: true});
  if (!rows.length) return;
  const provider = engine.registry.get(rows[0].match.item.id.split(':', 1)[0]);
  if (provider.scheduled === false || !provider.enabled || provider.maintenance) return;
  const checkpoint = db.doc(`content_request_checks/${provider.id}`);
  const last = (await checkpoint.get()).get('after');
  rows.sort((a, b) => a.snapshot.id.localeCompare(b.snapshot.id));
  const row = rows.find(r => !last || r.snapshot.id.localeCompare(last) > 0) ?? rows[0];
  const id = row.match.item.id;
  const evidenceRef = checkpoint.collection('checks').doc(row.snapshot.id);
  const timeout = AbortSignal.timeout(9000);
  const combined = signal ? AbortSignal.any([timeout, signal]) : timeout;
  async function load(action, unitId) {
    const input = parseInput({action, id, locale: 'id', unitId});
    const response = await engine.run(provider, input, combined);
    return response.stale ? null : response.value;
  }
  if (rows.length > 1) await checkpoint.set({after: row.snapshot.id});
  try {
    const detail = await load('detail');
    if (!detail) return;
    const [item] = await engine.moderate(db, [detail]);
    if (!item || item.id !== id) return;
    const match = candidate(item);
    if (!match || !exact(row.request, match)) return;
    let units = item.units ?? [];
    const direct = match.single && mediaUntil(item, item);
    if (direct) units = [item];
    if (!units.length && provider.units) units = (await load('units'))?.items ?? [];
    if (!fullListing(match, units)) return;
    const revision = digest(JSON.stringify([id, provider.version,
      units.map(u => [u.id, u.release, u.number, u.season, u.pageCount, u.expiresAt, u.resolvable])]));
    const evidence = (await evidenceRef.get()).data();
    const times = evidence?.revision === revision ? evidence.times : [];
    let changed = false;
    let budget = 2;
    const now = Date.now();
    for (const [index, unit] of units.entries()) {
      if (!accessible(unit)) return;
      if (times[index] > now) continue;
      let expiry = mediaUntil(unit, item);
      if (!expiry) {
        if (!provider.resolve || unit.resolvable === false || budget === 0) break;
        budget--;
        const resolved = await load('resolve', unit.id);
        if (reading.has(item.kind) && unit.pageCount && unit.pageCount !== resolved?.pages?.length) break;
        expiry = mediaUntil(resolved, item);
      }
      if (!expiry) break;
      times[index] = Math.min(expiry, until(unit.expiresAt), now + 7 * 86400000);
      changed = true;
    }
    if (combined.aborted || engine.registry.get(provider.id).version !== provider.version) return;
    if (times.length !== units.length || !times.every(time => time > Date.now())) {
      if (changed) await evidenceRef.set({revision, times});
      return;
    }
    // The member may have changed or cancelled the request during provider I/O.
    await db.runTransaction(async tx => {
      const fresh = await pending(db, tx, [item]);
      const target = fresh.find(entry => entry.snapshot.id === row.snapshot.id);
      if (target) complete(db, tx, target);
      if (evidence) tx.delete(evidenceRef);
    });
  } catch (error) {
    if (combined.aborted || error.name === 'TimeoutError' || error.name === 'AbortError' ||
        error instanceof SyntaxError || error instanceof TypeError && error.message === 'fetch failed') return;
    if (!['unavailable', 'resource-exhausted', 'deadline-exceeded', 'failed-precondition', 'permission-denied',
      'aborted', 'not-found'].includes(error.code)) throw error;
  }
}

module.exports = {fulfillRequests, verifyRequests, rulePath};
