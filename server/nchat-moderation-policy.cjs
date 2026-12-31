'use strict';

const {ADMIN, staffRank: rank, standingNotice} = require('../functions/lib/src/nchat/moderation.js');
const {asMillis} = require('../functions/lib/src/core/values.js');
const {writeAudit} = require('../functions/lib/src/core/audit.js');
const {normalizeStanding, restrictions, standingBlocks} = require('../functions/lib/src/nchat/standing.js');
const {allow, valid, fail, roleOf, text, pick, FieldValue} = require('./nova-access-common.cjs');

const reportTypes = ['member', 'message', 'room', 'clan', 'profile_post', 'profile_comment', 'board_post', 'board_comment'];
const reportStates = ['pending', 'under_review', 'resolved', 'dismissed', 'escalated'];

function registered(profile) {
  return profile && !profile.deletedAt && !profile.anonymous && profile.provider !== 'anonymous' && roleOf(profile) !== 'guest';
}

function account(profile) {
  if (!profile || profile.deletedAt) fail('not-found', 'user_missing');
  allow(registered(profile));
}

function canModerate(profile) {
  return registered(profile) && rank(profile) > 0 && !standingBlocks(profile, 'nchat');
}

function canAct(ctx, uid, profile) {
  return uid !== ctx.actor && !!registered(profile) && rank(profile) < ctx.rank;
}

function userInfo(ctx, uid, profile) {
  return {uid, username: profile.username || '', displayName: profile.displayName || profile.nickname || '',
    role: roleOf(profile), standing: normalizeStanding(profile.standing), createdAt: asMillis(profile.createdAt),
    canAct: canAct(ctx, uid, profile)};
}

function note(value) {
  valid(text(value, 1000) && value.replace(/\p{Cf}/gu, '').trim());
  return value.trim();
}

const rowFeatures = row => row.features ?? restrictions(row.level);
const due = (row, now) => row.status === 'active' && row.expiresAt !== null && row.expiresAt <= now;

// Older sanctions have no reliable issuer or privilege level. Only an admin can correct those.
function canReview(ctx, row) {
  return row.appeal?.status === 'pending' && ctx.actor !== row.actorUid && ctx.actor !== row.requestedBy &&
    (ctx.rank === ADMIN || row.actorType === 'moderator') && canAct(ctx, row.uid, ctx.profile);
}

function canRevoke(ctx, row) {
  return row.status === 'active' && !due(row, ctx.now) && canAct(ctx, row.uid, ctx.profile) &&
    (ctx.rank === ADMIN || (row.actorType === 'moderator' && row.actorUid === ctx.actor)) &&
    (row.appeal?.status !== 'pending' || canReview(ctx, row));
}

function violationView(ctx, row) {
  return {...row, features: rowFeatures(row), canReview: canReview(ctx, row), canRevoke: canRevoke(ctx, row)};
}

function invalidate(ctx) {
  if (ctx.invalidated) return;
  ctx.invalidated = true;
  ctx.tx.set(ctx.db.doc('nchat_meta/moderation'), {revision: FieldValue.increment(1)}, {merge: true});
}

function audit(ctx, id, operation, reason, ref, metadata = {}, transition = {}) {
  const actorType = !ctx.actor ? 'system' : operation === 'appeal' ? 'user' : ctx.rank === ADMIN ? 'admin' : 'moderator';
  writeAudit(ctx.tx, {category: 'standing', action: operation, actorType, actorUid: ctx.actor, subjectUid: ctx.uid || null,
    refPath: ref.path, reasons: reason ? [reason] : [], metadata: {...metadata, id}, ...transition});
  invalidate(ctx);
}

function notify(ctx, operation, caseId, reason = '', violation = null) {
  const payload = {status: ctx.standing ?? '', operation, caseId, reason, durationMinutes: ''};
  if (violation) {
    if (violation.status === 'active' && !violation.appeal) payload.violationId = violation.id;
    if (violation.createdAt) payload.durationMinutes = violation.expiresAt === null ? '0' :
      String((violation.expiresAt - violation.createdAt) / 60000);
  }
  standingNotice(ctx.tx, ctx.uid, payload);
}

function reportPermissions(ctx, report) {
  const admin = ctx.rank === ADMIN;
  const eligible = report.target !== ctx.actor && report.reporterId !== ctx.actor;
  const canClaim = eligible && (report.status === 'pending' || (admin && (report.status === 'escalated' ||
    (report.status === 'under_review' && report.assignedTo !== ctx.actor))));
  const canDecide = eligible && report.status === 'under_review' && report.assignedTo === ctx.actor &&
    (!report.escalated || admin);
  return {canClaim, canDecide};
}

function historyView(doc) {
  const row = doc.data();
  return {eventId: doc.id, id: row.metadata?.id || doc.id, uid: row.subjectUid || '', operation: row.action, reason: row.reasons?.[0] || '',
    createdAt: asMillis(row.at), actorUid: row.actorUid || '', ...pick(row.metadata ?? {}, ['reportId', 'evidence', 'source', 'status', 'decision'])};
}

module.exports = {ADMIN, reportTypes, reportStates, rank, registered, account, canModerate, canAct, userInfo, note,
  rowFeatures, due, canReview, canRevoke, violationView, invalidate, audit, notify, reportPermissions, historyView};
