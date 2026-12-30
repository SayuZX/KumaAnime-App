'use strict';

const {createHash} = require('node:crypto');
const {allow, fail, integer, map, only, segment, text, valid} = require('../nova-access-common.cjs');
const {fulfillRequests, verifyRequests, rulePath} = require('./request-matches.cjs');
const {observeChapters, observeCinema, notify} = require('../progression-activity.cjs');

const queue = 'content_repairs';
const rules = 'content_moderation';
const issues = ['brokenEpisode', 'missingEpisode', 'missingChapter', 'missingSubtitle', 'metadata', 'duplicate', 'other'];
const states = ['open', 'working', 'resolved', 'dismissed'];
const readable = new Set(['comic', 'manga', 'manhwa', 'manhua', 'novel']);
const kinds = new Set([...readable, 'movie', 'series', 'anime', 'donghua']);
const key = (...parts) => createHash('sha256').update(JSON.stringify(parts)).digest('hex');
const contentId = id => text(id, 512) && id.trim() === id && /^[a-z0-9_-]{1,48}:[^\\\x00-\x1f\x7f]+$/u.test(id);
const singleLine = (value, max) => text(value, max) && !/[\r\n\t]/.test(value);

function checkVersion(version, previous) {
  valid(integer(version, 0, Number.MAX_SAFE_INTEGER));
  if ((previous?.version ?? 0) !== version) fail('aborted', 'content_changed');
}

async function report(ctx, data) {
  allow(await ctx.chat());
  const {contentId: id, issue, unitId = '', location = '', note = '', title} = data;
  valid(contentId(id) && issues.includes(issue) && singleLine(unitId, 512) &&
    singleLine(title, 512) && title.trim() && singleLine(location, 100) && text(note, 1000));
  valid(issue !== 'other' || note.trim());
  valid(!['missingEpisode', 'missingChapter'].includes(issue) || location.trim() || note.trim());
  const ref = ctx.db.doc(`${queue}/${key(ctx.uid, id, issue, unitId, location.trim().toLowerCase())}`);
  const previous = await ctx.data(ref.path);
  if (previous && ['open', 'working'].includes(previous.status)) return {id: ref.id, duplicate: true};
  ctx.charge('contentReports', 6);
  const at = Date.now();
  ctx.tx.set(ref, {contentId: id, issue, unitId, location: location.trim(), title: title.trim(), note: note.trim(),
    reporterId: ctx.uid, status: 'open', version: (previous?.version ?? 0) + 1, createdAt: at, updatedAt: at});
  return {id: ref.id, duplicate: false};
}

async function page(ctx, collection, {status, cursor}) {
  let query = ctx.db.collection(collection);
  if (collection === queue) {
    valid(states.includes(status));
    query = query.where('status', '==', status);
  } else {
    query = query.where('status', '==', 'active');
  }
  query = query.orderBy('updatedAt', 'desc');
  if (cursor != null) {
    valid(map(cursor) && integer(cursor.at, 0, Number.MAX_SAFE_INTEGER) && segment(cursor.id));
    query = query.startAfter(cursor.at, cursor.id);
  }
  const {docs} = await ctx.tx.get(query.limit(31));
  const items = docs.slice(0, 30).map(doc => ({...doc.data(), id: doc.id}));
  const last = items.at(-1);
  return {items, cursor: docs.length > items.length ? {id: last.id, at: last.updatedAt} : null};
}

async function review(ctx, {id, version, status, resolution = ''}) {
  valid(segment(id) && states.includes(status) && text(resolution, 500));
  const ref = ctx.db.doc(`${queue}/${id}`);
  const previous = await ctx.data(ref.path);
  if (!previous) fail('not-found', 'report_missing');
  checkVersion(version, previous);
  valid(status !== previous.status);
  if (status === 'resolved' && previous.reporterId && previous.reporterId !== ctx.uid && !previous.detected) {
    const {reporterId} = previous;
    ctx.tx.set(ctx.db.doc(`nova_badge_evidence/${reporterId}`),
      {bugHunter: {at: Date.now(), report: id, approvedBy: ctx.uid}}, {merge: true});
    notify(ctx.tx, ctx.db, reporterId);
  }
  ctx.tx.update(ref, {status, resolution: resolution.trim(), reviewedBy: ctx.uid,
    updatedAt: Date.now(), version: version + 1});
  return {id, status};
}

async function setRule(ctx, {contentId: id, version, patch}) {
  valid(contentId(id) && only(patch, ['title', 'year', 'synopsis', 'hidden', 'duplicateOf']));
  const {title = '', year = 0, synopsis = '', hidden = false, duplicateOf = ''} = patch;
  valid(singleLine(title, 250) && text(synopsis, 4000) && typeof hidden === 'boolean' &&
    (year === 0 || integer(year, 1800, 2200)) && (!duplicateOf || contentId(duplicateOf) && id !== duplicateOf));
  valid(typeof duplicateOf === 'string');
  const ref = ctx.db.doc(rulePath(id));
  checkVersion(version, await ctx.data(ref.path));
  if (duplicateOf) {
    const target = await ctx.data(rulePath(duplicateOf));
    valid(!target?.duplicateOf && !target?.hidden);
  }
  const status = title.trim() || year || synopsis.trim() || hidden || duplicateOf ? 'active' : 'removed';
  const rule = {contentId: id, version: version + 1, status, title: title.trim(), year,
    synopsis: synopsis.trim(), hidden, duplicateOf, updatedAt: Date.now(), actorUid: ctx.uid};
  ctx.tx.set(ref, rule);
  return rule;
}

