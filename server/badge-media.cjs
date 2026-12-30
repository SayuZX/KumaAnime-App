'use strict';

const {createHash, randomUUID} = require('node:crypto');
const {db} = require('../functions/lib/src/core/firebase.js');
const {periods, windowAt} = require('../functions/lib/src/quests/progress.js');
const {worldIdentity} = require('../functions/lib/src/world/worldLogic.js');
const {worldMetrics, projectWorld} = require('../functions/lib/src/world/badgeProgress.js');
const {allow, exact, fail, integer, list, uidKey, valid} = require('./nova-access-common.cjs');
const {notify} = require('./progression-activity.cjs');

const dayMs = 86400000;
const qualifyMs = 30000;
const key = value => typeof value === 'string' && /^[a-f0-9]{64}$/.test(value);
const track = value => typeof value === 'string' && /^[A-Za-z0-9_-]{11}$/.test(value);
const digest = (uid, value) => createHash('sha256').update(`${uid}:${value}`).digest('hex');
const library = uid => db.collection(`nova_progression/${uid}/music`);
const summary = uid => library(uid).doc('summary');
const playlists = uid => db.collection(`nova_progression/${uid}/musicLists`);

function windows(state, now) {
  const result = {};
  for (const period of periods) {
    const at = windowAt(period, now).start;
    if (state[period]?.at !== at) state[period] = {at};
    result[period] = state[period];
  }
  return result;
}

function add(row, field) {
  row[field] = (row[field] ?? 0) + 1;
}

// The active ticket is single-use, account-wide, and issued only by this server.
// Samples establish continuity, not credit: gaps, seeks and buffering never make
// the wall clock run faster, even at 2x or when two devices play at once.
async function listen(tx, uid, state, media, now) {
  const {op, position, rate, session} = media;
  const first = op === 'start';
  valid(exact(media, first ? ['op', 'track', 'position', 'rate', 'session'] : ['op', 'ticket', 'position', 'rate']) &&
    integer(position, 0, 24 * 3600000) && integer(rate, 250, 2000));
  if (first) {
    valid(track(media.track) && key(session));
    const id = digest(uid, media.track);
    const active = state.player;
    if (state.lastStart && now - state.lastStart < 1000) fail('resource-exhausted', 'music_start_rate');
    state.lastStart = now;
    state.player = {id, session, at: now, position, rate, ticket: randomUUID(),
      heard: active?.id === id && active.session === session && now - active.at < 300000 ? active.heard : 0};
    return false;
  }
  const player = state.player;
  if (!player || player.ticket !== media.ticket) fail('aborted', 'music_ticket_expired');
  const elapsed = now - player.at;
  const advance = (position - player.position) * 1000 / player.rate;
  const continuous = elapsed >= 500 && elapsed <= 45000 && advance > 0 && advance <= elapsed + 2500;
  let remaining = continuous ? Math.floor(Math.min(elapsed, advance)) : 0;
  Object.assign(player, {ticket: randomUUID(), at: now, position, rate});
  if (remaining < 500) return false;
  const qualified = player.heard < qualifyMs && player.heard + remaining >= qualifyMs;
  const ref = library(uid).doc(`track_${player.id}`);
  const receipt = qualified ? (await tx.get(ref)).data() ?? {} : null;
  const pending = [];
  if (qualified && receipt.all === undefined) {
    const [favorite, lists] = await Promise.all([
      tx.get(library(uid).doc(`favorite_${player.id}`)),
      tx.get(playlists(uid).where('pending', 'array-contains', player.id)),
    ]);
    if (favorite.exists) pending.push(favorite);
    pending.push(...lists.docs);
  }
  let changed = false;
  // Split a pulse at midnight. All quest boundaries, including seasons, use UTC days.
  while (remaining) {
    const at = now - remaining;
    const rows = windows(state, at);
    const span = Math.min(remaining, rows.daily.at + dayMs - at);
    remaining -= span;
    const before = rows.daily.ms ?? 0;
    const counted = Math.min(span, Math.max(0, 16 * 3600000 - before));
    if (!counted) continue;
    for (const row of Object.values(rows)) row.ms = (row.ms ?? 0) + counted;
    if (Math.floor(before / 60000) !== Math.floor(rows.daily.ms / 60000)) changed = true;
    if (before < qualifyMs && rows.daily.ms >= qualifyMs) {
      state.streak = state.lastDay === rows.daily.at - dayMs ? state.streak + 1 : 1;
      state.lastDay = rows.daily.at;
      for (const row of Object.values(rows)) {
        const days = row.at === 0 ? state.streak : Math.min(state.streak, 1 + (rows.daily.at - row.at) / dayMs);
        row.musicStreak = Math.max(row.musicStreak ?? 0, days);
      }
      changed = true;
    }
    const newlyHeard = player.heard < qualifyMs && player.heard + counted >= qualifyMs;
    player.heard += counted;
    if (!newlyHeard || receipt.lastSession === player.session) continue;
    for (const [period, row] of Object.entries(rows)) {
      add(row, 'musicTracks');
      if (receipt[period] !== row.at) add(row, 'musicUnique');
      receipt[period] = row.at;
    }
    receipt.lastSession = player.session;
    tx.set(ref, receipt);
    for (const doc of pending) {
      const entry = doc.data();
      entry.pending = entry.pending.filter(item => item !== player.id);
      qualifyLibrary(rows, entry, now);
      tx.set(doc.ref, entry);
    }
    changed = true;
  }
  return changed;
}

function qualifyLibrary(rows, entry, now) {
  const verified = entry.tracks.length - entry.pending.length;
  if (verified <= (entry.best ?? 0)) return;
  for (const row of Object.values(rows)) {
    if (!entry.best) add(row, entry.favorite ? 'musicFavorites' : 'musicPlaylists');
    if (!entry.favorite) row.musicPlaylistSize = Math.max(row.musicPlaylistSize ?? 0, verified);
  }
  entry.best = verified;
  entry.qualifiedAt = now;
}

