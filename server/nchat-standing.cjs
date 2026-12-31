'use strict';

const {db} = require('../functions/lib/src/core/firebase.js');
const {sha256} = require('../functions/lib/src/core/hash.js');
const {standingLevels, normalizeStanding, restrictions, standingBlocks} = require('../functions/lib/src/nchat/standing.js');
const {allow, valid, exact, only, fail, identity, integer, uidKey, pick, FieldValue} = require('./nova-access-common.cjs');
const {endRestrictedCalls} = require('./direct-call-expiry.cjs');
const {ADMIN, rank, account, canModerate, canAct, userInfo, note, rowFeatures, due, canReview, canRevoke,
  violationView, audit, notify} = require('./nchat-moderation-policy.cjs');
const {prepareQueues, searchUsers, dashboard, work} = require('./nchat-moderation-queues.cjs');
const {caseId, nonce, getReport, decideReport, moderate, resolveSuspension} = require('./nchat-moderation.cjs');
const {publicPosts} = require('./moderated-content.cjs');

const violations = db.collection('nchat_violations');
const schedule = db.collection('nchat_standing_due');
const fields = ['id', 'uid', 'level', 'reason', 'createdAt', 'expiresAt', 'endedAt', 'status', 'appeal', 'legacy',
  'operation', 'features', 'category', 'severity'];
const visible = row => pick(row, fields);
const active = row => row.status === 'active';
const actions = new Map([
  ['get', []], ['inspect', ['targetUid']], ['queue', []], ['dashboard', []], ['users', ['query']],
  ['dossier', ['targetUid']], ['decide', ['id', 'decision', 'reason']], ['suspension', ['id', 'decision', 'reason']],
  ['issue', ['targetUid', 'level', 'reason', 'durationMinutes', 'requestId']],
  ['appeal', ['id', 'text']], ['revoke', ['id', 'reason']], ['review', ['id', 'decision', 'reason']],
]);

function effective(rows) {
  let rank = 0, next = null, last = 0, permanent = false, inherited = 0;
  const custom = new Set();
  for (const row of rows) {
    if (!active(row)) continue;
    const index = standingLevels.indexOf(row.level);
    rank = Math.max(rank, index);
    if (row.features) for (const feature of row.features) custom.add(feature);
    else inherited = Math.max(inherited, index);
    if (row.expiresAt === null) permanent = true;
    else {
      next = Math.min(next ?? row.expiresAt, row.expiresAt);
      last = Math.max(last, row.expiresAt);
    }
  }
  const restricted = [...new Set([...restrictions(standingLevels[inherited]), ...custom])];
  return {standing: standingLevels[rank], restricted, next, until: permanent || !last ? null : last};
}

function record(ctx, row, action, reason = '', decision = null) {
  const ref = violations.doc(row.id);
  const system = action === 'expire' || action === 'legacy';
  if (action === 'issue' || action === 'legacy') {
    row.hasRestrictions = rowFeatures(row).length > 0;
    ctx.rows.unshift(row);
    ctx.tx.create(ref, row);
  } else ctx.tx.set(ref, row);
  const after = effective(ctx.rows);
  const operation = action === 'issue' ? row.operation ?? action : action;
  audit(system ? {...ctx, actor: null} : ctx, row.id, operation, reason, ref,
    {level: row.level, expiresAt: row.expiresAt, decision, ...pick(row, ['reportId']),
      ...(action === 'issue' && pick(row, ['evidence', 'source']))},
    {fromStatus: ctx.standing, toStatus: after.standing});
  Object.assign(ctx, after, {changed: true});
  if (action !== 'legacy' && action !== 'appeal') notify(ctx, operation, row.id, reason || row.reason, row);
}

