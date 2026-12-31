'use strict';

const {createHash} = require('node:crypto');
const {FieldValue, integer} = require('./nova-access-common.cjs');
const {recordMilestones, windowAt} = require('../functions/lib/src/quests/progress.js');
const {sha256} = require('../functions/lib/src/core/hash.js');
const {badgeActivity, prepareReaction} = require('../functions/lib/src/quests/badgeActivity.js');

const digest = (...parts) => createHash('sha256').update(JSON.stringify(parts)).digest('hex');
const chapter = (db, id, unit) => db.doc(`nova_chapters/${digest(id, unit)}`);

// The provider normalizer has checked the licence and every page URL. Never
// retain page URLs or trust page counts supplied in an offline history sync.
async function observeChapters(db, tx, item) {
  for (const unit of item.units ?? []) {
    if (!Array.isArray(unit.pages) || !integer(unit.pages.length, 1, 3000)) continue;
    const ref = chapter(db, item.id, unit.id);
    const previous = await tx.get(ref);
    if (previous.get('pages') !== unit.pages.length || previous.get('kind') !== item.kind) {
      tx.set(ref, {pages: unit.pages.length, kind: item.kind});
    }
  }
}

function notify(tx, db, uid) {
  tx.set(db.doc(`quest_states/${uid}`), {uid, progressionAt: FieldValue.serverTimestamp()}, {merge: true});
}

function foundClan(tx, db, uid, now) {
  recordMilestones(tx, uid, now, {foundedClan: 1}, db);
  notify(tx, db, uid);
}

const cinemaRef = (db, item) => db.doc(`nova_cinema/${sha256(item.id)}`);

// A wishlist may be saved from a search tile without ever opening detail.
// Index only normalized, visible results, not arbitrary tracking payloads.
async function observeCinemaPage(db, items) {
  const titles = items.filter(item => ['movie', 'anime', 'donghua', 'series'].includes(item.kind));
  if (!titles.length) return;
  const refs = titles.map(item => cinemaRef(db, item));
  const known = await db.getAll(...refs, {fieldMask: []});
  if (known.every(doc => doc.exists)) return;
  await db.runTransaction(async tx => {
    for (let i = 0; i < titles.length; i++) {
      if (!known[i].exists) await observeCinema(db, tx, titles[i]);
    }
  });
}

async function observeCinema(db, tx, item) {
  const ref = cinemaRef(db, item);
  const previous = (await tx.get(ref)).data();
  const release = typeof item.releaseDate === 'string' && /^\d{4}-\d{2}-\d{2}/.test(item.releaseDate) ?
    Date.parse(item.releaseDate) : NaN;
  const next = {kind: item.kind,
    ended: item.status ? item.status === 'completed' : previous?.ended ?? false,
    episodes: integer(item.episodeCount, 1, 100000) ? item.episodeCount : previous?.episodes ?? 0,
    release: Number.isFinite(release) ? release : previous?.release ?? 0};
  if (Object.keys(next).some(key => previous?.[key] !== next[key])) tx.set(ref, next);
}

async function collectCinema({db, tx, uid}, shared, collection, now) {
  const kind = shared.type === 'nova' ? shared.source : shared.type;
  if (!['movie', 'anime', 'donghua', 'series'].includes(kind)) return;
  const id = shared.type === 'nova' || shared.ref.includes(':') ? shared.ref : `${shared.source}:${shared.ref}`;
  const hash = sha256(id);
  const name = collection?.normalize('NFKC').toLowerCase().trim().replace(/\s+/gu, ' ');
  if (!name && kind !== 'movie') return;
  const receipts = db.collection(`nova_progression/${uid}/activity`);
  const [catalog, movie, title, group] = await tx.getAll(db.doc(`nova_cinema/${hash}`), receipts.doc(`movie_${hash}`),
    ...(name ? [receipts.doc(`curated_${hash}`), receipts.doc(`collection_${sha256(name)}`)] : []));
  if (catalog.get('kind') !== kind) return;
  const movieLibrary = kind === 'movie' && !movie.exists;
  const curated = !!name && !title.exists && !group.exists;
  if (!movieLibrary && !curated) return;
  if (movieLibrary) tx.create(movie.ref, {at: now});
  if (curated) {
    tx.create(title.ref, {at: now});
    tx.create(group.ref, {at: now});
  }
  await badgeActivity(tx, uid, now, {movieLibrary, collection: curated}, db);
}

