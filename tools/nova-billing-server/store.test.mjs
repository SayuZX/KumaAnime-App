import test from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { DatabaseSync } from "node:sqlite";
import { createAxiomClient } from "./axiomClient.mjs";
import { createBillingStore } from "./store.mjs";

const owner = { uid: "owner" };
const other = { uid: "other" };
const choice = {
  kind: "subscription", tierId: "weekly", method: "qris", expectedGateway: "axiom",
  expectedPrice: 15000, requestId: "checkout-weekly-1",
};
const qr = "0002010102125204000053033605405150005802ID5909NOVA TEST6007BANDUNG6304795D";
const day = 86_400_000;

function payment(id = "a") {
  return {
    amount: choice.expectedPrice, currency: "IDR", status: "PENDING", qris_string: qr,
    trx_id: `AXP-${id.repeat(32)}`, qris_id: id.repeat(24), expires_at: new Date(Date.now() + 300_000).toISOString(),
  };
}

function observation(row, status, receipt = "bank-1") {
  return {
    success: true, status, paid: status === "PAID", data: { ...row, status },
    transaction: status === "PAID" ? {
      order_id: row.trx_id, amount: row.amount, currency: "IDR", payment_type: "QRIS", transaction_id: receipt,
    } : null,
  };
}

function fixture(t) {
  t.mock.timers.enable({ apis: ["Date"], now: Date.UTC(2026, 0, 1) });
  const dir = mkdtempSync(join(tmpdir(), "nova-claims-"));
  const dbPath = join(dir, "billing.sqlite");
  const catalogPath = join(dir, "catalog.json");
  writeFileSync(catalogPath, JSON.stringify({ gateway: "axiom", currency: "IDR", checkoutTtlMinutes: 5,
    tiers: [{ id: "weekly", price: 15000, period: "weekly", durationDays: 7, grants: { watchQuotaBonus: 10 } }],
  }));
  const db = new DatabaseSync(dbPath);
  db.exec(`CREATE TABLE payment_claims (claim_key TEXT PRIMARY KEY, transaction_id TEXT NOT NULL UNIQUE,
    uid TEXT NOT NULL, provider_ref TEXT NOT NULL, created_at INTEGER NOT NULL)`);
  const requests = [];
  const replies = [];
  const axiom = createAxiomClient({
    origin: "https://billing.invalid", apiKey: `axp_${"x".repeat(43)}`,
    async fetchImpl(url, options) {
      const path = new URL(url);
      if (path.pathname === '/api/nova-capabilities') return Response.json({success: true, data: {qris: true}});
      requests.push(`${options.method} ${path.pathname}${path.search}`);
      const reply = replies.shift();
      if (reply instanceof Error) throw reply;
      return reply instanceof Response ? reply : Response.json(reply);
    },
  });
  const open = () => createBillingStore({ dbPath, catalogPath, axiom, logger: {} });
  let store = open();
  t.after(() => {
    store.close();
    db.close();
    rmSync(dir, { recursive: true, force: true });
  });
  return {
    db, requests, replies, catalogPath,
    get store() { return store; },
    restart() { store.close(); store = open(); },
    claims() { return db.prepare("SELECT count(*) AS n FROM payment_claims").get().n; },
    restore(caller = owner) { return store.syncAccess(caller, { reconcile: true }); },
    async invoice(transactionId, caller = owner) { return (await store.getInvoice(caller, { transactionId })).transaction; },
  };
}

test("restore recovers a dropped checkout by owner, observes the retry delay and never posts twice", async (t) => {
  const fx = fixture(t);
  const row = payment();
  fx.replies.push(new Error("connection lost"));
  const { transactionId } = await fx.store.checkout(owner, choice);
  fx.restart();
  assert.equal((await fx.restore()).active, false);
  t.mock.timers.tick(16_000);
  assert.equal((await fx.store.syncAccess(owner)).active, false);
  assert.equal((await fx.restore(other)).active, false);
  assert.deepEqual(fx.requests, ["POST /create-qris"]);
  fx.replies.push({ success: true, data: { payment: row } }, observation(row, "PENDING"));
  assert.equal((await fx.restore()).active, false);
  assert.deepEqual((await fx.invoice(transactionId)).payload, { qrString: qr, merchantName: 'NOVA TEST' });
  t.mock.timers.tick(8_000);
  fx.replies.push(observation(row, "PAID"));
  const [restored] = await Promise.all([fx.restore(), fx.store.reconcileBatch()]);
  assert.deepEqual(restored, { uid: owner.uid, active: true, tierId: "weekly",
    serverTimeMs: Date.now(), lifetime: false, activeUntil: Date.now() + 7 * day });
  const paid = await fx.invoice(transactionId);
  assert.deepEqual(paid.history.map((item) => item.status), ["pending", "paid"]);
  assert.deepEqual(paid.payload, {});
  assert.equal(paid.activeUntil, Date.now() + 7 * day);
  assert.equal(fx.store.watchGetQuota(owner, {}).limit, 16);
  fx.restart();
  rmSync(fx.catalogPath);
  assert.equal((await fx.store.checkout(owner, choice)).status, "paid");
  assert.equal(fx.claims(), 1);
  const check = `GET /check-payment?qris_id=${row.qris_id}&amount=15000`;
  assert.deepEqual(fx.requests, ["POST /create-qris", `GET /api/nova-orders/${transactionId}`, check, check]);
  t.mock.timers.tick(7 * day);
  assert.deepEqual(await fx.restore(), { uid: owner.uid, active: false, tierId: "",
    serverTimeMs: Date.now(), lifetime: false, activeUntil: null });
  assert.equal(fx.store.watchGetQuota(owner, {}).limit, 6);
});

