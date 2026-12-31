import {FieldValue, Timestamp, Transaction} from "firebase-admin/firestore";
import {Collections, db} from "../core/firebase";
import {asMillis, asString} from "../core/values";
import {SubscriptionTier} from "./catalog";
import {deriveGrantsForEntitlement, extendEntitlement} from "./entitlements";

type Row = FirebaseFirestore.DocumentData;
export const membershipRef = (uid: string) => db.collection(Collections.entitlements).doc(uid);

// Resolve a prepaid switch at the boundary even if the scheduler is delayed.
export function currentMembership(row: Row | undefined, now: number): Row | null {
  if (!row?.tierId || row.sandbox) return null;
  if (row.lifetime === true || (asMillis(row.activeUntil) ?? 0) > now) return row;
  const next = row.next;
  return next?.tierId && !next.sandbox && (next.lifetime === true || (asMillis(next.activeUntil) ?? 0) > now) ? next : null;
}

export function membershipView(row: Row | undefined, now: number) {
  const active = currentMembership(row, now);
  return {
    active: !!active, tierId: active?.tierId ?? "", tierName: active?.tierName ?? "",
    activeUntil: asMillis(active?.activeUntil), lifetime: active?.lifetime === true,
    subscriberRole: active?.subscriberRole ?? null, badgeIds: active?.badgeIds ?? [],
    featureIds: active?.featureIds ?? [], watchQuotaLimit: active?.watchQuotaLimit ?? 6,
    nextTierName: active?.next?.tierName ?? "",
    nextActiveUntil: asMillis(active?.next?.activeUntil),
    supporter: row?.supporter === true, totalDonated: row?.totalDonated ?? 0,
  };
}

export function projectMembership(tx: Transaction, uid: string, active: Row | null) {
  tx.set(db.collection(Collections.users).doc(uid), {
    subscriberRole: active?.subscriberRole ?? null,
    subscriptionBadgeIds: active?.badgeIds ?? [], subscriptionFeatureIds: active?.featureIds ?? [],
    subscriptionWatchQuotaLimit: active?.watchQuotaLimit ?? 6,
    subscriptionActiveUntil: active?.activeUntil ?? null, subscriptionLifetime: active?.lifetime === true,
    supporterTier: active?.entitlement ?? null, updatedAt: FieldValue.serverTimestamp(),
  }, {merge: true});
}

export function applyPeriod(tx: Transaction, uid: string, id: string, payment: Row, row: Row | undefined, now: number) {
  const active = currentMembership(row, now);
  if (active?.autoRenewEnabled || active?.lifetime || active?.next) {
    // Only possible on late settlement after another plan has been purchased.
    throw new Error("membership_conflict");
  }
  const tier: SubscriptionTier = payment.tierSnapshot;
  const start = asMillis(active?.activeUntil) ?? now;
  const next = extendEntitlement({tierId: null, lifetime: false, activeUntilMs: null}, tier, start);
  const grants = deriveGrantsForEntitlement(6, next, tier, now);
  const period = {
    tierId: tier.id, tierName: tier.name, entitlement: tier.entitlement,
    activeUntil: next.activeUntilMs === null ? null : Timestamp.fromMillis(next.activeUntilMs),
    lifetime: next.lifetime, subscriberRole: grants.subscriberRole, badgeIds: grants.badgeIds,
    featureIds: grants.featureIds, watchQuotaLimit: grants.effectiveWatchQuotaLimit,
    lastTransactionId: id, sandbox: false, autoRenewEnabled: false,
  };
  const schedule = active && (active.tierId !== tier.id || active.watchQuotaLimit !== period.watchQuotaLimit ||
    active.subscriberRole !== period.subscriberRole || JSON.stringify(active.featureIds) !== JSON.stringify(period.featureIds) ||
    JSON.stringify(active.badgeIds) !== JSON.stringify(period.badgeIds));
  const effective = schedule ? active : period;
  tx.set(membershipRef(uid), {
    ...effective, uid, next: schedule ? period : null, transitionAt: effective.activeUntil,
    ...(row?.since ? {} : {since: FieldValue.serverTimestamp()}), updatedAt: FieldValue.serverTimestamp(),
  }, {merge: true});
  projectMembership(tx, uid, effective);
  return {activeFrom: Timestamp.fromMillis(start), activeUntil: period.activeUntil, lifetime: period.lifetime};
}

export async function transitionMembership(uid: string) {
  const ref = membershipRef(uid);
  return db.runTransaction(async (tx) => {
    const row = (await tx.get(ref)).data();
    const now = Date.now();
    const active = currentMembership(row, now);
    if (row && (asMillis(row.transitionAt) ?? Infinity) <= now) {
      tx.set(ref, {
        ...(active ?? {tierId: null, tierName: null, entitlement: null, lifetime: false, activeUntil: null,
          subscriberRole: null, badgeIds: [], featureIds: [], watchQuotaLimit: 6, autoRenewEnabled: false}),
        next: null, transitionAt: active?.activeUntil ?? null, updatedAt: FieldValue.serverTimestamp(),
      }, {merge: true});
      projectMembership(tx, uid, active);
    }
    return {uid, active: !!active, tierId: asString(active?.tierId)};
  });
}
