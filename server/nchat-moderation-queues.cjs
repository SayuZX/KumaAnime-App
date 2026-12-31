'use strict';

const {asMillis} = require('../functions/lib/src/core/values.js');
const {allow, valid, fail, only, segment, uidKey, text, pick} = require('./nova-access-common.cjs');
const {reportEvidence} = require('./moderated-content.cjs');
const {ADMIN, reportTypes, reportStates, registered, userInfo, canAct, reportPermissions, violationView,
  historyView, due} = require('./nchat-moderation-policy.cjs');

const reportQueues = new Set([...reportStates, 'mine', 'reports']);
const pageSize = 24;

// The first version of reports omitted status. Backfill once, including the original
// issuer of admin sanctions, so a pending appeal cannot go back to that officer.
async function prepareQueues(ctx) {
  const {db, tx} = ctx;
  const checkpoint = db.doc('nchat_checkpoints/moderation_v1');
  if ((await tx.get(checkpoint)).exists) return;
  const reports = db.collection('reports').where('type', 'in', reportTypes);
  const violations = db.collection('nchat_violations');
  for (const query of [reports, violations]) {
    let next = query;
    for (;;) {
      const page = await tx.get(next.limit(200));
      for (const doc of page.docs) {
        const row = doc.data();
        if (query === reports) {
          if (!row.status) tx.update(doc.ref, {status: 'pending'});
        } else if (row.hasRestrictions === undefined) {
          const patch = {hasRestrictions: true};
          if (!row.legacy && !row.actorUid) {
            const log = await tx.get(db.collection('audit_logs').where('subjectUid', '==', row.uid)
              .where('action', '==', 'issue').where('refPath', '==', doc.ref.path).limit(1));
            if (!log.empty) Object.assign(patch, {actorUid: log.docs[0].get('actorUid'), actorType: 'admin'});
          }
          tx.update(doc.ref, patch);
        }
      }
      if (page.size < 200) break;
      next = query.startAfter(page.docs.at(-1));
    }
  }
  tx.create(checkpoint, {completedAt: ctx.now});
}

async function searchUsers(ctx, query) {
  valid(text(query, 128));
  const term = query.trim().replace(/^@/, '');
  valid(term);
  const users = ctx.db.collection('users');
  const results = new Map();
  function add(doc) {
    if (!doc.exists || doc.id === ctx.actor || results.has(doc.id) || !uidKey(doc.id)) return;
    const profile = doc.data();
    if (registered(profile)) results.set(doc.id, userInfo(ctx, doc.id, profile));
  }
  if (uidKey(term)) add(await ctx.tx.get(users.doc(term)));
  const lower = term.toLowerCase();
  const prefixes = new Set([term, lower, lower[0].toUpperCase() + lower.slice(1)]);
  for (const field of ['username', 'displayName', 'nickname']) {
    for (const prefix of prefixes) {
      const page = await ctx.tx.get(users.where(field, '>=', prefix).where(field, '<', `${prefix}\uf8ff`).orderBy(field).limit(31));
      for (const doc of page.docs) {
        add(doc);
        if (results.size === 30) return {rows: [...results.values()]};
      }
    }
  }
  return {rows: [...results.values()]};
}

function queryFor(ctx, queue, uid) {
  const {db, actor} = ctx;
  if (reportQueues.has(queue)) {
    let query = db.collection('reports').where('type', 'in', reportTypes);
    if (uid) query = query.where('target', '==', uid);
    if (queue === 'mine') return query.where('status', '==', 'under_review').where('assignedTo', '==', actor);
    return queue === 'reports' ? query : query.where('status', '==', queue);
  }
  if (queue === 'history' || queue === 'notes') {
    let query = db.collection('audit_logs').where('category', '==', 'standing');
    if (queue === 'notes') query = query.where('action', '==', 'note');
    if (uid) query = query.where('subjectUid', '==', uid);
    return query;
  }
  if (queue === 'suspensions') {
    const query = db.collection('nchat_suspensions').where('status', '==', 'pending');
    return uid ? query.where('uid', '==', uid) : query;
  }
  valid(['appeals', 'violations', 'restrictions'].includes(queue));
  let query = db.collection('nchat_violations');
  if (uid) query = query.where('uid', '==', uid);
  if (queue === 'appeals') return query.where('kind', '==', 'pending');
  query = query.where('status', '==', 'active');
  return queue === 'restrictions' ? query.where('hasRestrictions', '==', true) : query;
}

async function dashboard(ctx) {
  const count = async q => (await ctx.tx.get(q.count())).data().count;
  const counts = {users: await count(ctx.db.collection('users'))};
  for (const queue of [...reportStates, 'mine', 'violations', 'restrictions', 'appeals', 'notes', 'history', 'suspensions']) {
    const query = queryFor(ctx, queue);
    counts[queue] = await count(query);
    if (queue === 'violations' || queue === 'restrictions') {
      counts[queue] -= await count(query.where('expiresAt', '<=', ctx.now));
    }
  }
  return {admin: ctx.rank === ADMIN, counts, serverTimeMs: ctx.now};
}

async function reportView(ctx, doc, row) {
  const uid = uidKey(row.target) ? row.target : '';
  const profile = uid ? (await ctx.tx.get(ctx.db.doc(`users/${uid}`))).data() : null;
  const permissions = reportPermissions(ctx, row);
  const source = await reportEvidence({...ctx, uid, profile}, row);
  return {id: doc.id, uid, type: row.type, reason: row.reason, createdAt: asMillis(row.createdAt),
    status: row.status, ...pick(row, ['assignedTo', 'decision', 'escalated', 'evidence']),
    ...(row.details && {evidence: row.details}), ...(source && {source}), ...permissions,
    canAct: permissions.canDecide && canAct(ctx, uid, profile)};
}

async function work(ctx, data) {
  const {queue, targetUid, cursor} = data;
  valid(only(data, ['action', 'owner', 'targetUid', 'cursor', 'queue']) &&
    (!Object.hasOwn(data, 'targetUid') || uidKey(targetUid)) && (queue !== 'reports' || targetUid));
  const history = queue === 'history' || queue === 'notes';
  let query = queryFor(ctx, queue, targetUid).orderBy(history ? 'at' : 'createdAt', 'desc').orderBy('__name__', 'desc');
  if (cursor !== undefined) {
    valid(segment(cursor));
    const doc = await ctx.tx.get(ctx.db.collection(query.path).doc(cursor));
    if (!doc.exists) fail('aborted', 'queue_changed');
    if (history) allow(doc.get('category') === 'standing');
    if (reportQueues.has(queue)) allow(reportTypes.includes(doc.get('type')));
    query = query.startAfter(doc);
  }
  const page = await ctx.tx.get(query.limit(pageSize + 1));
  const rows = [];
  for (const doc of page.docs.slice(0, pageSize)) {
    if (history) {
      rows.push(historyView(doc));
      continue;
    }
    const row = doc.data();
    if (reportQueues.has(queue)) rows.push(await reportView(ctx, doc, row));
    else if (queue === 'suspensions') rows.push(row);
    else {
      if (due(row, ctx.now)) {
        if (queue !== 'appeals') continue;
        row.status = 'expired';
        row.endedAt = row.expiresAt;
      }
      const profile = (await ctx.tx.get(ctx.db.doc(`users/${row.uid}`))).data();
      rows.push(violationView({...ctx, profile}, row));
    }
  }
  return {admin: ctx.rank === ADMIN, serverTimeMs: ctx.now, rows, next: page.size > pageSize ? page.docs[pageSize - 1].id : null};
}

module.exports = {prepareQueues, searchUsers, dashboard, work};
