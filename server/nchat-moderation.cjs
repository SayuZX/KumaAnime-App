'use strict';

const {sha256} = require('../functions/lib/src/core/hash.js');
const {normalizeStanding, customRestrictions} = require('../functions/lib/src/nchat/standing.js');
const {allow, valid, fail, only, text, uidKey, segment, pick, FieldValue} = require('./nova-access-common.cjs');
const {messageEvidence, reportEvidence, applyContent} = require('./moderated-content.cjs');
const {ADMIN, note, canAct, audit, notify, reportTypes, reportPermissions} = require('./nchat-moderation-policy.cjs');

const durations = [5, 60, 360, 1440, 4320, 10080];
const categories = ['spam', 'harassment', 'hate', 'unsafe', 'impersonation', 'other'];
const severities = new Map([['low', 'limited'], ['medium', 'very_limited'], ['high', 'at_risk']]);
const content = ['resetAvatar', 'resetBanner', 'resetName', 'removeBio', 'removePost'];
const chat = ['deleteMessage', 'deleteEveryone', 'removeMember', 'createCase', 'escalateReport'];
const sanctions = ['warning', 'timeout', 'violation', 'restriction'];
const operations = new Set([...sanctions, ...content, ...chat, 'requestSuspension', 'note']);
const caseId = value => typeof value === 'string' && /^[a-f0-9]{64}$/.test(value);
const nonce = value => typeof value === 'string' && /^[a-f0-9]{32}$/.test(value);

function sanction(data) {
  const {operation, category, severity, features, durationMinutes} = data;
  if (operation === 'warning') return {level: 'limited', features: [], durationMinutes: 1440};
  valid(durations.includes(durationMinutes));
  if (operation === 'timeout') return {level: 'very_limited', features: ['messages', 'calls', 'rooms', 'together'], durationMinutes};
  valid(Array.isArray(features) && features.length <= customRestrictions.length &&
    new Set(features).size === features.length && features.every(feature => customRestrictions.includes(feature)));
  if (operation === 'restriction') {
    valid(features.length);
    return {level: 'very_limited', features, durationMinutes};
  }
  valid(categories.includes(category) && severities.has(severity));
  return {level: severities.get(severity), category, severity, features, durationMinutes};
}

function validateAction(data) {
  const {operation, roomId, messageId, reportId, postId} = data;
  valid(operations.has(operation) && uidKey(data.targetUid) && nonce(data.requestId));
  const fields = ['owner', 'action', 'operation', 'targetUid', 'requestId', 'reason'];
  if (operation !== 'note') fields.push('evidence');
  if (operation === 'violation') fields.push('category', 'severity');
  if (operation === 'restriction' || operation === 'violation') fields.push('features');
  if (['timeout', 'violation', 'restriction'].includes(operation)) fields.push('durationMinutes');
  if (operation === 'removePost') {
    fields.push('postId');
    valid(segment(postId));
  }
  if (chat.includes(operation) || roomId !== undefined || messageId !== undefined) {
    valid((chat.includes(operation) || sanctions.includes(operation)) && segment(roomId) && segment(messageId));
    fields.push('roomId', 'messageId');
  } else if (reportId !== undefined) {
    valid(segment(reportId) && (sanctions.includes(operation) || content.includes(operation) || operation === 'requestSuspension'));
    fields.push('reportId');
  }
  valid(only(data, fields));
  if (data.evidence !== undefined) valid(text(data.evidence, 1000));
  return sanctions.includes(operation) ? sanction(data) : null;
}

async function getReport(ctx, id) {
  valid(segment(id));
  const ref = ctx.db.collection('reports').doc(id);
  const row = (await ctx.tx.get(ref)).data();
  if (!row || !reportTypes.includes(row.type)) fail('not-found', 'report_missing');
  return {ref, row};
}