test("a claimed QR, AXIOM order or bank receipt cannot pay a second account after restart", async (t) => {
  const fx = fixture(t);
  const first = payment();
  fx.replies.push({ success: true, data: first }, observation(first, "PAID"));
  await fx.store.checkout(owner, choice);
  t.mock.timers.tick(8_000);
  assert.equal((await fx.restore()).active, true);
  fx.restart();
  const second = payment("b");
  for (const [uid, fields] of [["same-qr", { qris_id: first.qris_id }], ["same-order", { trx_id: first.trx_id }]]) {
    fx.replies.push({ success: true, data: { ...second, ...fields } });
    const { transactionId } = await fx.store.checkout({ uid }, choice);
    assert.deepEqual((await fx.invoice(transactionId, { uid })).payload, {});
  }
  fx.replies.push({ success: true, data: second }, observation(second, "PAID"));
  const { transactionId } = await fx.store.checkout(other, choice);
  t.mock.timers.tick(8_000);
  assert.equal((await fx.restore(other)).active, false);
  const disputed = await fx.invoice(transactionId, other);
  assert.equal(disputed.entitlementApplied, false);
  assert.deepEqual(disputed.payload, {});
  assert.equal(fx.store.watchGetQuota(other, {}).limit, 6);
  assert.equal(fx.claims(), 1);
  t.mock.timers.tick(16_000);
  fx.replies.push(observation(second, "PAID", "bank-2"));
  assert.equal((await fx.restore(other)).active, true);
  assert.equal(fx.claims(), 2);
});

test("late payment needs a verified receipt, survives a failed ledger commit and never revives expired QR", async (t) => {
  const fx = fixture(t);
  const row = payment();
  fx.replies.push({ success: true, data: row }, observation(row, "EXPIRED"));
  const { transactionId } = await fx.store.checkout(owner, choice);
  t.mock.timers.tick(300_000);
  assert.equal((await fx.invoice(transactionId)).status, "expired");
  t.mock.timers.tick(60_000);
  fx.replies.push(observation(row, "PENDING"));
  const expired = await fx.invoice(transactionId);
  assert.equal(expired.status, "expired");
  assert.deepEqual(expired.payload, {});
  t.mock.timers.tick(3_600_000);
  const wrong = observation(row, "PAID");
  wrong.transaction.amount++;
  fx.replies.push(wrong, observation(row, "PAID"), observation(row, "PAID"));
  assert.equal((await fx.restore()).active, false);
  assert.equal(fx.claims(), 0);
  fx.db.exec(`CREATE TRIGGER reject_status BEFORE INSERT ON audit_log
    WHEN NEW.action = 'payment_status_changed' BEGIN SELECT RAISE(ABORT, 'audit unavailable'); END`);
  t.mock.timers.tick(16_000);
  assert.equal((await fx.restore()).active, false);
  assert.equal(fx.claims(), 0);
  assert.equal(fx.store.watchGetQuota(owner, {}).limit, 6);
  fx.db.exec("DROP TRIGGER reject_status");
  fx.restart();
  t.mock.timers.tick(32_000);
  assert.equal((await fx.restore()).active, true);
  assert.equal(fx.claims(), 1);
  assert.deepEqual((await fx.invoice(transactionId)).history.map((item) => item.status), ["pending", "expired", "paid"]);
});

