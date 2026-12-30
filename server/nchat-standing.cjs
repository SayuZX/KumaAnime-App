'use strict';

const {db} = require('../functions/lib/src/core/firebase.js');
const {sha256} = require('../functions/lib/src/core/hash.js');
const {writeAudit} = require('../functions/lib/src/core/audit.js');
const {isAdminRole} = require('../functions/lib/src/core/guards.js');
const {asStringList} = require('../functions/lib/src/core/values.js');
const {enqueueNotification} = require('../functions/lib/src/nchat/outbox.js');
const {standingLevels, normalizeStanding, restrictions, standingBlocks} = require('../functions/lib/src/nchat/standing.js');
const {allow, valid, exact, fail, identity, integer, text, uidKey, roleOf, pick, FieldValue} = require('./nova-access-common.cjs');
const {endRestrictedCalls} = require('./direct-call-expiry.cjs');

const violations = db.collection('nchat_violations');
const schedule = db.collection('nchat_standing_due');
const fields = ['id', 'uid', 'level', 'reason', 'createdAt', 'expiresAt', 'endedAt', 'status', 'appeal', 'legacy'];
const visible = row => pick(row, fields);
const active = row => row.status === 'active';
const due = (row, now) => active(row) && row.expiresAt !== null && row.expiresAt <= now;
const actions = new Map([
  ['get', []], ['inspect', ['targetUid']], ['queue', []],
  ['issue', ['targetUid', 'level', 'reason', 'durationMinutes', 'requestId']],
  ['appeal', ['id', 'text']], ['revoke', ['id', 'reason']], ['review', ['id', 'decision', 'reason']],
]);

function note(value) {
  valid(text(value, 1000) && value.replace(/\p{Cf}/gu, '').trim());
  return value.trim();
}

function account(profile) {
  if (!profile || profile.deletedAt) fail('not-found', 'user_missing');
  allow(profile.anonymous !== true && profile.provider !== 'anonymous' && roleOf(profile) !== 'guest');
}

function effective(rows) {
  let rank = 0, next = null, last = 0, permanent = false;
  for (const row of rows) {
    if (!active(row)) continue;
    rank = Math.max(rank, standingLevels.indexOf(row.level));
    if (row.expiresAt === null) permanent = true;
    else {
      next = Math.min(next ?? row.expiresAt, row.expiresAt);
      last = Math.max(last, row.expiresAt);
    }
  }
  return {standing: standingLevels[rank], next, until: permanent || !last ? null : last};
}

function record(ctx, row, action, reason = '', decision = null) {
  const {tx, actor, uid} = ctx;
  const ref = violations.doc(row.id);
  const system = action === 'expire' || action === 'legacy';
  const adding = action === 'issue' || action === 'legacy';
  if (adding) {
    ctx.rows.unshift(row);
    tx.create(ref, row);
  } else tx.set(ref, row);
  const after = effective(ctx.rows);
  writeAudit(tx, {category: 'standing', action, actorType: system ? 'system' : action === 'appeal' ? 'user' : 'admin',
    actorUid: system ? null : actor, subjectUid: uid, refPath: ref.path, fromStatus: ctx.standing,
    toStatus: after.standing, reasons: reason ? [reason] : [],
    metadata: {id: row.id, level: row.level, expiresAt: row.expiresAt, decision}});
  ctx.changed = true;
  ctx.standing = after.standing;
  ctx.next = after.next;
  ctx.until = after.until;
  if (action !== 'legacy' && action !== 'appeal') ctx.notify = true;
}

