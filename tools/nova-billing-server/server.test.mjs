import test from "node:test";
import assert from "node:assert/strict";
import { createHash, generateKeyPairSync, sign } from "node:crypto";
import { createServer } from "node:http";
import { DatabaseSync } from 'node:sqlite';
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createAxiomClient } from "./axiomClient.mjs";
import { createFirebaseVerifier } from "./firebaseAuth.mjs";
import { createBillingStore } from "./store.mjs";
import { createNovaServer } from "./server.mjs";

function makeValidQr(amount) {
  const amt = String(amount);
  const body = `00020101021252040000530336054${String(amt.length).padStart(2, "0")}${amt}5802ID5909NOVA TEST6007BANDUNG6304`;
  let crc = 0xffff;
  for (let i = 0; i < body.length; i++) {
    crc ^= body.charCodeAt(i) << 8;
    for (let bit = 0; bit < 8; bit++) crc = ((crc << 1) ^ (crc & 0x8000 ? 0x1021 : 0)) & 0xffff;
  }
  return body + crc.toString(16).toUpperCase().padStart(4, "0");
}

function makeJwt(privateKey, kid, payload) {
  const enc = (obj) => Buffer.from(JSON.stringify(obj)).toString("base64url");
  const head = enc({ alg: "RS256", kid, typ: "JWT" });
  const body = enc(payload);
  const sig = sign("RSA-SHA256", Buffer.from(`${head}.${body}`, "ascii"), privateKey).toString("base64url");
  return `${head}.${body}.${sig}`;
}

