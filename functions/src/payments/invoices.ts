import {FieldValue, Timestamp} from "firebase-admin/firestore";
import {logger} from "firebase-functions/v2";
import {HttpsError} from "firebase-functions/v2/https";
import {historyItem, writeAudit} from "../core/audit";
import {Collections, db} from "../core/firebase";
import {sha256} from "../core/hash";
import {asMillis, asString, DAY_MS} from "../core/values";
import {paymentTransition, SubscriptionTier, tierQuoteId} from "./catalog";
import {applyPeriod, currentMembership, membershipRef} from "./membership";
import {checkOrder, createOrder, OrderRejected, ProviderOrder, ProviderResult} from "./providers";

type Row = FirebaseFirestore.DocumentData;
const lockMs = 60_000;
const checkInterval = 8_000;
const lateWindow = 2 * DAY_MS;
export const paymentRef = (id: string) => db.collection(Collections.payments).doc(id);

function axiomInvoice(row: Row) {
  return row.gateway === "axiom" && row.method === "qris" && row.kind === "subscription" &&
    row.currency === "IDR" && !row.sandbox && !row.legacy;
}

export function invoiceView(id: string, row: Row, showInstructions: boolean, now: number) {
  const visible = showInstructions && axiomInvoice(row) && row.status === "pending" && !row.issue &&
    (asMillis(row.expiresAt) ?? 0) > now && typeof row.payload?.qrString === "string";
  return {
    id, kind: row.kind, tierId: row.tierId, label: row.label, amount: row.amount, fee: 0,
    ...(axiomInvoice(row) && row.tierSnapshot && {quoteId: tierQuoteId(row.tierSnapshot)}),
    ...(row.issue && {issue: row.issue}),
    currency: row.currency, gateway: row.gateway, method: row.method ?? row.gateway,
    status: row.status, entitlementApplied: row.entitlementApplied === true, requestId: row.requestId ?? null,
    createdAt: asMillis(row.createdAt), paidAt: asMillis(row.paidAt), expiresAt: asMillis(row.expiresAt),
    history: Array.isArray(row.history) ? row.history.map((entry: Row) => ({
      status: entry.status, at: asMillis(entry.at),
    })) : [],
    activeFrom: asMillis(row.activeFrom), activeUntil: asMillis(row.activeUntil), lifetime: row.lifetime === true,
    payload: visible ? {qrString: row.payload.qrString} : {},
  };
}

export async function ownerInvoice(uid: string, id: string) {
  if (!/^[A-Za-z0-9_-]{8,100}$/.test(id)) throw new HttpsError("invalid-argument", "invalid_transaction");
  const snap = await paymentRef(id).get();
  if (snap.get("uid") !== uid) throw new HttpsError("not-found", "transaction_missing");
  return snap;
}

export async function historyPage(uid: string, direct: boolean, after?: string) {
  let query = db.collection(Collections.payments).where("uid", "==", uid).orderBy("createdAt", "desc");
  if (after) query = query.startAfter(await ownerInvoice(uid, after));
  const page = await query.limit(51).get();
  const now = Date.now();
  return {transactions: page.docs.slice(0, 50).map((d) => invoiceView(d.id, d.data(), direct, now)), hasMore: page.size > 50};
}

export interface Selection {
  requestId: string;
  expectedPrice: number;
  expectedQuoteId?: string;
  replacesTransactionId?: string;
  tierId: string;
}

export interface Quote {
  tier: SubscriptionTier;
  ttlMinutes: number;
}