async function load(tx, actor, uid, profile, now) {
  const standing = normalizeStanding(profile.standing);
  if (!standing) fail('failed-precondition', 'unknown_standing');
  // Drive the lookup from the indexed owner, not the global date index.
  const history = await tx.get(violations.where('uid', '==', uid));
  const rows = history.docs.map(doc => doc.data()).sort((a, b) => b.createdAt - a.createdAt);
  const ctx = {tx, actor, uid, profile, now, standing, rows};
  // Imported profiles only had a level. Preserve it as an appealable sanction
  // without inventing an incident time, moderator, reason or recovery date.
  if (!rows.length && standing !== 'all_good') {
    record(ctx, {id: sha256(`legacy:${uid}`), uid, level: standing, reason: '', createdAt: null,
      expiresAt: null, endedAt: null, status: 'active', appeal: null, legacy: true}, 'legacy');
  }
  for (const row of rows) {
    if (!due(row, now)) continue;
    row.status = 'expired';
    row.endedAt = row.expiresAt;
    record(ctx, row, 'expire');
  }
  return ctx;
}

async function persist(ctx) {
  if (!ctx.changed) return;
  const {tx, uid, profile, standing, next, until, notify} = ctx;
  const owner = db.doc(`users/${uid}`);
  if (standingBlocks({standing}, 'calls') && (!standingBlocks(profile, 'calls') || !profile.standingRevision)) {
    await endRestrictedCalls(tx, db, uid);
  }
  tx.update(owner, {standing, standingUntilMs: until, standingRevision: FieldValue.increment(1)});
  if (next === null) tx.delete(schedule.doc(uid));
  else tx.set(schedule.doc(uid), {dueAt: next});
  if (notify) {
    const ref = owner.collection('notifications').doc();
    tx.create(ref, {kind: 'standing', payload: {status: standing}, read: false, createdAt: FieldValue.serverTimestamp()});
    enqueueNotification(tx, ref, 'standing');
  }
}

function issue(ctx, data, id, previous) {
  const {level, durationMinutes} = data;
  const reason = note(data.reason);
  valid(standingLevels.indexOf(level) > 0 && integer(durationMinutes, level === 'suspended' ? 0 : 1, 5256000));
  const duration = durationMinutes * 60000;
  if (previous) {
    if (previous.uid !== ctx.uid || previous.level !== level || previous.reason !== reason ||
        (previous.expiresAt === null ? 0 : previous.expiresAt - previous.createdAt) !== duration) {
      fail('already-exists', 'request_conflict');
    }
    return;
  }
  record(ctx, {id, uid: ctx.uid, level, reason, createdAt: ctx.now, expiresAt: duration ? ctx.now + duration : null,
    endedAt: null, status: 'active', appeal: null}, 'issue', reason);
}

function change(ctx, data, row) {
  const {action, decision} = data;
  const {actor, now} = ctx;
  const appeal = row.appeal;
  if (action === 'appeal') {
    const value = note(data.text);
    if (appeal?.text === value) return;
    if (appeal) fail('already-exists', 'appeal_submitted');
    if (!active(row)) fail('failed-precondition', 'violation_inactive');
    row.appeal = {text: value, status: 'pending', submittedAt: now, reviewedAt: null, reason: null};
    row.kind = 'pending';
    record(ctx, row, action);
    return;
  }
  const reason = note(data.reason);
  if (action === 'review') {
    valid(decision === 'approved' || decision === 'rejected');
    if (row.reviewedBy === actor && appeal?.status === decision && appeal.reason === reason) return;
    if (appeal?.status !== 'pending') fail('failed-precondition', 'appeal_not_pending');
    row.reviewedBy = actor;
  } else {
    if (row.revokedBy === actor && row.revokeReason === reason) return;
    if (!active(row)) fail('failed-precondition', 'violation_inactive');
    row.revokedBy = actor;
    row.revokeReason = reason;
  }
  if (appeal?.status === 'pending') {
    Object.assign(appeal, {status: decision ?? 'approved', reviewedAt: now, reason});
    delete row.kind;
  }
  if (decision !== 'rejected' && active(row)) {
    row.status = 'revoked';
    row.endedAt = now;
  }
  record(ctx, row, action, reason, decision ?? appeal?.status ?? null);
}

