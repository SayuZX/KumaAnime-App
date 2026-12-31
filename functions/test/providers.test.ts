import assert from "node:assert/strict";
import {test, type TestContext} from "node:test";
import {
  axiomConfigured, billingSecrets, checkOrder, createOrder, OrderRejected, type ProviderOrder,
} from "../src/payments/providers";

const now = Date.UTC(2026, 10, 1, 17, 1, 30);
const expiresAtMs = now + 900_000;
const axOrder: ProviderOrder = {id: "a".repeat(40), amount: 15_000, expiresAtMs};
const axiom = {origin: "https://payments.example.com", allowProduction: true, apiKey: "axp_" + "x".repeat(43)};
const config = {axiom};
const qr = "0002010102125204000053033605405150005802ID5909NOVA TEST6007BANDUNG6304795D";
const row = {
  qris_id: "x".repeat(24), trx_id: "AXP-" + "b".repeat(32), amount: axOrder.amount, status: "PENDING",
  expires_at: new Date(expiresAtMs).toISOString(),
};
const axBound = {...axOrder, providerRef: row.qris_id, providerOrderId: row.trx_id};
const axPaid = {
  success: true, paid: true, status: "PAID", data: {...row, status: "PAID"},
  transaction: {transaction_id: "ax-tx", order_id: row.trx_id, amount: axOrder.amount, payment_type: "QRIS"},
};

function offline(t: TestContext) {
  let secret = JSON.stringify(config);
  t.mock.method(billingSecrets[0], "value", () => secret);
  t.mock.method(Date, "now", () => now);
  const calls: {url: string; options: RequestInit}[] = [];
  const replies: unknown[] = [];
  t.mock.method(globalThis, "fetch", async (url: string, options: RequestInit) => {
    calls.push({url, options});
    if (!replies.length) throw new Error("unexpected request");
    const next = replies.shift();
    if (next instanceof Error) throw next;
    return next instanceof Response ? next : Response.json(next);
  });
  return {
    calls, replies,
    configure(value: unknown) { secret = typeof value === "string" ? value : JSON.stringify(value); },
  };
}

test("unavailable, disabled and unsafe providers cannot issue invoices", async t => {
  const fx = offline(t);
  for (const bad of ["not-json", {}, {axiom: {...axiom, allowProduction: false}}, {axiom: {...axiom, sandbox: true}},
    {axiom: {...axiom, apiKey: "master"}}, ...["http://payments.example.com", "https://127.0.0.1",
      "https://user:password@example.com", "https://example.com:1234", "https://example.com/v2"].map(origin => ({axiom: {...axiom, origin}}))]) {
    fx.configure(bad);
    assert.equal(axiomConfigured(), false);
    await assert.rejects(createOrder(axOrder), OrderRejected);
  }
  fx.configure(config);
  for (const amount of [0, -1, NaN, 1.5, 10_000_001]) await assert.rejects(createOrder({...axOrder, amount}), OrderRejected);
  await assert.rejects(createOrder({...axOrder, expiresAtMs: now}), OrderRejected);
  await assert.rejects(createOrder(axBound), /payment_unverified/);
  await assert.rejects(checkOrder({...axBound, id: "../status"}), /payment_unverified/);
  assert.equal(fx.calls.length, 0);
});

test("valid QR with wrong price, invalid CRC and swapped order are rejected", async t => {
  const fx = offline(t);
  for (const qris_string of ["0002010102125204000053033605405250005802ID5909NOVA TEST6007BANDUNG630412A3", qr.slice(0, -1) + "A", "000201"]) {
    fx.replies.push({success: true, data: {...row, qris_string}});
    await assert.rejects(createOrder(axOrder), /payment_unverified/);
  }
  fx.replies.push({success: true, data: {payment: {...row, qris_string: qr}}},
    {...axPaid, data: {...axPaid.data, qris_id: "y".repeat(24)}});
  await assert.rejects(checkOrder(axOrder), /payment_unverified/);
});