test("recovery cannot show an already paid QR when the check endpoint lags", async (t) => {
  const fx = fixture(t);
  const row = payment();
  fx.replies.push(new Error("offline"), { success: true, data: { payment: { ...row, status: "PAID" } } }, observation(row, "PENDING"));
  const { transactionId } = await fx.store.checkout(owner, choice);
  t.mock.timers.tick(16_000);
  const uncertain = await fx.invoice(transactionId);
  assert.deepEqual(uncertain.payload, {});
  assert.equal(uncertain.entitlementApplied, false);
  assert.equal(fx.claims(), 0);
});

test('same-price changes require plan review, but an existing reservation replays its original terms', async t => {
  const fx = fixture(t);
  const {quoteId} = (await fx.store.getState(owner)).catalog.tiers[0];
  const purchase = {...choice, expectedQuoteId: quoteId};
  const row = payment();
  fx.replies.push({success: true, data: row});
  const original = await fx.store.checkout(owner, purchase);
  const tier = {id: 'weekly', price: 15000, period: 'weekly', durationDays: 5, grants: {watchQuotaBonus: 10}};
  function configure(tiers) {
    writeFileSync(fx.catalogPath, JSON.stringify({gateway: 'axiom', currency: 'IDR', tiers}));
    fx.restart();
  }
  configure([tier]);
  const revised = (await fx.store.getState(owner)).catalog.tiers[0];
  assert.notEqual(revised.quoteId, quoteId);
  await assert.rejects(fx.store.checkout(other, purchase), /price_changed/);
  await assert.rejects(fx.store.checkout(owner, {...purchase, expectedQuoteId: revised.quoteId}), /idempotency_conflict/);
  assert.equal((await fx.store.checkout(owner, purchase)).transactionId, original.transactionId);
  assert.equal((await fx.invoice(original.transactionId)).quoteId, quoteId);
  configure([{...tier, grants: {watchQuotaLimit: 0}}]);
  await assert.rejects(fx.store.checkout(other, {...purchase, expectedQuoteId: revised.quoteId}), /price_changed/);
  configure([tier, {...tier, durationDays: 30}]);
  assert.deepEqual((await fx.store.getState(owner)).catalog.tiers, []);
  await assert.rejects(fx.store.checkout(other, choice), /unknown_tier/);
  assert.deepEqual(fx.requests, ['POST /create-qris']);
  t.mock.timers.tick(8000);
  fx.replies.push(observation(row, 'PAID'));
  assert.equal((await fx.restore()).activeUntil, Date.now() + 7 * day);
});

test('renewal extends once from existing expiry; the following period starts afresh after lapse', async t => {
  const fx = fixture(t);
  let previousEnd;
  for (const suffix of ['a', 'b', 'c']) {
    const row = payment(suffix);
    const order = {...choice, requestId: choice.requestId + suffix};
    fx.replies.push({success: true, data: row}, observation(row, 'PAID', 'bank-' + suffix));
    const invoice = await fx.store.checkout(owner, order);
    assert.equal((await fx.store.getState(owner)).entitlement.activeUntil, previousEnd ?? null);
    t.mock.timers.tick(8000);
    const expectedStart = previousEnd ?? Date.now();
    await Promise.all([fx.restore(), fx.store.reconcileBatch(), fx.invoice(invoice.transactionId)]);
    const paid = await fx.invoice(invoice.transactionId);
    assert.equal(paid.activeFrom, expectedStart);
    assert.equal(paid.activeUntil, expectedStart + 7 * day);
    await fx.store.receiveSettlement({order_id: row.trx_id, id: 'bank-' + suffix, amount: row.amount});
    fx.restart();
    previousEnd = paid.activeUntil;
    assert.equal((await fx.restore()).activeUntil, previousEnd);
    if (suffix === 'b') {
      t.mock.timers.tick(previousEnd - Date.now());
      assert.equal((await fx.store.getState(owner)).entitlement.active, false);
      assert.equal(fx.store.watchGetQuota(owner, {}).limit, 6);
      previousEnd = null;
    }
  }
  assert.equal(fx.claims(), 3);
});

test('only one replacement may be issued, including cross-device retries after settlement', async t => {
  const fx = fixture(t);
  const row = payment();
  fx.replies.push({success: true, data: row}, observation(row, 'EXPIRED'));
  const original = await fx.store.checkout(owner, choice);
  const replace = {...choice, expectedQuoteId: original.quoteId, replacesTransactionId: original.transactionId,
    requestId: 'replacement-device-a'};
  await assert.rejects(fx.store.checkout(other, replace), /transaction_missing/);
  await assert.rejects(fx.store.checkout(owner, replace), /payment_unverified/);
  t.mock.timers.tick(300_000);
  assert.equal((await fx.invoice(original.transactionId)).status, 'expired');
  const fresh = payment('b');
  fx.replies.push({success: true, data: fresh}, observation(fresh, 'PAID'));
  const [a, b] = await Promise.all([fx.store.checkout(owner, replace),
    fx.store.checkout(owner, {...replace, requestId: 'replacement-device-b'})]);
  assert.equal(a.transactionId, b.transactionId);
  t.mock.timers.tick(8000);
  assert.equal((await fx.restore()).active, true);
  fx.restart();
  const replay = await fx.store.checkout(owner, {...replace, requestId: 'replacement-device-c'});
  assert.equal(replay.transactionId, a.transactionId);
  assert.equal(replay.status, 'paid');
  assert.equal(fx.requests.filter(x => x.startsWith('POST')).length, 2);
  assert.equal(fx.claims(), 1);
});