function createStanding(clock = Date.now) {
  async function run({auth, data}) {
    const actor = identity(auth?.token);
    allow(actor === auth.uid && auth.token.firebase.sign_in_provider !== 'anonymous' && data?.owner === actor);
    const {action} = data;
    valid(actions.has(action) && exact(data, ['owner', 'action', ...actions.get(action)]));
    return db.runTransaction(async tx => {
      const now = clock();
      const caller = (await tx.get(db.doc(`users/${actor}`))).data();
      account(caller);
      if (action !== 'get' && action !== 'appeal') {
        allow(!standingBlocks(caller, 'nchat') && isAdminRole(roleOf(caller), asStringList(caller.permissions).map(p => p.toLowerCase())));
      }
      if (action === 'queue') {
        const pending = await tx.get(violations.where('kind', '==', 'pending').orderBy('appeal.submittedAt'));
        return {serverTimeMs: now, violations: pending.docs.map(doc => {
          const row = visible(doc.data());
          if (due(row, now)) Object.assign(row, {status: 'expired', endedAt: row.expiresAt});
          return row;
        })};
      }
      let uid = actor, id, previous;
      if (action === 'issue' || action === 'inspect') {
        uid = data.targetUid;
        valid(uidKey(uid));
        if (action === 'issue') {
          valid(typeof data.requestId === 'string' && /^[a-f0-9]{32}$/.test(data.requestId));
          id = sha256(`issue:${actor}:${data.requestId}`);
          previous = (await tx.get(violations.doc(id))).data();
        }
      } else if (action !== 'get') {
        id = data.id;
        valid(typeof id === 'string' && /^[a-f0-9]{64}$/.test(id));
        previous = (await tx.get(violations.doc(id))).data();
        if (action === 'appeal') allow(previous?.uid === actor);
        if (!previous) fail('not-found', 'violation_missing');
        uid = previous.uid;
      }
      if (id && action !== 'appeal') allow(uid !== actor);
      const profile = uid === actor ? caller : (await tx.get(db.doc(`users/${uid}`))).data();
      account(profile);
      const ctx = await load(tx, actor, uid, profile, now);
      if (action === 'issue') issue(ctx, data, id, previous);
      else if (id) change(ctx, data, ctx.rows.find(row => row.id === id));
      await persist(ctx);
      if (id) return {id};
      return {standing: ctx.standing, restricted: restrictions(ctx.standing), violations: ctx.rows.map(visible), serverTimeMs: now};
    });
  }

  async function refresh(uid) {
    await db.runTransaction(async tx => {
      const now = clock();
      const expiry = await tx.get(schedule.doc(uid));
      if (!expiry.exists || expiry.get('dueAt') > now) return;
      const profile = (await tx.get(db.doc(`users/${uid}`))).data();
      if (!profile) return tx.delete(schedule.doc(uid));
      await persist(await load(tx, null, uid, profile, now));
    });
  }

  async function canWatch(uid, anonymous) {
    if (!uidKey(uid)) return false;
    const ref = db.doc(`users/${uid}`);
    const [account, security, expiry] = await db.getAll(ref, db.doc(`nchat_security/${uid}`), schedule.doc(uid));
    if (security.get('deleted') || security.get('deleting')) return false;
    const expired = expiry.get('dueAt') <= clock();
    if (expired) await refresh(uid);
    const profile = (expired ? await ref.get() : account).data();
    if (!profile) return anonymous && !expiry.exists;
    if (profile.deletedAt || (profile.uid && profile.uid !== uid)) return false;
    if (anonymous && (profile.anonymous !== true || (profile.provider && profile.provider !== 'anonymous'))) return false;
    return !standingBlocks(profile, 'watch');
  }

  async function expire() {
    const due = await schedule.where('dueAt', '<=', clock()).select().limit(100).get();
    for (const doc of due.docs) await refresh(doc.id);
  }

  function start() {
    let timer, stopped = false;
    async function sweep() {
      try { await expire(); }
      catch (error) { console.error('nchat_standing_expiry', error.code ?? error.name); }
      if (!stopped) timer = setTimeout(sweep, 10000).unref();
    }
    void sweep();
    return () => { stopped = true; clearTimeout(timer); };
  }
  return {run, refresh, expire, start, canWatch};
}

module.exports = {createStanding, nchatStanding: createStanding()};