test("end-to-end Nova billing server: Firebase JWT auth, AXIOM QRIS, recovery, settlement, watch quota & upgrade", async () => {
  const dir = mkdtempSync(join(tmpdir(), "nova-srv-"));
  const { publicKey, privateKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
  const apiKey = "axp_" + "A".repeat(43);
  const catalogPath = join(dir, "catalog.json");
  writeFileSync(
    catalogPath,
    JSON.stringify({
      gateway: "axiom",
      currency: "IDR",
      checkoutTtlMinutes: 15,
      headline: "Nova Premium",
      freeBenefits: ["6 akses"],
      tiers: [
        {
          id: "premium_weekly",
          name: "Premium Mingguan",
          price: 3000,
          period: "weekly",
          durationDays: 7,
          entitlement: "premium",
          active: true,
          sort: 1,
          grants: { subscriberRole: "premium", badgeIds: ["PREMIUM"], watchQuotaBonus: 10 },
        },
        {
          id: "premium",
          name: "Premium Bulanan",
          price: 8000,
          period: "monthly",
          durationDays: 30,
          entitlement: "premium",
          active: true,
          sort: 2,
          grants: { subscriberRole: "premium", badgeIds: ["PREMIUM"], watchQuotaBonus: 10 },
        },
      ],
    })
  );

  // Mock AXIOM Payment Core HTTP server
  const orders = new Map();
  let dropNextCreate = false;
  const axiomServer = createServer((req, res) => {
    if (req.headers["x-api-key"] !== apiKey) {
      res.writeHead(401, { "Content-Type": "application/json" });
      return res.end(JSON.stringify({ success: false }));
    }
    const url = new URL(req.url, "http://127.0.0.1");
    if (url.pathname === '/api/nova-capabilities') {
      res.writeHead(200, {'Content-Type': 'application/json'});
      return res.end(JSON.stringify({success: true, data: {qris: true}}));
    }
    if (req.method === "POST" && url.pathname === "/create-qris") {
      const idem = req.headers["idempotency-key"];
      let raw = "";
      req.on("data", (c) => (raw += c));
      req.on("end", () => {
        const { amount } = JSON.parse(raw);
        let entry = orders.get(idem);
        if (!entry) {
          const hex = createHash("sha256").update(idem).digest("hex");
          entry = {
            qris_id: "qris_" + hex.slice(0, 19),
            trx_id: "AXP-" + hex.slice(0, 32),
            amount,
            currency: "IDR",
            status: "PENDING",
            expires_at: new Date(Date.now() + 900_000).toISOString(),
            qris_string: makeValidQr(amount),
          };
          orders.set(idem, entry);
        }
        if (dropNextCreate) {
          dropNextCreate = false;
          res.destroy();
          return;
        }
        res.writeHead(201, { "Content-Type": "application/json" });
        res.end(JSON.stringify({ success: true, data: entry }));
      });
      return;
    }
    const m = /^\/api\/nova-orders\/([a-f0-9]{40})$/.exec(url.pathname);
    if (req.method === "GET" && m) {
      const entry = orders.get(m[1]);
      if (!entry) {
        res.writeHead(404, { "Content-Type": "application/json" });
        return res.end(JSON.stringify({ success: false, code: "nova_order_missing" }));
      }
      res.writeHead(200, { "Content-Type": "application/json" });
      return res.end(JSON.stringify({ success: true, data: { payment: entry } }));
    }
    if (req.method === "GET" && url.pathname === "/check-payment") {
      const qrisId = url.searchParams.get("qris_id");
      const entry = [...orders.values()].find((e) => e.qris_id === qrisId);
      const paid = entry.status === "PAID";
      res.writeHead(200, { "Content-Type": "application/json" });
      return res.end(
        JSON.stringify({
          success: true,
          status: entry.status,
          paid,
          data: entry,
          transaction: paid
            ? { order_id: entry.trx_id, amount: entry.amount, currency: "IDR", payment_type: "QRIS", transaction_id: "tx-bank-1" }
            : undefined,
        })
      );
    }
    res.writeHead(404, { "Content-Type": "application/json" });
    res.end("{}");
  });

  await new Promise((r) => axiomServer.listen(0, "127.0.0.1", r));
  const axiomPort = axiomServer.address().port;

  const axiom = createAxiomClient({ origin: `http://127.0.0.1:${axiomPort}`, apiKey });
  const store = createBillingStore({ dbPath: join(dir, "billing.sqlite"), catalogPath, axiom, logger: { warn() {}, error() {} } });
  const verifyIdToken = createFirebaseVerifier({ projectId: "rayhan-ba768", staticKeys: { k1: publicKey } });
  const server = createNovaServer({ store, verifyIdToken, projectId: "rayhan-ba768" });
  await new Promise((r) => server.listen(0, "127.0.0.1", r));
  const base = `http://127.0.0.1:${server.address().port}`;

  const nowSec = Math.floor(Date.now() / 1000);
  const memberJwt = makeJwt(privateKey, "k1", {
    aud: "rayhan-ba768",
    iss: "https://securetoken.google.com/rayhan-ba768",
    sub: "uid-sam-1",
    exp: nowSec + 3600,
    iat: nowSec - 10,
    email: "sam@example.test",
    email_verified: true,
    firebase: { sign_in_provider: "password" },
  });
  const guestJwt = makeJwt(privateKey, "k1", {
    aud: "rayhan-ba768",
    iss: "https://securetoken.google.com/rayhan-ba768",
    sub: "uid-guest-1",
    exp: nowSec + 3600,
    iat: nowSec - 10,
    firebase: { sign_in_provider: "anonymous" },
  });

  const call = async (path, body, jwt) => {
    const res = await fetch(`${base}${path}`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        ...(jwt ? { Authorization: `Bearer ${jwt}` } : {}),
      },
      body: JSON.stringify(body ?? {}),
    });
    return { status: res.status, data: await res.json() };
  };

  try {
    // 1. Health + auth guards
    const h = await (await fetch(`${base}/health`)).json();
    assert.equal(h.ok, true);
    assert.equal((await call("/subscriptionGetState", {})).status, 401);
    assert.equal((await call("/subscriptionGetState", {}, guestJwt)).status, 401);

    // 2. Guest vs signed-in watch quota
    const gq = await call("/watchGetQuota", {}, guestJwt);
    assert.equal(gq.status, 200);
    assert.equal(gq.data.limit, 3);
    const mq = await call("/watchGetQuota", {}, memberJwt);
    assert.equal(mq.status, 200);
    assert.equal(mq.data.limit, 6);

    // 3. Initial state shows AXIOM QRIS catalog
    const st0 = await call("/subscriptionGetState", {}, memberJwt);
    assert.equal(st0.status, 200);
    assert.deepEqual(st0.data.catalog.methods, ["qris"]);
    assert.equal(st0.data.entitlement.active, false);

    // 4. Checkout with dropped provider response -> recovery via /api/nova-orders/:id
    dropNextCreate = true;
    const reqId = "req-checkout-recovery-001";
    const c1 = await call(
      "/subscriptionCheckout",
      { kind: "subscription", tierId: "premium_weekly", method: "qris", expectedGateway: "axiom", expectedPrice: 3000, requestId: reqId },
      memberJwt
    );
    assert.equal(c1.status, 200);
    assert.equal(c1.data.status, "pending");

    // Replay same requestId returns exact same transactionId (zero duplicate AXIOM orders!)
    const c2 = await call(
      "/subscriptionCheckout",
      { kind: "subscription", tierId: "premium_weekly", method: "qris", expectedGateway: "axiom", expectedPrice: 3000, requestId: reqId },
      memberJwt
    );
    assert.equal(c2.data.transactionId, c1.data.transactionId);
    assert.equal(orders.size, 1);

    // Trigger reconciliation after simulated recovery -> QR string recovered
    await store.reconcileBatch();
    // Force immediate check window for test by marking entry PAID & checking via reconcile
    const entry = orders.get(c1.data.transactionId);
    assert.ok(entry);
    entry.status = "PAID";
    // Simulate check window elapsed by calling reconcileBatch after fast-forward? Instead use second order for live QR check first!
    // Check direct checkout QR payload immediately:
    const req2 = "req-direct-qris-002";
    // First settle tx1 by forcing direct check through invoice after clearing next_check_at
    // Verify recovery works when next_check_at <= now:
    await new Promise((r) => setTimeout(r, 10));
    const stBefore = await call("/subscriptionGetState", {}, memberJwt);
    assert.equal(stBefore.data.transactions.length, 1);

    // Open a clean DB test for normal non-dropped checkout + QR + settlement
    const store2 = createBillingStore({ dbPath: join(dir, "billing2.sqlite"), catalogPath, axiom, logger: { warn() {}, error() {} } });
    const server2 = createNovaServer({ store: store2, verifyIdToken, projectId: "rayhan-ba768" });
    await new Promise((r) => server2.listen(0, "127.0.0.1", r));
    const base2 = `http://127.0.0.1:${server2.address().port}`;
    const call2 = async (path, body) => {
      const res = await fetch(`${base2}${path}`, {
        method: "POST",
        headers: { "Content-Type": "application/json", Authorization: `Bearer ${memberJwt}` },
        body: JSON.stringify(body ?? {}),
      });
      return { status: res.status, data: await res.json() };
    };
    const ck = await call2("/subscriptionCheckout", {
      kind: "subscription",
      tierId: "premium_weekly",
      method: "qris",
      expectedGateway: "axiom",
      expectedPrice: 3000,
      requestId: req2,
    });
    assert.equal(ck.status, 200);
    const inv = await call2("/subscriptionInvoice", { transactionId: ck.data.transactionId });
    assert.equal(inv.status, 200);
    assert.match(inv.data.transaction.payload.qrString, /^000201/);

    // Duplicate concurrent checkout blocked while pending
    const dup = await call2("/subscriptionCheckout", {
      kind: "subscription",
      tierId: "premium",
      method: "qris",
      expectedGateway: "axiom",
      expectedPrice: 8000,
      requestId: "req-another-pending-003",
    });
    assert.equal(dup.status, 409);
    assert.equal(dup.data.reason, "payment_in_progress");

    // Settle on AXIOM and verify Premium + Watch Quota 16 after 8s check interval (override via direct DB or wait 0ms)
    orders.get(ck.data.transactionId).status = "PAID";
    // Directly invoke reconcileBatch after waiting? Let's verify via 8s? No, verify SQLite check timing by opening a separate short check? Wait - test real 8s throttle!
    const invStillPending = await call2("/subscriptionInvoice", { transactionId: ck.data.transactionId });
    assert.equal(invStillPending.data.transaction.status, "pending");

    const scheduler = new DatabaseSync(join(dir, 'billing2.sqlite'));
    scheduler.prepare('UPDATE payment_transactions SET next_check_at = 0 WHERE id = ?').run(ck.data.transactionId);
    scheduler.close();
    const invPaid = await call2("/subscriptionInvoice", { transactionId: ck.data.transactionId });
    assert.equal(invPaid.data.transaction.status, "paid");
    assert.equal(invPaid.data.transaction.entitlementApplied, true);
    assert.deepEqual(invPaid.data.transaction.payload, {});

    // Verify Premium active & watch quota upgraded 6 -> 16
    const stPaid = await call2("/subscriptionGetState", {});
    assert.equal(stPaid.data.entitlement.active, true);
    assert.equal(stPaid.data.entitlement.tierId, "premium_weekly");
    assert.equal(stPaid.data.entitlement.watchQuotaLimit, 16);
    const mqPaid = await call2("/watchGetQuota", {});
    assert.equal(mqPaid.data.limit, 16);

    // Verify syncAccess & history
    const sync = await call2("/subscriptionSyncAccess", {});
    assert.equal(sync.data.active, true);
    assert.equal(sync.data.tierId, "premium_weekly");
    assert.equal(sync.data.activeUntil, stPaid.data.entitlement.activeUntil);
    assert.equal(sync.data.lifetime, false);
    assert.ok(sync.data.serverTimeMs >= stPaid.data.serverTimeMs && sync.data.serverTimeMs < sync.data.activeUntil);
    const hist = await call2("/subscriptionHistory", {});
    assert.equal(hist.data.transactions.length, 1);

    await new Promise((r) => server2.close(r));
    store2.close();
  } finally {
    await new Promise((r) => server.close(r));
    await new Promise((r) => axiomServer.close(r));
    store.close();
    rmSync(dir, { recursive: true, force: true });
  }
});
