'use strict';

const {FieldValue, Timestamp} = require('./nova-access-common.cjs');

function expired(row, now) {
  const began = row.createdAt?.toMillis?.();
  if (row.status === 'ringing' && began <= now - 50000) {
    return {status: 'missed', endedAt: Timestamp.fromMillis(began + 45000)};
  }
  if (row.status !== 'ongoing') return null;
  const answer = row.answeredAt?.toMillis?.() ?? began;
  const last = Math.max(row.callerSeen?.toMillis?.() ?? 0, row.calleeSeen?.toMillis?.() ?? 0);
  // Legacy clients have no heartbeat. Never close an active legacy session on startup.
  if (last ? last <= now - 120000 : answer <= now - 43200000) {
    return {status: 'ended', endedAt: Timestamp.fromMillis(last || answer)};
  }
  return null;
}

async function finish(tx, db, ref, callerId, patch) {
  const ice = await Promise.all(['callerCandidates', 'calleeCandidates'].map(name => tx.get(ref.collection(name).select())));
  for (const page of ice) for (const item of page.docs) tx.delete(item.ref);
  tx.update(ref, {...patch, offer: FieldValue.delete(), answer: FieldValue.delete()});
  tx.create(db.collection('nchat_outbox').doc(), {
    source: ref, ownerUid: callerId, attempts: 0, dueAt: FieldValue.serverTimestamp(),
  });
}

async function endRestrictedCalls(tx, db, uid) {
  const calls = await tx.get(db.collection('calls').where('participants', 'array-contains', uid)
    .where('status', 'in', ['ringing', 'ongoing']).select('status', 'callerId'));
  for (const row of calls.docs) {
    await finish(tx, db, row.ref, row.get('callerId'), {
      status: row.get('status') === 'ongoing' ? 'ended' : 'cancelled', endedAt: FieldValue.serverTimestamp(),
    });
  }
}

async function expireCalls(db, now = Date.now()) {
  const calls = db.collection('calls').where('status', 'in', ['ringing', 'ongoing'])
    .select('status', 'createdAt', 'answeredAt', 'callerSeen', 'calleeSeen');
  const candidates = await calls.get();
  for (const candidate of candidates.docs) {
    if (!expired(candidate.data(), now)) continue;
    const ref = candidate.ref;
    await db.runTransaction(async tx => {
      const snapshot = await tx.get(ref);
      if (!snapshot.exists) return;
      const row = snapshot.data();
      const patch = expired(row, now);
      if (!patch) return;
      await finish(tx, db, ref, row.callerId, patch);
    });
  }
}

function startCallExpiry(db) {
  let stopped = false, timer;
  async function poll() {
    try {
      await expireCalls(db);
    } catch (error) {
      console.error('nova_direct_expiry', error.code ?? error.name);
    }
    if (!stopped) timer = setTimeout(poll, 15000).unref();
  }
  poll();
  return () => {
    stopped = true;
    clearTimeout(timer);
  };
}

module.exports = {expireCalls, startCallExpiry, endRestrictedCalls};
