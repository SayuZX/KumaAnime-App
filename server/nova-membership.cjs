'use strict';

const {createRequire} = require('node:module');
const {resolve} = require('node:path');
const {statSync} = require('node:fs');
const {DatabaseSync} = require('node:sqlite');
const {isDeepStrictEqual} = require('node:util');
const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
const {FieldValue, Timestamp} = sdk('firebase-admin/firestore');
const {db} = sdk('./lib/src/core/firebase.js');
const {currentMembership, projectMembership} = sdk('./lib/src/payments/membership.js');
const {project} = sdk('./lib/src/avatarDecorations/callables.js');

function loadGrants(file) {
  const source = new DatabaseSync(file, {readOnly: true});
  try {
    const rows = source.prepare('SELECT uid,grant_json FROM memberships').all();
    return new Map(rows.map(row => [row.uid, JSON.parse(row.grant_json)]));
  } finally { source.close(); }
}

async function applyGrant(uid, grant) {
  const member = db.doc(`billing_avatar_memberships/${uid}`);
  const profile = db.doc(`users/${uid}`);
  const entitlement = db.doc(`entitlements/${uid}`);
  await db.runTransaction(async tx => {
    const [before, account, old] = await tx.getAll(member, profile, entitlement);
    const active = currentMembership(grant, Date.now());
    if (grant && !isDeepStrictEqual(before.data(), grant)) tx.set(member, grant);
    if (!grant && before.exists) tx.delete(member);
    // Keep non-billing decoration grants separate from the renewable period.
    const next = {...grant, billingProjection: true};
    if (old.get('avatarDecorationGrants')) next.avatarDecorationGrants = old.get('avatarDecorationGrants');
    if (!isDeepStrictEqual(old.data(), next)) tx.set(entitlement, next);
    if (account.exists && (account.get('subscriberRole') !== (active?.subscriberRole ?? null) ||
        account.get('supporterTier') !== (active?.entitlement ?? null) ||
        !isDeepStrictEqual(account.get('subscriptionBadgeIds'), active?.badgeIds ?? []) ||
        !isDeepStrictEqual(account.get('subscriptionFeatureIds'), active?.featureIds ?? []) ||
        account.get('subscriptionActiveUntil')?.toMillis?.() !== (active?.activeUntil ?? undefined) ||
        account.get('subscriptionLifetime') !== (active?.lifetime === true) ||
        account.get('subscriptionWatchQuotaLimit') !== (active?.watchQuotaLimit ?? 6))) {
      if (active || account.get('subscriberRole') || account.get('subscriptionActiveUntil') || account.get('subscriptionLifetime')) {
        tx.create(profile.collection('notifications').doc(), {
          kind: 'subscription', payload: {status: active ? 'active' : 'ended'},
          read: false, createdAt: FieldValue.serverTimestamp(),
        });
      }
      projectMembership(tx, uid, active && {...active,
        activeUntil: active.activeUntil == null ? null : Timestamp.fromMillis(active.activeUntil)});
    }
  });
  await project(uid);
}

async function startMembership(path) {
  let lastFile, grants = new Map(), stopped = false, timer;
  const choices = db.collection('avatar_decoration_choices');
  const waiting = new Set();
  const known = await db.collection('billing_avatar_memberships').select().get();
  for (const doc of known.docs) waiting.add(doc.id);
  const unsubscribe = db.onChange(paths => {
    for (const path of paths) {
      const [name, id, child] = path.split('/');
      if (name === 'users' && id && !child && grants.has(id)) waiting.add(id);
      if (path === '*' || path === 'app_config/avatar_decorations') {
        lastFile = undefined;
        for (const uid of grants.keys()) waiting.add(uid);
      }
    }
  });
  let nextSweep = 0;
  async function update() {
    const file = statSync(path, {bigint: true});
    const revision = `${file.ino}:${file.mtimeNs}`;
    if (lastFile !== revision) {
      const next = loadGrants(path);
      for (const [uid, value] of next) if (!isDeepStrictEqual(grants.get(uid), value)) waiting.add(uid);
      for (const uid of grants.keys()) if (!next.has(uid)) waiting.add(uid);
      if (lastFile === undefined) for (const choice of (await choices.select().get()).docs) waiting.add(choice.id);
      grants = next;
      lastFile = revision;
    }
    const now = Date.now();
    if (now >= nextSweep) {
      for (const [uid, item] of grants) {
        if ([item.activeUntil, item.next?.activeUntil].some(at => at && at <= now && at > nextSweep - 30_000)) waiting.add(uid);
      }
      const due = await choices.where('refreshAt', '<=', Timestamp.now()).select().limit(120).get();
      for (const doc of due.docs) waiting.add(doc.id);
      nextSweep = now + 30_000;
    }
    for (const uid of [...waiting]) {
      waiting.delete(uid);
      try {
        if (grants.has(uid) || (await db.doc(`billing_avatar_memberships/${uid}`).get()).exists) await applyGrant(uid, grants.get(uid));
        else await project(uid);
      } catch (err) { waiting.add(uid); throw err; }
    }
  }
  async function poll() {
    try { await update(); } catch (err) { console.error('nova_membership_sync_failed', err.code ?? err.name); }
    if (!stopped) timer = setTimeout(poll, 5000).unref();
  }
  await update();
  timer = setTimeout(poll, 5000).unref();
  return () => { stopped = true; clearTimeout(timer); unsubscribe(); };
}

module.exports = {startMembership};
