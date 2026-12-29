'use strict';

const {busy} = require('./policy.cjs');
const {expired} = require('./access.cjs');

function lifecycle(ctx) {
  const {store, config, access, limits} = ctx;
  const {statement} = store;
  const locks = new Map();
  let stopping = false;
  let timer, sweeping;
  let failed = 0;
  let lastSuccess = 0;

  // One queue per opaque file, never a global mutex. Hold through the final
  // response write: final ACK, cancellation, TTL and removal cannot race GET.
  async function exclusive(id, callback) {
    const previous = locks.get(id);
    if (previous?.waiting >= 12) busy('media_busy');
    const slot = {waiting: (previous?.waiting ?? 0) + 1};
    slot.done = new Promise(resolve => { slot.release = resolve; });
    locks.set(id, slot);
    try {
      if (previous) await previous.done;
      return await callback();
    } finally {
      if (locks.get(id) === slot) locks.delete(id);
      slot.release();
    }
  }

  async function reconcile(item) {
    if (item.publishing) {
      // Main-store commit and media-store commit are separate. Only a matching
      // nonforwardable message written by send() can complete this journal.
      const row = (await access.messageRef(item).get()).data();
      if (access.isMessage(item, row)) store.publish(item.id);
      else statement('UPDATE transfers SET publishing=0 WHERE id=?').run(item.id);
      item = store.transfer(item.id);
    }
    if (!expired(item) && Date.now() >= item.deadline) {
      store.atomic(() => store.finish(item.id, 'expired'));
      item = store.transfer(item.id);
    }
    if (expired(item) && item.reserved) await ctx.blobs.discard(item);
    return item;
  }
  function withItem(id, callback) {
    return exclusive(id, async () => {
      const item = await reconcile(store.transfer(id));
      const before = item.state;
      const result = await callback(item);
      const final = store.transfer(id);
      if (final.state !== before && expired(final) && final.reserved) {
        // The transition is already durable. A failed unlink must not turn a
        // successful ACK into an error or free capacity prematurely.
        try { await ctx.blobs.discard(final); } catch { failed++; }
      }
      return result;
    });
  }
  async function clean() {
    const now = Date.now();
    limits.sweep();
    const ids = statement(`SELECT id FROM transfers WHERE publishing=1 OR
      (state IN ('direct','uploading','ready','published') AND deadline<=?) OR
      (state IN ('expired','cancelled','delivered') AND reserved>0) ORDER BY deadline LIMIT 256`).all(now);
    for (const {id} of ids) {
      if (stopping) return;
      if (locks.has(id)) continue;
      try { await exclusive(id, () => reconcile(store.transfer(id))); }
      catch { failed++; }
    }
    if (stopping) return;
    statement('DELETE FROM signals WHERE at<?').run(now - 5 * 60000);
    statement('DELETE FROM requests WHERE at<?').run(now - config.public.ttlSeconds * 1000);
    // Keep operation tombstones so cancelled and previously published IDs
    // cannot be reused. Only abandoned plans need their original device set.
    statement(`DELETE FROM recipients WHERE id IN (SELECT id FROM transfers WHERE published=0 AND abandoned=0
      AND state IN ('expired','cancelled') AND reserved=0 AND deadline<?)`).run(now - 86400000);
    await ctx.revocation.sweep(() => stopping);
    if (!stopping) await ctx.blobs.orphanSweep();
    lastSuccess = Date.now();
  }
  function run() {
    if (!sweeping && !stopping) {
      sweeping = clean().catch(() => { failed++; console.warn('nova_media_cleanup_failed'); }).finally(() => { sweeping = null; });
    }
  }
  function start() {
    run();
    timer = setInterval(run, config.clean).unref();
  }
  function close() {
    stopping = true;
    ctx.revocation.unlisten();
    clearInterval(timer);
    if (!sweeping && !locks.size) store.close();
    else Promise.all([sweeping, ...Array.from(locks.values(), lock => lock.done)]).then(() => store.close());
  }
  return {start, close, withItem, reconcile, exclusive, run,
    metrics: () => ({cleanupErrors: failed, lastCleanup: lastSuccess, activeFiles: locks.size})};
}

module.exports = {lifecycle};