async function decideReport(ctx, report, decision, reason, linkedId) {
  const {ref, row} = report;
  const {actor, tx, db, now} = ctx;
  const {canClaim, canDecide} = reportPermissions(ctx, row);
  valid(['claim', 'resolve', 'dismiss', 'escalate'].includes(decision));
  if (row.decidedBy === actor && row.lastDecision === decision && row.decision === reason && !linkedId && !row.caseId) return;
  allow(decision === 'claim' ? canClaim : canDecide);
  if (decision === 'escalate') allow(ctx.rank !== ADMIN || !row.escalated);
  const status = {claim: 'under_review', resolve: 'resolved', dismiss: 'dismissed', escalate: 'escalated'}[decision];
  const patch = {status, assignedTo: decision === 'escalate' ? '' : actor, decision: reason,
    decidedBy: actor, lastDecision: decision, updatedAt: now};
  if (decision === 'escalate') patch.escalated = true;
  if (linkedId) patch.caseId = linkedId;
  tx.update(ref, patch);
  audit({...ctx, uid: row.target || ''}, ref.id, decision, reason, ref,
    {status, reportId: ref.id, ...(linkedId && {linkedId})}, {fromStatus: row.status, toStatus: status});
  // The reporter gets progress, never the target's standing, sanction or private decision notes.
  if (uidKey(row.reporterId)) {
    const recipient = (await tx.get(db.doc(`users/${row.reporterId}`))).data();
    if (recipient && !recipient.deletedAt) notify({...ctx, uid: row.reporterId,
      standing: normalizeStanding(recipient.standing)}, decision, ref.id);
  }
}

async function moderate(ctx, data, issue) {
  const {tx, actor, uid, db, now} = ctx;
  allow(canAct(ctx, uid, ctx.profile));
  const plan = validateAction(data);
  const {operation, requestId, reportId, messageId, roomId} = data;
  const reason = note(data.reason);
  const id = sha256(`moderate:${actor}:${requestId}`);
  const receipt = db.doc(`nchat_moderation_requests/${id}`);
  const digest = sha256(JSON.stringify(data, Object.keys(data).sort()));
  const previous = await tx.get(receipt);
  if (previous.exists) {
    if (previous.get('digest') !== digest) fail('already-exists', 'request_conflict');
    return {id};
  }
  let report, source;
  if (reportId) {
    report = await getReport(ctx, reportId);
    allow(report.row.target === uid && reportPermissions(ctx, report.row).canDecide);
    source = await reportEvidence(ctx, report.row);
  } else if (messageId) source = await messageEvidence(ctx, data);
  const details = {operation, ...(reportId && {reportId}), ...(data.evidence?.trim() && {evidence: data.evidence.trim()})};
  if (source) details.source = source;
  if (plan) {
    issue(ctx, {...plan, ...details, reason}, id);
  } else {
    let ref = receipt;
    if (operation === 'requestSuspension') {
      ref = db.doc(`nchat_suspensions/${id}`);
      tx.create(ref, {id, uid, actorUid: actor, reason, createdAt: now, status: 'pending', ...details});
    } else if (operation === 'createCase' || operation === 'escalateReport') {
      ref = db.doc(`reports/${id}`);
      const escalated = operation === 'escalateReport';
      tx.create(ref, {type: 'message', convId: roomId, msgId: messageId, target: uid, reporterId: actor,
        status: escalated ? 'escalated' : 'pending', escalated, reason, source, ...pick(details, ['evidence']),
        createdAt: FieldValue.serverTimestamp()});
      details.reportId = id;
    } else if (operation !== 'note') {
      const snapshot = await applyContent(ctx, data, source);
      if (snapshot) details.source = snapshot;
    }
    audit(ctx, id, operation, reason, ref, details);
    const internal = operation === 'note';
    notify(ctx, internal ? 'update' : operation, id, internal ? '' : reason);
  }
  if (report) await decideReport(ctx, report, 'resolve', reason, id);
  tx.create(receipt, {digest, createdAt: now});
  return {id};
}

async function resolveSuspension(ctx, request, data, issue) {
  const {id, decision} = data;
  const reason = note(data.reason);
  allow(ctx.rank === ADMIN && ctx.actor !== request.actorUid && canAct(ctx, ctx.uid, ctx.profile));
  valid(['suspend', 'ban', 'reject'].includes(decision));
  if (request.status !== 'pending') {
    if (request.decidedBy === ctx.actor && request.decision === decision && request.resolution === reason) return {id};
    fail('failed-precondition', 'request_closed');
  }
  const ref = ctx.db.doc(`nchat_suspensions/${id}`);
  const status = decision === 'reject' ? 'rejected' : 'approved';
  ctx.tx.update(ref, {status, decidedBy: ctx.actor, decision, resolution: reason, updatedAt: ctx.now});
  if (decision === 'reject') {
    audit(ctx, id, decision, reason, ref, {status});
    notify(ctx, decision, id, reason);
  } else {
    issue(ctx, {level: 'suspended', durationMinutes: decision === 'ban' ? 0 : 10080, reason,
      ...pick(request, ['evidence', 'source', 'reportId']), operation: decision, requestedBy: request.actorUid}, id);
  }
  return {id};
}

module.exports = {caseId, nonce, getReport, decideReport, moderate, resolveSuspension};