test("AXIOM customer API binds QR and provider transaction; POST never credits an order", async t => {
  const fx = offline(t);
  fx.replies.push({success: true, data: {...row, qris_string: qr}}, axPaid, axPaid);
  const invoice = await createOrder(axOrder);
  assert.deepEqual(invoice, {status: "pending", providerRef: row.qris_id, providerOrderId: row.trx_id,
    expiresAtMs, payload: {qrString: qr}});
  const {url, options} = fx.calls[0];
  assert.equal(url, axiom.origin + "/create-qris");
  assert.deepEqual(JSON.parse(String(options.body)), {amount: 15000});
  assert.equal(new Headers(options.headers).get("X-API-Key"), axiom.apiKey);
  assert.equal(new Headers(options.headers).get("Idempotency-Key"), axOrder.id);
  assert.equal((await createOrder(axOrder)).status, "pending");
  const verified = await checkOrder(axBound);
  assert.equal(verified.status, "paid");
  assert.equal(verified.providerTransactionId, axPaid.transaction.transaction_id);
  assert.equal(fx.calls[2].url, `${axiom.origin}/check-payment?qris_id=${row.qris_id}&amount=15000`);
  for (const override of [{paid: false}, {success: false}, {status: "PENDING"}, {transaction: null},
    {data: {...axPaid.data, amount: 16000}}, {data: {...axPaid.data, qris_id: "z".repeat(24)}},
    {data: {...axPaid.data, trx_id: "AXP-" + "c".repeat(32)}}, {transaction: {...axPaid.transaction, amount: 2}},
    {transaction: {...axPaid.transaction, order_id: "wrong"}}, {transaction: {...axPaid.transaction, payment_type: "CARD"}}]) {
    fx.replies.push({...axPaid, ...override});
    await assert.rejects(checkOrder(axBound), /payment_unverified/);
  }
});

test("lost responses recover using only authenticated GET and recheck AXIOM ownership", async t => {
  const fx = offline(t);
  const pending = {success: true, status: "PENDING", paid: false, data: row};
  const lookup = {success: true, data: {payment: {...row, qris_string: qr}}};
  fx.replies.push(lookup, pending, lookup, axPaid,
    {success: true, data: {payment: {...row, amount: axOrder.amount + 1}}},
    {success: true, data: {payment: row}}, pending, lookup);
  assert.deepEqual((await checkOrder(axOrder)).payload, {qrString: qr});
  assert.equal(fx.calls[0].url, `${axiom.origin}/api/nova-orders/${axOrder.id}`);
  assert.equal((await checkOrder(axOrder)).status, "paid");
  await assert.rejects(checkOrder(axOrder), /payment_unverified/);
  assert.deepEqual((await checkOrder(axOrder)).payload, {qrString: qr});
  assert.equal(fx.calls.length, 8);
  assert.ok(fx.calls.every(call => call.options.method === "GET"));
});

test("a delayed check cannot recover QR instructions from a paid or expired lookup", async t => {
  const fx = offline(t);
  for (const status of ["PAID", "EXPIRED"]) {
    fx.replies.push({success: true, data: {payment: {...row, qris_string: qr, status}}},
      {success: true, status: "PENDING", paid: false, data: row});
    await assert.rejects(checkOrder(axOrder), /payment_unverified/);
  }
});

test("only explicit unbound lookup misses can be reconciled as missing", async t => {
  const fx = offline(t);
  const missing = {success: false, code: "nova_order_missing"};
  fx.replies.push(Response.json(missing, {status: 404}), Response.json(missing, {status: 404}),
    Response.json({message: "route missing"}, {status: 404}));
  await assert.rejects(checkOrder(axOrder), OrderRejected);
  await assert.rejects(checkOrder(axBound), /payment_unverified/);
  await assert.rejects(checkOrder(axOrder), /payment_unverified/);
});

test("transport, malformed, unavailable and duplicate-order failures neither leak nor retry POST", async t => {
  const fx = offline(t);
  const replies = [new Error("secret URL"), new Error("timeout"), new Response("not JSON"),
    new Response("{broken", {headers: {"Content-Type": "application/json"}}),
    Response.json({error: "credential"}, {status: 503}), Response.redirect("https://example.com", 307),
    Response.json({error: "in process"}, {status: 202}), Response.json({message: "x".repeat(65537)}),
    {status_code: "406", status_message: "duplicate order"}];
  fx.replies.push(...replies, {success: false, data: row});
  for (const _reply of replies) await assert.rejects(createOrder(axOrder), {message: "payment_unverified"});
  await assert.rejects(createOrder(axOrder), {message: "payment_unverified"});
  assert.equal(fx.calls.length, replies.length + 1);
  assert.ok(fx.calls.every(call => call.options.method === "POST" && call.options.redirect === "error"));
});
