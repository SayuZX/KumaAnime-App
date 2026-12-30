import { decodeQrImage } from './qrImage.mjs';

export class OrderRejected extends Error {
  constructor() {
    super("payment_rejected");
  }
}

function isObject(value) {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function matches(value, pattern) {
  return typeof value === "string" && pattern.test(value);
}

function verify(valid) {
  if (!valid) throw new Error("payment_unverified");
}

function validOrder(order) {
  return (
    matches(order.id, /^[a-f0-9]{40}$/) &&
    Number.isSafeInteger(order.expiresAtMs) &&
    order.expiresAtMs > 0 &&
    Number.isSafeInteger(order.amount) &&
    order.amount >= 1 &&
    order.amount <= 10_000_000
  );
}

function parseExpiry(value) {
  verify(matches(value, /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z$/));
  const timestamp = Date.parse(value);
  verify(Number.isFinite(timestamp) && new Date(timestamp).toISOString() === value);
  return timestamp;
}

// Validate EMV Merchant-Presented Dynamic QRIS TLV tags + CRC16-CCITT + exact IDR amount.
function instructions(value, amount) {
  verify(matches(value, /^000201[ -~]{1,2042}6304[0-9A-F]{4}$/));
  const fields = new Map();
  for (let i = 0; i < value.length; ) {
    const header = value.slice(i, i + 4);
    verify(/^\d{4}$/.test(header));
    const tag = header.slice(0, 2);
    const length = Number(header.slice(2));
    i += 4;
    verify(length > 0 && i + length <= value.length && !fields.has(tag));
    fields.set(tag, value.slice(i, i + length));
    i += length;
  }
  verify(
    fields.get("01") === "12" &&
      fields.has("59") && fields.get("59").trim().length > 0 &&
      fields.get("53") === "360" &&
      fields.get("58") === "ID" &&
      (fields.get("54") === String(amount) || fields.get("54") === `${amount}.00`)
  );
  let crc = 0xffff;
  for (let i = 0; i < value.length - 4; i++) {
    crc ^= value.charCodeAt(i) << 8;
    for (let bit = 0; bit < 8; bit++) {
      crc = ((crc << 1) ^ (crc & 0x8000 ? 0x1021 : 0)) & 0xffff;
    }
  }
  verify(fields.get("63") === crc.toString(16).toUpperCase().padStart(4, "0"));
  return { qrString: value, merchantName: fields.get("59").trim() };
}

export function verifyQrString(value, amount) {
  return instructions(value, amount).qrString;
}

function axiomRefs(order, row) {
  verify(isObject(row) && row.amount === order.amount && (row.currency === undefined || row.currency === "IDR"));
  verify(matches(row.qris_id, /^[A-Za-z0-9_-]{24}$/) && matches(row.trx_id, /^AXP-[a-f0-9]{32}$/));
  verify(
    (order.providerRef === undefined || order.providerRef === row.qris_id) &&
      (order.providerOrderId === undefined || order.providerOrderId === row.trx_id)
  );
  verify(row.status === "PENDING" || row.status === "PAID" || row.status === "EXPIRED");
  return {
    providerRef: row.qris_id,
    providerOrderId: row.trx_id,
    expiresAtMs: parseExpiry(row.expires_at),
    status: row.status === "EXPIRED" ? "expired" : "pending",
  };
}

export function createAxiomClient({ origin, apiKey, fetchImpl = fetch }) {
  if (!origin || !matches(apiKey, /^axp_[A-Za-z0-9_-]{43}$/)) {
    throw new Error("Invalid AXIOM origin or customer API key");
  }
  const url = new URL(origin);
  if (url.username || url.password || url.search || url.hash || url.pathname !== '/' ||
      (url.protocol !== 'https:' && !(url.protocol === 'http:' && url.hostname === '127.0.0.1'))) {
    throw new Error('Invalid AXIOM origin');
  }
  const cleanOrigin = url.origin;

  async function request(path, charge, cancellation = false) {
    const headers = {
      Accept: "application/json",
      "Content-Type": "application/json",
      "X-API-Key": apiKey,
    };
    if (charge) headers["Idempotency-Key"] = charge.id;
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 15_000);
    try {
      const response = await fetchImpl(cleanOrigin + path, {
        method: charge ? "POST" : "GET",
        headers,
        redirect: "error",
        signal: controller.signal,
        body: charge ? JSON.stringify({ amount: charge.amount, ...(cancellation && {
          qris_id: charge.providerRef, trx_id: charge.providerOrderId,
        }) }) : undefined,
      });
      const http = response.status;
      if (http !== 200 && !(charge ? http === 201 : http === 404)) {
        throw new Error('gateway_unavailable');
      }
      verify(response.body && /^application\/json(?:\s*;|$)/i.test(response.headers.get("content-type") ?? ""));
      const reader = response.body.getReader();
      const decoder = new TextDecoder("utf-8", { fatal: true });
      let text = "";
      let bytes = 0;
      for (;;) {
        const chunk = await reader.read();
        if (chunk.done) break;
        bytes += chunk.value.byteLength;
        verify(bytes <= 384 * 1024);
        text += decoder.decode(chunk.value, { stream: true });
      }
      const data = JSON.parse(text + decoder.decode());
      verify(isObject(data));
      return { http, data };
    } catch (error) {
      controller.abort();
      throw new Error(error.message === 'payment_unverified' ? 'payment_unverified' : 'gateway_unavailable');
    } finally {
      clearTimeout(timer);
    }
  }

  async function payload(source, amount) {
    const text = source.qris_string || source.qr_string || await decodeQrImage(source, fetchImpl);
    return instructions(text, amount);
  }

  let probe, availableUntil = 0;
  async function availability() {
    if (!probe || Date.now() >= availableUntil) {
      availableUntil = Date.now() + 60_000;
      probe = request('/api/nova-capabilities').then(({ http, data }) => {
        verify(http === 200 && data.success === true && typeof data.data?.qris === 'boolean');
        return data.data.qris ? null : 'qris_inactive';
      }).catch(() => {
        availableUntil = Date.now() + 10_000;
        return 'gateway_unavailable';
      });
    }
    return probe;
  }

  return {
    configured: true,
    availability,
    async createOrder(order) {
      verify(order.providerRef === undefined && order.providerOrderId === undefined);
      if (!validOrder(order) || order.expiresAtMs <= Date.now()) throw new OrderRejected();
      const { data } = await request("/create-qris", order);
      verify(data.success === true && isObject(data.data));
      const invoice = data.data;
      const result = axiomRefs(order, invoice);
      if (invoice.status === "PENDING" && result.expiresAtMs > Date.now()) {
        result.payload = await payload(invoice, order.amount);
      }
      return result;
    },

    async cancelOrder(order) {
      verify(validOrder(order) && order.providerRef && order.providerOrderId);
      const { data } = await request(`/api/nova-orders/${order.id}/cancel`, order, true);
      verify(data.success === true && isObject(data.data?.payment));
      const { payment, outcome } = data.data;
      const result = axiomRefs(order, payment);
      if (payment.status === 'PAID' || outcome === 'settlement') return this.checkOrder(order);
      verify(payment.status === 'EXPIRED' && ['cancel', 'expire', 'deny', 'failure'].includes(outcome));
      if (outcome === 'cancel') result.status = 'cancelled';
      if (outcome === 'deny' || outcome === 'failure') result.status = 'failed';
      return result;
    },

    async checkOrder(order) {
      verify(validOrder(order));
      let { providerRef, providerOrderId } = order;
      let recovered;
      if (providerRef === undefined && providerOrderId === undefined) {
        const { http, data } = await request(`/api/nova-orders/${order.id}`);
        if (http === 404 && data.success === false && data.code === "nova_order_missing" && data.data === undefined) {
          throw new OrderRejected();
        }
        verify(http === 200 && data.success === true && isObject(data.data) && isObject(data.data.payment));
        recovered = data.data.payment;
        ({ providerRef, providerOrderId } = axiomRefs(order, recovered));
      }
      verify(matches(providerRef, /^[A-Za-z0-9_-]{24}$/) && matches(providerOrderId, /^AXP-[a-f0-9]{32}$/));
      const { http, data } = await request(`/check-payment?qris_id=${providerRef}&amount=${order.amount}`);
      verify(http === 200 && data.success === true && isObject(data.data) && data.status === data.data.status);
      const result = axiomRefs({ ...order, providerRef, providerOrderId }, data.data);
      verify(data.paid === (data.status === "PAID"));
      if (data.paid) {
        const tx = data.transaction;
        verify(
          isObject(tx) &&
            tx.order_id === providerOrderId &&
            tx.amount === order.amount &&
            tx.payment_type === "QRIS" &&
            matches(tx.transaction_id, /^[!-~]{1,128}$/) &&
            (tx.currency === undefined || tx.currency === "IDR")
        );
        result.status = "paid";
        result.providerTransactionId = tx.transaction_id;
      } else if ((recovered || order.recoverInstructions) && result.status === "pending" && result.expiresAtMs > Date.now()) {
        if (recovered) verify(recovered.status === "PENDING");
        if (data.data.qr_image_url || data.data.qr_base64 || data.data.qris_base64) {
          recovered = data.data;
        } else if (!recovered?.qris_string && !recovered?.qr_string) {
          const refresh = await request(`/api/nova-orders/${order.id}`);
          const body = refresh.data;
          verify(refresh.http === 200 && body.success === true && isObject(body.data) && isObject(body.data.payment));
          recovered = body.data.payment;
          axiomRefs({ ...order, providerRef, providerOrderId }, recovered);
          verify(recovered.status === "PENDING");
        }
        result.payload = await payload(recovered, order.amount);
      }
      return result;
    },
  };
}