// The reservation commits before any network I/O. Transaction retries never repeat a charge.
export async function reserveInvoice(uid: string, choice: Selection, quote: (tx: FirebaseFirestore.Transaction) => Promise<Quote>) {
  const id = sha256(JSON.stringify([uid, choice.requestId])).slice(0, 40);
  const ref = paymentRef(id);
  const account = db.collection("billing_accounts").doc(uid);
  return db.runTransaction(async (tx) => {
    const [invoice, lock, membership, user] = await tx.getAll(ref, account, membershipRef(uid), db.collection(Collections.users).doc(uid));
    if (!user.exists) throw new HttpsError("failed-precondition", "profile_required");
    if (invoice.exists) {
      const prior = invoice.data()!;
      if (prior.uid !== uid || !axiomInvoice(prior) || prior.tierId !== choice.tierId || prior.amount !== choice.expectedPrice ||
          (choice.expectedQuoteId && choice.expectedQuoteId !== tierQuoteId(prior.tierSnapshot))) {
        throw new HttpsError("already-exists", "idempotency_conflict");
      }
      return {id, fresh: false};
    }
    const sourceId = choice.replacesTransactionId;
    if (sourceId) {
      const source = (await tx.get(paymentRef(sourceId))).data();
      if (!source || source.uid !== uid) throw new HttpsError("not-found", "transaction_missing");
      if (!axiomInvoice(source) || source.tierId !== choice.tierId || source.amount !== choice.expectedPrice ||
          tierQuoteId(source.tierSnapshot) !== choice.expectedQuoteId) {
        throw new HttpsError("failed-precondition", "price_changed");
      }
      if (source.status === "paid") return {id: sourceId, fresh: false};
      if (source.status !== "expired" || source.paymentObserved) throw new HttpsError("failed-precondition", "payment_unverified");
      if (source.replacedBy) return {id: asString(source.replacedBy), fresh: false};
    }
    const {tier, ttlMinutes} = await quote(tx);
    const now = Date.now();
    const active = currentMembership(membership.data(), now);
    if (active?.lifetime || active?.next || active?.autoRenewEnabled) {
      throw new HttpsError("failed-precondition", "plan_change_unavailable");
    }
    const open = asString(lock.get("open"));
    if (open) {
      const prior = (await tx.get(paymentRef(open))).data();
      if (prior?.status === "pending") {
        throw new HttpsError("failed-precondition", "payment_in_progress");
      }
    }
    const attempts: number[] = (lock.get("attempts") ?? []).filter((at: number) => at > now - 3600000);
    if (attempts.length >= 10) throw new HttpsError("resource-exhausted", "checkout_rate_limited");
    const expiresAt = Timestamp.fromMillis(now + ttlMinutes * 60_000);
    if (sourceId) tx.update(paymentRef(sourceId), {replacedBy: id});
    tx.set(account, {open: id, attempts: [...attempts, now]}, {merge: true});
    tx.create(ref, {
      uid, requestId: choice.requestId, kind: "subscription", tierId: tier.id, tierSnapshot: tier,
      label: tier.name, amount: tier.price, currency: "IDR", period: tier.period, durationDays: tier.durationDays,
      entitlement: tier.entitlement, method: "qris", gateway: "axiom", status: "pending", expiresAt,
      entitlementApplied: false, history: [historyItem("pending", "user", uid)], createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(), nextCheckAt: Timestamp.fromMillis(now + lockMs),
    });
    writeAudit(tx, {category: "payment", action: "checkout_reserved", actorType: "user", actorUid: uid,
      subjectUid: uid, refPath: ref.path, toStatus: "pending", metadata: {tierId: tier.id, gateway: "axiom"}});
    return {id, fresh: true};
  });
}

function providerOrder(id: string, row: Row): ProviderOrder {
  return {id, amount: row.amount, expiresAtMs: asMillis(row.expiresAt)!,
    providerRef: row.providerRef, providerOrderId: row.providerOrderId};
}

