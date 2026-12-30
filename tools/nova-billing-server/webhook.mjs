import { createHmac, timingSafeEqual } from 'node:crypto';
import { ApiError } from './store.mjs';

// The merchant signs the original JSON bytes and retries that same payload.
// Its timestamp is the observation time, not a fresh delivery timestamp.
export function settlement(raw, signature, key) {
  if (!key || key.length < 32 || key.length > 256) {
    throw new ApiError('unavailable', 'webhook_not_configured', 503);
  }
  const digest = createHmac('sha256', key).update(raw).digest();
  if (typeof signature !== 'string' || !/^[a-f0-9]{64}$/.test(signature) ||
      !timingSafeEqual(digest, Buffer.from(signature, 'hex'))) {
    throw new ApiError('unauthenticated', 'invalid_signature', 401);
  }
  let event;
  try { event = JSON.parse(new TextDecoder('utf-8', {fatal: true}).decode(raw)); }
  catch { throw new ApiError('invalid-argument', 'invalid_json'); }
  const tx = event?.transaction;
  if (event?.event !== 'transaction.received' || typeof tx?.order_id !== 'string' ||
      !/^[a-zA-Z0-9_-]{1,64}$/.test(tx.order_id) || event.event_id !== `qris:${tx.order_id}:settlement` ||
      typeof event.timestamp !== 'string' || !Number.isFinite(Date.parse(event.timestamp)) ||
      Date.parse(event.timestamp) > Date.now() + 300_000 ||
      tx.status !== 'settlement' || tx.payment_type !== 'qris' || tx.currency !== 'IDR' ||
      !Number.isSafeInteger(tx.amount) || tx.amount < 1 || tx.amount > 10_000_000 ||
      typeof tx.id !== 'string' || !/^[!-~]{1,128}$/.test(tx.id)) {
    throw new ApiError('invalid-argument', 'invalid_settlement');
  }
  return tx;
}