async function load(ctx) {
  const {tx, uid, profile, now} = ctx;
  const standing = normalizeStanding(profile.standing);
  if (!standing) fail('failed-precondition', 'unknown_standing');
  // Drive the lookup from the indexed owner, not the global date index.
  const history = await tx.get(violations.where('uid', '==', uid));
  const rows = history.docs.map(doc => doc.data()).sort((a, b) => b.createdAt - a.createdAt);
  Object.assign(ctx, {rows, standing, restricted: effective(rows).restricted});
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
  const {tx, uid, profile, standing, next, until, restricted} = ctx;
  const patch = {standing, standingRestrictions: restricted, standingUntilMs: until, standingRevision: FieldValue.increment(1)};
  if (standingBlocks(patch, 'calls') && (!standingBlocks(profile, 'calls') || !profile.standingRevision)) {
    await endRestrictedCalls(tx, db, uid);
  }
  tx.update(db.doc(`users/${uid}`), patch);
  if (next === null) tx.delete(schedule.doc(uid));
  else tx.set(schedule.doc(uid), {dueAt: next});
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
    actorUid: ctx.actor, actorType: ctx.rank === ADMIN ? 'admin' : 'moderator', endedAt: null, status: 'active', appeal: null,
    ...pick(data, ['operation', 'features', 'category', 'severity', 'evidence', 'source', 'reportId', 'requestedBy'])}, 'issue', reason);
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
    record(ctx, row, action, value);
    return;
  }
  const reason = note(data.reason);
  if (action === 'review') {
    valid(decision === 'approved' || decision === 'rejected');
    if (row.reviewedBy === actor && appeal?.status === decision && appeal.reason === reason) return;
    if (appeal?.status !== 'pending') fail('failed-precondition', 'appeal_not_pending');
    allow(canReview(ctx, row));
    row.reviewedBy = actor;
  } else {
    if (row.revokedBy === actor && row.revokeReason === reason) return;
    if (!active(row)) fail('failed-precondition', 'violation_inactive');
    allow(canRevoke(ctx, row));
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
  let prepared = false;
  async function run({auth, data}) {
    const actor = identity(auth?.token);
    allow(actor === auth.uid && auth.token.firebase.sign_in_provider !== 'anonymous' && data?.owner === actor);
    const {action} = data;
    if (!['moderate', 'work', 'posts'].includes(action)) {
      valid(actions.has(action) && exact(data, ['owner', 'action', ...actions.get(action)]));
    }
    const staff = action !== 'get' && action !== 'appeal';
    // SQLite transactions publish writes only at commit. Start all queue reads on the migrated indexes.
    if (staff && !prepared) {
      await db.runTransaction(async tx => {
        allow(canModerate((await tx.get(db.doc(`users/${actor}`))).data()));
        await prepareQueues({db, tx, now: clock()});
      });
      prepared = true;
    }
    return db.runTransaction(async tx => {
      const now = clock();
      const caller = (await tx.get(db.doc(`users/${actor}`))).data();
      account(caller);
      const ctx = {db, tx, actor, rank: rank(caller), now};
      if (staff) {
        allow(canModerate(caller));
        if (action === 'issue') allow(ctx.rank === ADMIN);
      }
      if (action === 'dashboard') return dashboard(ctx);
      if (action === 'users') return searchUsers(ctx, data.query);
      if (action === 'work') return work(ctx, data);
      if (action === 'decide') {
        await decideReport(ctx, await getReport(ctx, data.id), data.decision, note(data.reason));
        return {id: data.id};
      }
      if (action === 'queue') {
        const pending = await tx.get(violations.where('kind', '==', 'pending').orderBy('appeal.submittedAt'));
        const eligible = [];
        for (const doc of pending.docs) {
          const row = doc.data();
          const profile = (await tx.get(db.doc(`users/${row.uid}`))).data();
          if (!canReview({...ctx, profile}, row)) continue;
          if (due(row, now)) Object.assign(row, {status: 'expired', endedAt: row.expiresAt});
          eligible.push(visible(row));
        }
        return {serverTimeMs: now, violations: eligible};
      }
      let uid = actor, id, previous;
      if (['issue', 'inspect', 'dossier', 'posts', 'moderate'].includes(action)) {
        uid = data.targetUid;
        valid(uidKey(uid));
        if (action === 'issue') {
          valid(nonce(data.requestId));
          id = sha256(`issue:${actor}:${data.requestId}`);
          previous = (await tx.get(violations.doc(id))).data();
        }
      } else if (action !== 'get') {
        id = data.id;
        valid(caseId(id));
        const ref = action === 'suspension' ? db.doc(`nchat_suspensions/${id}`) : violations.doc(id);
        previous = (await tx.get(ref)).data();
        if (action === 'appeal') allow(previous?.uid === actor);
        if (!previous) fail('not-found', 'violation_missing');
        uid = previous.uid;
      }
      const profile = uid === actor ? caller : (await tx.get(db.doc(`users/${uid}`))).data();
      account(profile);
      Object.assign(ctx, {uid, profile});
      if (staff) {
        allow(uid !== actor);
        if (action !== 'inspect' && action !== 'dossier') allow(canAct(ctx, uid, profile));
      }
      if (action === 'posts') {
        valid(only(data, ['owner', 'action', 'targetUid', 'cursor']));
        return publicPosts(ctx, data);
      }
      await load(ctx);
      if (action === 'issue') issue(ctx, data, id, previous);
      else if (action === 'moderate') ({id} = await moderate(ctx, data, issue));
      else if (action === 'suspension') await resolveSuspension(ctx, previous, data, issue);
      else if (id) change(ctx, data, ctx.rows.find(row => row.id === id));
      await persist(ctx);
      if (id) return {id};
      const result = {standing: ctx.standing, restricted: ctx.restricted, serverTimeMs: now};
      if (action === 'dossier') return {...result, admin: ctx.rank === ADMIN,
        user: {...userInfo(ctx, uid, profile), standing: ctx.standing}, violations: ctx.rows.map(row => violationView(ctx, row))};
      return {...result, violations: ctx.rows.map(visible)};
    });
  }

  async function refresh(uid) {
    await db.runTransaction(async tx => {
      const now = clock();
      const expiry = await tx.get(schedule.doc(uid));
      if (!expiry.exists || expiry.get('dueAt') > now) return;
      const profile = (await tx.get(db.doc(`users/${uid}`))).data();
      if (!profile) return tx.delete(schedule.doc(uid));
      await persist(await load({tx, db, actor: null, uid, profile, now}));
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
