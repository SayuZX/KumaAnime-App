import {Timestamp} from "firebase-admin/firestore";
import {logger} from "firebase-functions/v2";
import {CallableRequest, HttpsError, onCall} from "firebase-functions/v2/https";
import {onSchedule} from "firebase-functions/v2/scheduler";
import {Collections, ConfigDocs, db, REGION, remoteConfig} from "../core/firebase";
import {Caller, readRole, requireSignedIn} from "../core/guards";
import {limitBilling} from "./limits";
import {asBool, asMap, asMillis, asString, asStringList} from "../core/values";
import {AccessFlags, hasSubscriptionAccess, parseCatalog, parseJsonList, SubscriptionCatalog, tierQuoteId} from "./catalog";
import {historyPage, invoiceView, issueInvoice, ownerInvoice, reconcileInvoice, reserveInvoice, Selection} from "./invoices";
import {membershipRef, membershipView, transitionMembership} from "./membership";
import {billingSecrets, axiomConfigured} from "./providers";

const guarded = {region: REGION, enforceAppCheck: true, maxInstances: 12};
const billing = {...guarded, secrets: billingSecrets};
const catalogRef = db.collection(Collections.appConfig).doc(ConfigDocs.subscriptionCatalog);
let flags: {value: AccessFlags; until: number} | undefined;

async function accessFor(caller: Caller) {
  if (!flags || flags.until <= Date.now()) {
    try {
      const {parameters} = await remoteConfig.getTemplate();
      const read = (name: string) => (parameters[name]?.defaultValue as {value?: string} | undefined)?.value;
      flags = {until: Date.now() + 60_000, value: {
        enabled: asBool(read("subscription_page_enabled")),
        testerIds: parseJsonList(read("subscription_tester_ids")),
        testerRoles: parseJsonList(read("subscription_tester_roles")),
      }};
    } catch {
      logger.warn("billing_flags_unavailable");
      return {visible: false, tester: false};
    }
  }
  const role = await readRole(caller.uid);
  return hasSubscriptionAccess(flags.value, caller.uid, caller.emailVerified ? caller.email : null, role.role);
}

function directApp(request: CallableRequest) {
  const appId = request.app?.appId;
  return !!appId && (process.env.NOVA_DIRECT_APP_IDS ?? "").split(",").map((s) => s.trim()).includes(appId);
}

function canIssueQr(catalog: SubscriptionCatalog) {
  return catalog.gateway === "axiom" && catalog.currency === "IDR" && axiomConfigured();
}

function selection(data: Record<string, unknown>): Selection {
  const requestId = asString(data.requestId);
  const expectedGateway = asString(data.expectedGateway);
  const expectedPrice = data.expectedPrice;
  const expectedQuoteId = data.expectedQuoteId;
  const replacesTransactionId = data.replacesTransactionId;
  const tierId = asString(data.tierId);
  const method = asString(data.method);
  if (data.kind !== "subscription" || !/^[a-zA-Z0-9_-]{16,80}$/.test(requestId) ||
      !/^[A-Za-z0-9_-]{1,40}$/.test(tierId) || method !== "qris" || expectedGateway !== "axiom" ||
      typeof expectedPrice !== "number" || !Number.isSafeInteger(expectedPrice) || expectedPrice <= 0 ||
      (expectedQuoteId !== undefined && (typeof expectedQuoteId !== "string" || !/^[a-f0-9]{64}$/.test(expectedQuoteId))) ||
      (replacesTransactionId !== undefined && (!expectedQuoteId || typeof replacesTransactionId !== "string" ||
        !/^[a-f0-9]{40}$/.test(replacesTransactionId))) ||
      Object.keys(data).some((key) => !["kind", "requestId", "expectedGateway", "expectedPrice", "expectedQuoteId", "replacesTransactionId", "tierId", "method"].includes(key))) {
    throw new HttpsError("invalid-argument", "invalid_checkout");
  }
  return {requestId, expectedPrice, expectedQuoteId, replacesTransactionId, tierId};
}

export const subscriptionGetState = onCall(billing, async (request) => {
  const caller = requireSignedIn(request);
  await limitBilling(caller.uid, "state");
  const direct = directApp(request);
  const [access, config, membership, page] = await Promise.all([
    accessFor(caller), catalogRef.get(), membershipRef(caller.uid).get(), historyPage(caller.uid, direct),
  ]);
  const catalog = parseCatalog(config.data());
  const serverTimeMs = Date.now();
  const methods = access.visible && direct && canIssueQr(catalog) ? ["qris"] : [];
  return {serverTimeMs, access, ...page, entitlement: membershipView(membership.data(), serverTimeMs), catalog: {
    currency: catalog.currency, gateway: "axiom", methods,
    freeBenefits: asStringList(config.get("freeBenefits")), headline: asString(config.get("headline")),
    tiers: access.visible ? catalog.tiers.filter((tier) => tier.active).map(tier => ({...tier, quoteId: tierQuoteId(tier)})) : [],
  }};
});

