'use strict';

const {createHash} = require('node:crypto');
const {FieldValue, integer} = require('./nova-access-common.cjs');
const {recordMilestones, windowAt} = require('../functions/lib/src/quests/progress.js');

const digest = (...parts) => createHash('sha256').update(JSON.stringify(parts)).digest('hex');
const chapter = (db, id, unit) => db.doc(`nova_chapters/${digest(id, unit)}`);

// The provider normalizer has checked the licence and every page URL. Never
// retain page URLs or trust page counts supplied in an offline history sync.
async function observeChapters(db, tx, item) {
  for (const unit of item.units ?? []) {
    if (!Array.isArray(unit.pages) || !integer(unit.pages.length, 2, 3000)) continue;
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

async function credit(ctx, kind, receipt, now) {
  const {tx, db, uid} = ctx;
  const day = windowAt('daily', now).start;
  const row = await tx.get(db.doc(`nova_rank/user/daily/${day}_${uid}`));
  if (row.get(kind) >= (kind === 'reading' ? 20 : 8)) return;
  const latest = db.doc(`nova_progression/${uid}/limits/${kind}`);
  if (now - ((await tx.get(latest)).get('at') ?? 0) < 1000) return;
  tx.set(latest, {at: now});
  tx.set(receipt, {at: now, credited: true});
  recordMilestones(tx, uid, now, {[kind]: 1}, db);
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
      completed ??= ref;
    }
  }
  if (completed) await credit(ctx, 'reading', completed, now);
}

// A saved track is a discovery, not a play. Existing wishlist validation checks
// its canonical source, identity, URL and duplicate key before this callback.
async function collectTrack(ctx, track, now) {
  if (track.source !== 'youtube') return;
  const receipt = ctx.db.doc(`nova_progression/${ctx.uid}/activity/music_${digest(track.ref)}`);
  if (!(await ctx.tx.get(receipt)).exists) await credit(ctx, 'music', receipt, now);
}

module.exports = {observeChapters, readingProgress, collectTrack, notify};