test('a late transfer before regeneration returns the original receipt and no additional invoice', async t => {
  const fx = fixture(t);
  const row = payment();
  fx.replies.push({success: true, data: row}, observation(row, 'EXPIRED'), observation(row, 'PAID'));
  const original = await fx.store.checkout(owner, choice);
  t.mock.timers.tick(300_000);
  assert.equal((await fx.invoice(original.transactionId)).status, 'expired');
  await fx.store.receiveSettlement({order_id: row.trx_id, amount: row.amount, id: 'bank-1'});
  const replay = await fx.store.checkout(owner, {...choice, expectedQuoteId: original.quoteId,
    replacesTransactionId: original.transactionId, requestId: 'replacement-late-payment'});
  assert.equal(replay.transactionId, original.transactionId);
  assert.equal(replay.entitlementApplied, true);
  assert.equal(fx.requests.filter(x => x.startsWith('POST')).length, 1);
});

test('expired deadlines cannot be extended by pending checks or stale gateway instructions', async t => {
  const fx = fixture(t);
  const row = payment();
  row.expires_at = new Date(Date.now() + 4000).toISOString();
  fx.replies.push({success: true, data: row});
  const original = await fx.store.checkout(owner, choice);
  t.mock.timers.tick(4000);
  fx.replies.push(observation({...row, expires_at: new Date(Date.now() + day).toISOString()}, 'PENDING'));
  const pending = await fx.invoice(original.transactionId);
  assert.equal(pending.expiresAt, Date.now());
  assert.deepEqual(pending.payload, {});
  assert.equal(pending.status, 'pending');
  assert.equal(fx.requests.length, 2);
  assert.equal((await fx.restore()).active, false);
});

test('a lagging pending observation cannot restore instructions after a signed settlement signal', async t => {
  const fx = fixture(t);
  const row = payment();
  fx.replies.push({success: true, data: row}, observation(row, 'PENDING'), observation(row, 'PENDING'), observation(row, 'PAID'));
  const original = await fx.store.checkout(owner, choice);
  await assert.rejects(fx.store.receiveSettlement({order_id: row.trx_id, amount: row.amount, id: 'bank-1'}), /payment_unverified/);
  fx.restart();
  t.mock.timers.tick(16000);
  const pending = await fx.invoice(original.transactionId);
  assert.equal(pending.issue, 'payment_unverified');
  assert.deepEqual(pending.payload, {});
  assert.equal((await fx.restore()).active, false);
  t.mock.timers.tick(8000);
  assert.equal((await fx.restore()).active, true);
  assert.equal(fx.claims(), 1);
});

test("legacy invoices and sandbox periods stay outside live reconciliation and quota", async (t) => {
  const fx = fixture(t);
  const row = payment();
  fx.replies.push({ success: true, data: row });
  const { transactionId } = await fx.store.checkout(owner, choice);
  fx.db.prepare("UPDATE payment_transactions SET gateway = 'legacy' WHERE id = ?").run(transactionId);
  const sandbox = { tierId: "weekly", sandbox: true, lifetime: true, watchQuotaLimit: 16 };
  const seed = fx.db.prepare("INSERT INTO entitlements VALUES (?, ?, ?, ?)");
  seed.run(owner.uid, JSON.stringify(sandbox), null, Date.now());
  seed.run(other.uid, JSON.stringify({ tierId: "old", activeUntil: Date.now(), next: sandbox }), Date.now(), Date.now());
  t.mock.timers.tick(8_000);
  await fx.store.reconcileBatch();
  assert.deepEqual((await fx.invoice(transactionId)).payload, {});
  for (const caller of [owner, other]) {
    assert.equal((await fx.store.getState(caller)).entitlement.active, false);
    assert.equal((await fx.restore(caller)).active, false);
    assert.equal(fx.store.watchGetQuota(caller, {}).limit, 6);
  }
  assert.deepEqual(fx.requests, ["POST /create-qris"]);
  assert.equal((await fx.store.reconcileBatch()).invoices, 0);
});
