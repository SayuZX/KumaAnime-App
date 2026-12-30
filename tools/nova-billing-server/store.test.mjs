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