async function commitObservation(id: string, result: ProviderResult | null) {
  const ref = paymentRef(id);
  return db.runTransaction(async (tx) => {
    const row = (await tx.get(ref)).data()!;
    const now = Date.now();
    if (!axiomInvoice(row) || !["pending", "expired"].includes(row.status)) return;
    if (!result && (row.providerRef || row.status !== "pending")) return;
    const expires = Math.min(result?.expiresAtMs ?? Infinity, asMillis(row.expiresAt)!);
    const status = result?.status ?? "failed";
    if (result && ((row.providerRef && row.providerRef !== result.providerRef) ||
        (row.providerOrderId && row.providerOrderId !== result.providerOrderId))) throw new Error("binding_changed");
    const changed = paymentTransition(row.status, status);
    const terminal = (changed ? status : row.status) !== "pending";
    const nextPoll = Math.min(now + checkInterval, expires > now ? expires : Infinity);
    const updates: Row = {updatedAt: FieldValue.serverTimestamp(), failures: 0,
      issue: !terminal && row.paymentObserved ? "payment_unverified" : FieldValue.delete(),
      nextCheckAt: terminal ? FieldValue.delete() : Timestamp.fromMillis(nextPoll)};
    if (result) {
      updates.providerRef = result.providerRef;
      updates.providerOrderId = result.providerOrderId;
      updates.expiresAt = Timestamp.fromMillis(expires);
      if (!terminal && result.payload) updates.payload = {...row.payload, ...result.payload};
      if (terminal && status !== "paid" && now < expires + lateWindow) {
        updates.nextCheckAt = Timestamp.fromMillis(now + (changed ? 60_000 : 3600_000));
      }
    }
    if (terminal || row.paymentObserved) updates.payload = FieldValue.delete();
    if (changed) {
      if (status === "paid" && result) {
        // Keep the original live claim namespace so previously settled QR IDs cannot be reused.
        const claim = db.collection("payment_claims").doc(sha256(JSON.stringify(["axiom", false, result.providerRef])));
        if (!result.providerTransactionId) throw new Error("invalid_payment_claim");
        const receipt = db.collection("payment_claims").doc(sha256(JSON.stringify(["axiom", result.providerTransactionId])));
        const order = db.collection("payment_claims").doc(sha256(JSON.stringify(["axiom", "order", result.providerOrderId])));
        const [existing, bankClaim, orderClaim, membership] = await tx.getAll(claim, receipt, order, membershipRef(row.uid));
        if (existing.exists || bankClaim.exists || orderClaim.exists || row.entitlementApplied) throw new Error("duplicate_payment_claim");
        const period = applyPeriod(tx, row.uid, id, row, membership.data(), now);
        Object.assign(updates, period, {paidAt: FieldValue.serverTimestamp(), entitlementApplied: true});
        tx.create(claim, {transactionId: id, at: FieldValue.serverTimestamp()});
        tx.create(receipt, {claimId: claim.id, at: FieldValue.serverTimestamp()});
        tx.create(order, {claimId: claim.id, at: FieldValue.serverTimestamp()});
        writeAudit(tx, {category: "entitlement", action: "prepaid_period_granted", actorType: "system", actorUid: null,
          subjectUid: row.uid, refPath: ref.path, metadata: {tierId: row.tierId}});
      }
      updates.status = status;
      updates.history = FieldValue.arrayUnion(historyItem(status, "system", null));
      writeAudit(tx, {category: "payment", action: `payment_${status}`, actorType: "system", actorUid: null,
        subjectUid: row.uid, refPath: ref.path, fromStatus: row.status, toStatus: status});
    }
    tx.update(ref, updates);
  });
}

// Failed I/O is not a failed payment. Only authenticated definitive absence after
// expiry+grace releases an unbound reservation. The next pass always checks by ID.
async function defer(id: string, paymentObserved = false) {
  const ref = paymentRef(id);
  await db.runTransaction(async (tx) => {
    const row = (await tx.get(ref)).data()!;
    if (!row.nextCheckAt) return;
    const failures = (row.failures ?? 0) + 1;
    const delay = Math.min(900, 8 * 2 ** Math.min(7, failures));
    tx.update(ref, {failures, nextCheckAt: Timestamp.fromMillis(Date.now() + delay * 1000),
      ...(row.status === "pending" && {issue: "payment_unverified"}),
      ...(paymentObserved && {paymentObserved: true, payload: FieldValue.delete()}),
    });
  });
  logger.warn("billing_reconciliation_deferred", {invoice: id.slice(-8)});
}

export async function issueInvoice(id: string) {
  const row = (await paymentRef(id).get()).data()!;
  if (!axiomInvoice(row) || row.status !== "pending" || row.providerRef) throw new Error("invalid_reservation");
  let result: ProviderResult;
  try {
    result = await createOrder(providerOrder(id, row));
  } catch (error) {
    if (error instanceof OrderRejected) return commitObservation(id, null);
    return defer(id);
  }
  // Creation is never proof of settlement, even on an instant payment.
  await commitObservation(id, {...result, status: "pending"});
}

export async function reconcileInvoice(id: string) {
  const ref = paymentRef(id);
  const row = await db.runTransaction(async (tx) => {
    const data = (await tx.get(ref)).data();
    const now = Date.now();
    if (!data || (asMillis(data.nextCheckAt) ?? Infinity) > now) return;
    if (!axiomInvoice(data) || !["pending", "expired"].includes(data.status)) {
      tx.update(ref, {nextCheckAt: FieldValue.delete()});
      return;
    }
    tx.update(ref, {nextCheckAt: Timestamp.fromMillis(now + lockMs)});
    return data;
  });
  if (!row) return;
  const order = providerOrder(id, row);
  let result: ProviderResult;
  try {
    result = await checkOrder(order);
  } catch (error) {
    if (error instanceof OrderRejected && !order.providerRef && Date.now() > order.expiresAtMs + 300_000) {
      return commitObservation(id, null);
    }
    return defer(id);
  }
  try {
    await commitObservation(id, result);
  } catch (err) {
    await defer(id, result.status === "paid");
    throw err;
  }
}
