import {defineSecret} from "firebase-functions/params";

export interface ProviderOrder {
  id: string;
  amount: number;
  expiresAtMs: number;
  providerRef?: string;
  providerOrderId?: string;
}

export interface ProviderResult {
  status: "pending" | "paid" | "expired";
  providerRef: string;
  providerOrderId: string;
  providerTransactionId?: string;
  expiresAtMs: number;
  payload?: {qrString: string};
}

// Only local preflight failures and authenticated, unbound lookup misses qualify.
export class OrderRejected extends Error {
  constructor() {
    super("payment_rejected");
  }
}

const gatewayConfig = defineSecret("NOVA_GATEWAY_CONFIG");
export const billingSecrets = [gatewayConfig];
type Config = {origin: string; apiKey: string};
type Json = Record<string, unknown>;

function object(value: unknown): value is Json {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function matches(value: unknown, pattern: RegExp): value is string {
  return typeof value === "string" && pattern.test(value);
}

function axiomOrigin(value: unknown): string | undefined {
  if (typeof value !== "string" || !URL.canParse(value)) return;
  const url = new URL(value);
  if (url.protocol !== "https:" || url.port || (value !== url.origin && value !== url.origin + "/")) return;
  if (!/^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$/.test(url.hostname) ||
      /\.(local|localhost|internal)$/.test(url.hostname)) return;
  return url.origin;
}

function config(): Config | undefined {
  const raw = gatewayConfig.value();
  if (!raw) return;
  let root: unknown;
  try {
    root = JSON.parse(raw);
  } catch {
    return;
  }
  const cfg = object(root) && root.axiom;
  if (!object(cfg) || cfg.allowProduction !== true || cfg.sandbox ||
      !matches(cfg.apiKey, /^axp_[A-Za-z0-9_-]{43}$/)) return;
  const origin = axiomOrigin(cfg.origin);
  return origin ? {origin, apiKey: cfg.apiKey} : undefined;
}

export function axiomConfigured(): boolean {
  return !!config();
}

function verify(valid: unknown): asserts valid {
  if (!valid) throw new Error("payment_unverified");
}

function validOrder(order: ProviderOrder): boolean {
  return matches(order.id, /^[a-f0-9]{40}$/) && Number.isSafeInteger(order.expiresAtMs) &&
    order.expiresAtMs > 0 && Number.isSafeInteger(order.amount) && order.amount >= 1 && order.amount <= 10_000_000;
}

async function request(cfg: Config, path: string, charge?: ProviderOrder): Promise<{http: number; data: Json}> {
  const headers: Record<string, string> = {Accept: "application/json", "Content-Type": "application/json", "X-API-Key": cfg.apiKey};
  if (charge) headers["Idempotency-Key"] = charge.id;
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 8_000);
  try {
    const response = await fetch(cfg.origin + path, {
      method: charge ? "POST" : "GET", headers, redirect: "error", signal: controller.signal,
      body: charge ? JSON.stringify({amount: charge.amount}) : undefined,
    });
    const http = response.status;
    verify(http === 200 || (charge ? http === 201 : http === 404));
    verify(response.body && /^application\/json(?:\s*;|$)/i.test(response.headers.get("content-type") ?? ""));
    const reader = response.body.getReader();
    const decoder = new TextDecoder("utf-8", {fatal: true});
    let text = "";
    let bytes = 0;
    for (;;) {
      const chunk = await reader.read();
      if (chunk.done) break;
      bytes += chunk.value.byteLength;
      verify(bytes <= 65_536);
      text += decoder.decode(chunk.value, {stream: true});
    }
    const data: unknown = JSON.parse(text + decoder.decode());
    verify(object(data));
    return {http, data};
  } catch {
    controller.abort();
    throw new Error("payment_unverified");
  } finally {
    clearTimeout(timeout);
  }
}

function expiry(value: unknown): number {
  verify(matches(value, /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z$/));
  const timestamp = Date.parse(value);
  verify(Number.isFinite(timestamp) && new Date(timestamp).toISOString() === value);
  return timestamp;
}