async function saveLibrary(tx, uid, state, media, now) {
  const favorite = media.op === 'favorite';
  valid(favorite ? exact(media, ['op', 'track']) && track(media.track) :
    media.op === 'playlist' && exact(media, ['op', 'playlist', 'tracks']) && key(media.playlist) &&
    list(media.tracks, 500) && media.tracks.length > 0 && media.tracks.every(track));
  const id = favorite ? `favorite_${digest(uid, media.track)}` : `playlist_${media.playlist}`;
  const ref = (favorite ? library(uid) : playlists(uid)).doc(id);
  const previous = await tx.get(ref);
  const tracks = favorite ? [digest(uid, media.track)] : [...new Set(media.tracks)].map(item => digest(uid, item));
  if (previous.exists && (favorite || tracks.length <= previous.get('tracks').length &&
      tracks.every(item => previous.get('tracks').includes(item)))) return false;
  const rows = windows(state, now);
  const limit = favorite ? 'favoritesSaved' : 'listsSaved';
  if (!previous.exists) {
    if (rows.daily[limit] >= (favorite ? 150 : 20)) fail('resource-exhausted', 'music_library_limit');
    add(rows.daily, limit);
  }
  // A syntactically valid ID is not evidence that this account has heard it.
  // Either order works: a later first qualified play settles all pending edits.
  const fingerprint = favorite ? null : digest(uid, tracks.slice().sort().join(':'));
  if (!favorite) {
    const same = await tx.get(playlists(uid).where('fingerprint', '==', fingerprint).limit(1));
    if (same.docs.some(item => item.id !== id)) return false;
  }
  const played = await tx.getAll(...tracks.map(item => library(uid).doc(`track_${item}`)));
  const pending = tracks.filter((_, index) => !played[index].exists);
  const entry = {at: now, favorite, tracks, pending, best: previous.get('best') ?? 0, ...(favorite ? {} : {fingerprint})};
  qualifyLibrary(rows, entry, now);
  tx.set(ref, entry);
  return true;
}

async function mediaAction(tx, uid, input) {
  allow(uidKey(uid) && input.owner === uid);
  valid(input.action === 'badgeMedia' && exact(input, ['owner', 'action', 'media']));
  const media = input.media;
  const now = Date.now();
  const ref = summary(uid);
  const state = (await tx.get(ref)).data() ?? {};
  const listening = media?.op === 'start' || media?.op === 'pulse';
  valid(listening || media?.op === 'favorite' || media?.op === 'playlist');
  const calls = (state.calls ?? []).filter(at => now - at < 60000);
  if (calls.length >= 60) fail('resource-exhausted', 'music_rate');
  const changed = listening ? await listen(tx, uid, state, media, now) : await saveLibrary(tx, uid, state, media, now);
  if (listening || changed) {
    calls.push(now);
    state.calls = calls;
    tx.set(ref, state);
    if (changed) notify(tx, db, uid);
  }
  return listening ? {ticket: state.player.ticket} : {saved: true};
}

async function mediaMetrics(tx, uid, user, account, now) {
  const [music, world] = await tx.getAll(summary(uid), db.doc(`nova_progression/${uid}/world/summary`));
  const rows = windows(music.data() ?? {}, now);
  const result = worldMetrics(world.data() ?? {}, now);
  for (const [period, row] of Object.entries(rows)) {
    const out = result[period];
    out.musicSeconds = Math.floor((row.ms ?? 0) / 1000);
    for (const metric of ['musicTracks', 'musicUnique', 'musicStreak', 'musicFavorites', 'musicPlaylists', 'musicPlaylistSize']) {
      out[metric] = row[metric] ?? 0;
    }
  }
  // The old profile wishlist is a separate, validated source. Never count the
  // same YouTube identity in both the private library and the public wishlist.
  const wishes = await tx.get(db.collection(`users/${uid}/profileWishlist`).where('type', '==', 'music')
    .where('favorite', '==', true).where('shared.source', '==', 'youtube').select('shared').limit(500));
  const ids = new Set(wishes.docs.map(doc => doc.get('shared')?.ref).filter(track));
  if (ids.size) {
    const refs = Array.from(ids, id => digest(uid, id));
    const heard = await tx.getAll(...refs.map(id => library(uid).doc(`track_${id}`)));
    const eligible = refs.filter((_, i) => heard[i].exists);
    if (eligible.length) {
      const old = await tx.getAll(...eligible.map(id => library(uid).doc(`favorite_${id}`)));
      result.all.musicFavorites += old.filter(doc => !doc.exists).length;
    }
  }
  return result;
}

// The dedicated server is the only producer. Its private reverse mapping and
// snapshot compare-and-swap are checked in the same transaction as these facts.
async function dedicatedMedia(tx, root, changes) {
  const ids = Object.keys(changes);
  valid(ids.length <= 256 && ids.every(id => /^[0-9a-f]{24}$/.test(id)));
  if (!ids.length) return null;
  const identities = await tx.getAll(...ids.map(id => root.collection('identities').doc(id)));
  const uids = identities.map(doc => {
    const uid = doc.get('uid');
    allow(uidKey(uid) && worldIdentity(uid).id === doc.id);
    return uid;
  });
  const docs = await tx.getAll(...uids.map(uid => db.doc(`nova_progression/${uid}/world/summary`)));
  const now = Date.now();
  return () => {
    for (const [i, doc] of docs.entries()) projectWorld(tx, doc, uids[i], changes[ids[i]], now);
  };
}

module.exports = {mediaMetrics, mediaAction, dedicatedMedia};