// Credit only the interval covered by both endpoints' server-timestamped
// heartbeats. Reconnect gaps and one-sided presence cannot extend the clock.
async function directPulse({db, tx, uid}, call, now) {
  const caller = uid === call.callerId;
  const own = Math.floor((caller ? call.callerSeen : call.calleeSeen)?.toMillis?.());
  const peer = Math.floor((caller ? call.calleeSeen : call.callerSeen)?.toMillis?.());
  const start = Math.floor(call.answeredAt?.toMillis?.());
  if (!(own >= start && peer > own && now >= peer && now - own <= 75000)) return;
  for (const id of [call.callerId, call.calleeId]) await badgeActivity(tx, id, peer, {callFrom: own}, db);
}

async function groupPulse(db, peer, others, group, now) {
  if (!peer.up || !peer.recorded || !peer.authorized) return;
  const from = peer.badgePulse;
  if (!others.length) {
    peer.badgePulse = undefined;
    return;
  }
  const hosting = group && peer.room.creator === peer.uid && !peer.hostCredited;
  if (hosting || (from && now - from >= 15000)) {
    await db.runTransaction(async tx => {
      const root = db.collection(`nova_progression/${peer.uid}/activity`);
      const receipt = hosting ? await tx.get(root.doc(`host_${peer.hub.id}`)) : null;
      const host = !!receipt && !receipt.exists;
      if (host) tx.create(receipt.ref, {at: now});
      if (host || from) await badgeActivity(tx, peer.uid, now, {callFrom: from, host}, db);
    });
    if (hosting) peer.hostCredited = true;
  } else if (from) return;
  peer.badgePulse = now;
}

// A shared clock is not a watch-completion receipt. Only overlapping live
// attendance contributes to Together, never to billing, episodes or orbs.
async function togetherActivity({db, tx, uid}, from, until) {
  const checkpoint = db.doc(`nova_progression/${uid}/limits/together`);
  let start = Math.max(from, (await tx.get(checkpoint)).get('through') ?? 0);
  if (start >= until) return;
  tx.set(checkpoint, {through: until});
  while (start < until) {
    const day = windowAt('daily', start);
    const end = Math.min(day.end, until);
    recordMilestones(tx, uid, start, {togetherMillis: end - start}, db);
    tx.set(db.doc(`quest_pending/${day.start}_${uid}`), {uid, at: end - 1});
    start = end;
  }
  notify(tx, db, uid);
}

async function credit(ctx, kind, receipt, now, manga = false) {
  const {tx, db, uid} = ctx;
  const day = windowAt('daily', now).start;
  const row = await tx.get(db.doc(`nova_rank/user/daily/${day}_${uid}`));
  if (row.get(kind) >= (kind === 'reading' ? 20 : 8)) return;
  const latest = db.doc(`nova_progression/${uid}/limits/${kind}`);
  if (now - ((await tx.get(latest)).get('at') ?? 0) < 1000) return;
  tx.set(latest, {at: now});
  tx.set(receipt, {at: now, credited: true});
  recordMilestones(tx, uid, now, {[kind]: 1}, db);
  if (kind === 'reading') await badgeActivity(tx, uid, now, {reading: true, manga}, db);
  tx.set(db.doc(`quest_pending/${day}_${uid}`), {uid, at: now});
  notify(tx, db, uid);
}

async function readingProgress(ctx, updates, now) {
  if (!await ctx.chat()) return;
  const {tx, db, uid} = ctx;
  let completed;
  for (const {item, value} of updates.values()) {
    const resolved = chapter(db, item.id, value.unitId);
    const ref = db.doc(`nova_progression/${uid}/activity/read_${resolved.id}`);
    const [source, receipt] = await tx.getAll(resolved, ref);
    if (receipt.get('credited') || source.get('kind') !== item.kind || source.get('pages') !== value.total) continue;
    if (!receipt.exists) {
      if (!value.complete && value.position <= Math.ceil(value.total / 2)) tx.create(ref, {startedAt: now});
      continue;
    }
    // A single imported completion (or a batch of invented client timestamps)
    // is not evidence of reading. Require two distinct, paced server syncs.
    if (value.complete && value.position === value.total && now - receipt.get('startedAt') >= Math.max(5000, value.total * 750)) {
      completed ??= {ref, manga: item.kind !== 'novel'};
    }
  }
  if (completed) await credit(ctx, 'reading', completed.ref, now, completed.manga);
}

// A saved track is a discovery, not a play. Existing wishlist validation checks
// its canonical source, identity, URL and duplicate key before this callback.
async function collectTrack(ctx, track, now) {
  if (track.source !== 'youtube') return;
  const receipt = ctx.db.doc(`nova_progression/${ctx.uid}/activity/music_${digest(track.ref)}`);
  if (!(await ctx.tx.get(receipt)).exists) await credit(ctx, 'music', receipt, now);
}

module.exports = {observeChapters, observeCinema, observeCinemaPage, collectCinema, readingProgress, collectTrack, notify,
  badgeActivity, prepareReaction, directPulse, groupPulse, togetherActivity, foundClan};