export const subscriptionSyncAccess = onCall(billing, async (request) => {
  const caller = requireSignedIn(request);
  await limitBilling(caller.uid, "sync");
  if (asMap(request.data).reconcile === true) {
    const account = await db.collection("billing_accounts").doc(caller.uid).get();
    const id = asString(account.get("open"));
    if (id) {
      const invoice = await ownerInvoice(caller.uid, id);
      if ((asMillis(invoice.get("nextCheckAt")) ?? Infinity) <= Date.now()) await reconcileInvoice(id);
    }
  }
  return transitionMembership(caller.uid);
});

export const subscriptionHistory = onCall(guarded, async (request) => {
  const caller = requireSignedIn(request);
  await limitBilling(caller.uid, "history");
  return historyPage(caller.uid, directApp(request), asString(asMap(request.data).after));
});

export const subscriptionInvoice = onCall(billing, async (request) => {
  const caller = requireSignedIn(request);
  await limitBilling(caller.uid, "invoice");
  const id = asString(asMap(request.data).transactionId);
  let invoice = await ownerInvoice(caller.uid, id);
  if ((asMillis(invoice.get("nextCheckAt")) ?? Infinity) <= Date.now()) {
    await reconcileInvoice(id);
    invoice = await ownerInvoice(caller.uid, id);
  }
  const serverTimeMs = Date.now();
  return {transaction: invoiceView(id, invoice.data()!, directApp(request), serverTimeMs), serverTimeMs};
});

export const subscriptionCheckout = onCall(billing, async (request) => {
  const caller = requireSignedIn(request);
  await limitBilling(caller.uid, "checkout");
  const choice = selection(asMap(request.data));
  if (!directApp(request)) throw new HttpsError("permission-denied", "distribution_not_allowed");
  const access = await accessFor(caller);
  const {id, fresh} = await reserveInvoice(caller.uid, choice, async (tx) => {
    if (!access.visible) throw new HttpsError("permission-denied", "feature_disabled");
    const catalog = parseCatalog((await tx.get(catalogRef)).data());
    const tier = catalog.tiers.find(t => t.id === choice.tierId);
    if (!tier?.active) throw new HttpsError("invalid-argument", "unknown_tier");
    if (tier.price !== choice.expectedPrice || (choice.expectedQuoteId && choice.expectedQuoteId !== tierQuoteId(tier))) {
      throw new HttpsError("failed-precondition", "price_changed");
    }
    if (!canIssueQr(catalog)) throw new HttpsError("failed-precondition", "gateway_unavailable");
    return {tier, ttlMinutes: catalog.checkoutTtlMinutes};
  });
  if (fresh) await issueInvoice(id);
  const row = (await ownerInvoice(caller.uid, id)).data()!;
  const serverTimeMs = Date.now();
  return {transactionId: id, tierId: row.tierId, quoteId: tierQuoteId(row.tierSnapshot),
    gateway: row.gateway, method: row.method, kind: row.kind,
    amount: row.amount, currency: row.currency, status: row.status,
    entitlementApplied: row.entitlementApplied === true,
    expiresAtMs: asMillis(row.expiresAt), serverTimeMs};
});

export const expireStaleCheckouts = onSchedule({region: REGION, secrets: billingSecrets, schedule: "* * * * *",
  timeoutSeconds: 240, maxInstances: 1}, async () => {
  const now = Timestamp.now();
  const [invoices, memberships] = await Promise.all([
    db.collection(Collections.payments).where("nextCheckAt", "<=", now).orderBy("nextCheckAt").limit(60).get(),
    db.collection(Collections.entitlements).where("transitionAt", "<=", now).orderBy("transitionAt").limit(100).get(),
  ]);
  const jobs = [...memberships.docs.map((doc) => () => transitionMembership(doc.id)),
    ...invoices.docs.map((doc) => () => reconcileInvoice(doc.id))];
  let failures = 0;
  const worker = async () => {
    for (let job = jobs.shift(); job; job = jobs.shift()) {
      try { await job(); } catch { failures++; }
    }
  };
  await Promise.all(Array.from({length: Math.min(6, jobs.length)}, worker));
  const report = {invoices: invoices.size, memberships: memberships.size, failures};
  if (failures || invoices.size === 60 || memberships.size === 100) logger.error("billing_backlog", report);
  else logger.info("billing_reconciled", report);
});