async function admin(ctx, data) {
  allow(ctx.registered && data.owner === ctx.uid);
  if (data.action === 'report.create') return report(ctx, data);
  allow(ctx.canManage === true);
  switch (data.action) {
    case 'admin.queue': return page(ctx, queue, data);
    case 'admin.review': return review(ctx, data);
    case 'admin.rules': return page(ctx, rules, data);
    case 'admin.moderate': return setRule(ctx, data);
    case 'admin.scan': {
      valid(contentId(data.contentId));
      return {rule: await ctx.data(rulePath(data.contentId)) ?? {contentId: data.contentId, version: 0}};
    }
    default: fail('invalid-argument', 'invalid_action');
  }
}

// Apply overrides at the public boundary, including id-only units/resolve checks.
// Never merge admin-only fields or rewrite source, provider or attribution data.
async function moderate(db, items) {
  const paths = new Map();
  function collect(rows) {
    for (const item of rows) {
      if (!map(item) || !contentId(item.id) || paths.has(item.id)) continue;
      paths.set(item.id, db.doc(rulePath(item.id)));
      if (Array.isArray(item.related)) collect(item.related);
    }
  }
  collect(items);
  if (!paths.size) return [];
  const overrides = new Map();
  for (const doc of await db.getAll(...paths.values())) {
    const rule = doc.data();
    if (rule?.status === 'active') overrides.set(rule.contentId, rule);
  }
  function apply(rows) {
    const result = [];
    for (const item of rows) {
      if (!map(item) || !paths.has(item.id)) continue;
      const rule = overrides.get(item.id);
      if (rule?.hidden || rule?.duplicateOf) continue;
      let value = item;
      if (rule && item.title) {
        value = {...item};
        for (const field of ['title', 'synopsis', 'year']) if (rule[field]) value[field] = rule[field];
      }
      if (Array.isArray(item.related) && item.related.length) value = {...value, related: apply(item.related)};
      result.push(value);
    }
    return result;
  }
  return apply(items);
}

// Only interior gaps in a single season are evidence; a partial page may
// start at any number, and specials or future episodes need not be numbered.
function gaps(item, emit) {
  if (!Array.isArray(item.units) || item.kind === 'movie') return;
  const seasons = new Map();
  for (const unit of item.units) {
    if (!map(unit) || !integer(unit.number, 1, 1000000)) continue;
    const season = unit.season ?? 0;
    if (!integer(season, 0, 10000)) continue;
    if (!seasons.has(season)) seasons.set(season, new Set());
    seasons.get(season).add(unit.number);
  }
  const issue = readable.has(item.kind) ? 'missingChapter' : 'missingEpisode';
  for (const [season, numbers] of seasons) {
    let previous;
    for (const n of [...numbers].sort((a, b) => a - b)) {
      if (previous && n > previous + 1) {
        const range = n === previous + 2 ? `${n - 1}` : `${previous + 1}–${n - 1}`;
        emit(item, issue, {location: season ? `S${season} · ${range}` : range});
      }
      previous = n;
    }
  }
}

function identity(item) {
  const title = (singleLine(item.originalTitle, 512) && item.originalTitle.trim() || item.title)
    .normalize('NFKC').trim().toLowerCase().replace(/\s+/gu, ' ');
  if (integer(item.year, 1800, 2200) && /[\p{L}\p{N}]/u.test(title)) return key(item.kind, item.year, title);
}

async function observe(db, items) {
  const candidates = items.filter(item => map(item) && contentId(item.id) && kinds.has(item.kind) &&
    singleLine(item.title, 512) && item.title.trim());
  if (!candidates.length) return;
  const visible = await moderate(db, candidates);
  if (!visible.length) return;
  const findings = new Map();
  function emit(item, issue, extra) {
    const id = key('detected', item.id, issue, extra);
    findings.set(id, {contentId: item.id, title: item.title, issue, ...extra});
  }
  const identities = new Map();
  const byId = new Map();
  for (const item of visible) {
    byId.set(item.id, item);
    gaps(item, emit);
    const fingerprint = identity(item);
    if (!fingerprint) continue;
    if (!identities.has(fingerprint)) identities.set(fingerprint, new Set());
    identities.get(fingerprint).add(item.id);
  }
  await db.runTransaction(async tx => {
    const markers = [...identities.keys()].map(id => db.doc(`content_identities/${id}`));
    if (markers.length) {
      for (const snapshot of await tx.getAll(...markers)) {
        const ids = identities.get(snapshot.id);
        const primary = snapshot.get('contentId') ?? ids.values().next().value;
        if (!snapshot.exists) tx.create(snapshot.ref, {contentId: primary});
        for (const id of ids) {
          if (id !== primary) emit(byId.get(id), 'duplicate', {duplicateOf: primary});
        }
      }
    }
    if (findings.size) {
      const refs = [...findings.keys()].map(id => db.doc(`${queue}/${id}`));
      const at = Date.now();
      for (const doc of await tx.getAll(...refs)) {
        if (!doc.exists) tx.create(doc.ref, {...findings.get(doc.id), detected: true, version: 1,
          status: 'open', createdAt: at, updatedAt: at});
      }
    }
    for (const item of visible) {
      if (readable.has(item.kind)) {
        if (Array.isArray(item.units)) await observeChapters(db, tx, item);
      } else await observeCinema(db, tx, item);
    }
    await fulfillRequests(db, tx, visible);
  });
}

module.exports = {admin, moderate, observe, verifyRequests};