// Dynamic QRIS is EMV merchant-presented TLV. Check the actual displayed amount, not just the JSON envelope.
function qrString(value: unknown, amount: number): string {
  verify(matches(value, /^000201[ -~]{1,2042}6304[0-9A-F]{4}$/));
  const fields = new Map<string, string>();
  for (let i = 0; i < value.length;) {
    const header = value.slice(i, i + 4);
    verify(/^\d{4}$/.test(header));
    const tag = header.slice(0, 2);
    const length = Number(header.slice(2));
    i += 4;
    verify(length > 0 && i + length <= value.length && !fields.has(tag));
    fields.set(tag, value.slice(i, i + length));
    i += length;
  }
  verify(fields.get("01") === "12" && fields.get("53") === "360" && fields.get("58") === "ID" &&
    (fields.get("54") === String(amount) || fields.get("54") === `${amount}.00`));
  let crc = 0xffff;
  for (let i = 0; i < value.length - 4; i++) {
    crc ^= value.charCodeAt(i) << 8;
    for (let bit = 0; bit < 8; bit++) crc = ((crc << 1) ^ (crc & 0x8000 ? 0x1021 : 0)) & 0xffff;
  }
  verify(fields.get("63") === crc.toString(16).toUpperCase().padStart(4, "0"));
  return value;
}

function axiomRefs(order: ProviderOrder, row: unknown): ProviderResult {
  verify(object(row) && row.amount === order.amount && (row.currency === undefined || row.currency === "IDR"));
  verify(matches(row.qris_id, /^[A-Za-z0-9_-]{24}$/) && matches(row.trx_id, /^AXP-[a-f0-9]{32}$/));
  verify((order.providerRef === undefined || order.providerRef === row.qris_id) &&
    (order.providerOrderId === undefined || order.providerOrderId === row.trx_id));
  verify(row.status === "PENDING" || row.status === "PAID" || row.status === "EXPIRED");
  return {
    providerRef: row.qris_id, providerOrderId: row.trx_id, expiresAtMs: expiry(row.expires_at),
    status: row.status === "EXPIRED" ? "expired" : "pending",
  };
}

export async function createOrder(order: ProviderOrder): Promise<ProviderResult> {
  verify(order.providerRef === undefined && order.providerOrderId === undefined);
  const cfg = config();
  if (!cfg || !validOrder(order) || order.expiresAtMs <= Date.now()) throw new OrderRejected();
  const {data} = await request(cfg, "/create-qris", order);
  verify(data.success === true && object(data.data));
  const invoice = data.data;
  const result = axiomRefs(order, invoice);
  if (invoice.status === "PENDING" && result.expiresAtMs > Date.now()) {
    result.payload = {qrString: qrString(invoice.qris_string, order.amount)};
  }
  return result;
}

export async function checkOrder(order: ProviderOrder): Promise<ProviderResult> {
  const cfg = config();
  verify(cfg && validOrder(order));
  let {providerRef, providerOrderId} = order;
  let recovered: Json | undefined;
  if (providerRef === undefined && providerOrderId === undefined) {
    const {http, data} = await request(cfg, `/api/nova-orders/${order.id}`);
    if (http === 404 && data.success === false && data.code === "nova_order_missing" && data.data === undefined) {
      throw new OrderRejected();
    }
    verify(http === 200 && data.success === true && object(data.data) && object(data.data.payment));
    recovered = data.data.payment;
    ({providerRef, providerOrderId} = axiomRefs(order, recovered));
  }
  verify(matches(providerRef, /^[A-Za-z0-9_-]{24}$/) && matches(providerOrderId, /^AXP-[a-f0-9]{32}$/));
  const {http, data} = await request(cfg, `/check-payment?qris_id=${providerRef}&amount=${order.amount}`);
  verify(http === 200 && data.success === true && object(data.data) && data.status === data.data.status);
  const result = axiomRefs({...order, providerRef, providerOrderId}, data.data);
  verify(data.paid === (data.status === "PAID"));
  if (data.paid) {
    const tx = data.transaction;
    verify(object(tx) && tx.order_id === providerOrderId && tx.amount === order.amount &&
      tx.payment_type === "QRIS" && matches(tx.transaction_id, /^[!-~]{1,128}$/) &&
      (tx.currency === undefined || tx.currency === "IDR"));
    result.status = "paid";
    result.providerTransactionId = tx.transaction_id;
  } else if (recovered && result.status === "pending" && result.expiresAtMs > Date.now()) {
    verify(recovered.status === "PENDING");
    // Recovery may race the worker that fills the QR after an interrupted creation.
    if (!recovered.qris_string) {
      const refresh = await request(cfg, `/api/nova-orders/${order.id}`);
      const body = refresh.data;
      verify(refresh.http === 200 && body.success === true && object(body.data) && object(body.data.payment));
      recovered = body.data.payment;
      axiomRefs({...order, providerRef, providerOrderId}, recovered);
      verify(recovered.status === "PENDING");
    }
    result.payload = {qrString: qrString(recovered.qris_string, order.amount)};
  }
  return result;
}
