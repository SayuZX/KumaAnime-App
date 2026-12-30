'use strict';

const {ProviderRegistry} = require('./provider_registry.cjs');
const {RequestManager, HealthMonitor, SharedRequests, digest, failure} = require('./request.cjs');
const {parseInput, normalize, aggregate} = require('./catalog.cjs');

const maxResultSize = 3750000;

// A page of episodes or search hits may carry grants below the root object.
function containsMedia(row) {
  return !!(row.sources?.length || row.pages?.length || row.items?.some(containsMedia) ||
    row.units?.some(containsMedia) || row.related?.some(containsMedia));
}
class ContentEngine {
  #requests = new SharedRequests();
  #lastRefresh = new Map();
  #epochs = new Map();
  #lastCleanup = 0;
  constructor({db, providers, request, now = Date.now, moderate, observe, verifyRequests}) {
    this.db = db;
    this.now = now;
    this.moderate = moderate;
    this.observe = observe;
    this.verifyRequests = verifyRequests;
    this.http = new RequestManager({request, now});
    this.health = new HealthMonitor(now);
    this.registry = new ProviderRegistry(db, providers, this.health, now);
    this.cache = db.collection('nova_content_cache');
    this.log = db.collection('nova_sync_log');
  }
  async clear(id) {
    this.registry.get(id);
    this.#epochs.set(id, (this.#epochs.get(id) ?? 0) + 1);
    this.http.clear(id);
    const collection = this.cache.where('provider', '==', id).select().limit(100);
    for (;;) {
      const snapshot = await collection.get();
      if (snapshot.empty) return;
      const batch = this.db.batch();
      for (const doc of snapshot.docs) batch.delete(doc.ref);
      await batch.commit();
      if (snapshot.size < 100) return;
    }
  }
  async cleanup() {
    if (this.#lastCleanup > this.now() - 5 * 60000) return;
    this.#lastCleanup = this.now();
    for (const collection of [this.cache, this.log, this.db.collection('content_parties')]) {
      const stale = await collection.where('expiresAt', '<=', this.now()).select().limit(128).get();
      if (!stale.empty) {
        const batch = this.db.batch();
        for (const doc of stale.docs) batch.delete(doc.ref);
        await batch.commit();
      }
    }
  }
  async #invoke(provider, input, signal) {
    const fn = provider[input.action];
    if (!fn) throw failure('not-found', 'unsupported_operation');
    const timer = AbortSignal.timeout(18000);
    const combined = signal ? AbortSignal.any([timer, signal]) : timer;
    const ctx = this.http.context(provider, input, combined);
    return this.health.run(provider, async () => {
      const raw = await fn.call(provider, ctx);
      combined.throwIfAborted();
      return normalize(provider, input, raw);
    });
  }
  async run(provider, input, signal, force = false) {
    if (!provider.enabled || provider.maintenance) throw failure('failed-precondition', 'provider_disabled');
    const version = provider.version;
    const epoch = this.#epochs.get(provider.id) ?? 0;
    const checkCurrent = () => {
      const current = this.registry.get(provider.id);
      if (!current.enabled || current.version !== version || (this.#epochs.get(provider.id) ?? 0) !== epoch)
        throw failure('aborted', 'provider_changed');
    };
    const {refresh, ...args} = input;
    const key = digest(JSON.stringify(['metadata-v3', provider.id, version, args]));
    const cacheable =
      input.action !== 'resolve' &&
      provider.persist !== false &&
      provider.scheduled !== false &&
      !input.query &&
      !Object.keys(input.filters).length;
    return this.#requests.run(`${key}:${epoch}`, signal, async (shared) => {
      const ref = this.cache.doc(key);
      const old = cacheable ? (await ref.get()).data() : null;
      shared.throwIfAborted();
      checkCurrent();
      const now = this.now();
      const update =
        force ||
        (refresh &&
          now - (this.#lastRefresh.get(key) ?? -Infinity) >= Math.max(60000, provider.minTtlMinutes * 60000));
      if (!update && old && old.until > now) return {value: old.value, ttl: old.until - now, stale: false};
      if (update) {
        if (this.#lastRefresh.size > 512) this.#lastRefresh.delete(this.#lastRefresh.keys().next().value);
        this.#lastRefresh.set(key, now);
      }
      let value;
      try {
        value = await this.#invoke(provider, {...input, refresh: update}, shared);
      } catch (error) {
        if (shared.aborted) throw shared.reason;
        checkCurrent();
        if (
          old &&
          old.expiresAt > now &&
          ['unavailable', 'resource-exhausted', 'deadline-exceeded'].includes(error.code)
        )
          return {value: old.value, ttl: 0, stale: true};
        throw error;
      }
      checkCurrent();
      const ttl = input.action === 'resolve' || containsMedia(value) ? 0 : provider.ttlMs;
      if (cacheable && ttl > 0) {
        const json = JSON.stringify(value);
        if (Buffer.byteLength(json) <= 500000) {
          await ref.set({
            provider: provider.id,
            version,
            until: now + ttl,
            expiresAt: now + Math.min(2 * ttl, 86400000),
            value: JSON.parse(json),
          });
        }
      }
      checkCurrent();
      return {value, ttl, stale: false};
    });
  }
  async #review(items) {
    if (!items.length) return [];
    return this.moderate(this.db, items);
  }
  async #observe(rows) {
    if (!rows.length) return;
    try {
      await this.observe(this.db, rows);
    } catch (error) {
      console.warn(JSON.stringify({category: 'catalog_observe', code: error.code ?? error.name}));
    }
  }
  async #editions(item, input, signal) {
    const providers = this.registry.all().filter((p) => p.enabled && !p.maintenance &&
      p.id !== item.provider && p.editionFor && p.kinds.includes(item.kind));
    const candidates = [];
    for (const p of providers) {
      const local = p.editionFor(item);
      if (!local) continue;
      const id = `${p.id}:${local}`;
      if (!(await this.#review([{id}])).length) continue;
      try {
        const result = await this.run(p, parseInput({action: 'detail', id, locale: input.locale}), signal);
        if (result.stale) continue;
        const edition = result.value;
        if (edition.kind === item.kind && edition.playable === true && p.editionFor(edition) === local) {
          candidates.push({id, provider: p.id, providerName: p.name, license: edition.license,
            url: edition.url, playable: true});
        }
      } catch (error) {
        signal?.throwIfAborted();
        if (!['not-found', 'unavailable', 'resource-exhausted', 'permission-denied', 'failed-precondition',
          'deadline-exceeded', 'aborted'].includes(error.code) && error.name !== 'TimeoutError') throw error;
      }
    }
    return candidates;
  }
  async public(raw, signal) {
    const input = parseInput(raw);
    await this.registry.load();
    let result,
      ttl = 180000;
    if (input.action === 'search') {
      const providers = this.registry.all().filter((p) => p.enabled && !p.maintenance &&
        (input.kind === 'all' || p.kinds.includes(input.kind)) &&
        (!input.filters.playable || p.mediaHosts?.length !== 0));
      if (!providers.length) throw failure('unavailable', 'no_providers');
      const replies = await Promise.allSettled(providers.map((p) => this.run(p, input, signal)));
      signal?.throwIfAborted();
      const pages = [],
        unavailable = [];
      let stale = false;
      for (const [i, reply] of replies.entries()) {
        if (reply.status === 'rejected') {
          unavailable.push(providers[i].id);
          continue;
        }
        if (reply.value.stale) {
          stale = true;
          unavailable.push(providers[i].id);
        }
        pages.push(reply.value.value);
        ttl = Math.min(ttl, reply.value.ttl);
      }
      if (!pages.length)
        throw failure(
          replies.every((r) => r.reason?.code === 'resource-exhausted') ? 'resource-exhausted' : 'unavailable',
          'providers_unavailable'
        );
      const candidates = await this.#review(pages.flatMap((page) => page.items));
      const {items, more} = aggregate([{items: candidates, more: pages.some((page) => page.more)}], input);
      if (this.observe) await require('../../progression-activity.cjs').observeCinemaPage(this.db, items);
      result = {items, more, unavailable, stale};
      if (unavailable.length) ttl = 0;
    } else {
      const p = this.registry.get(input.provider);
      const id = raw.id;
      if (!(await this.#review([{id}])).length) throw failure('not-found', 'unavailable_item');
      const response = await this.run(p, input, signal);
      ttl = input.action === 'resolve' ? 0 : Math.min(ttl, response.ttl);
      result = response.value;
      if (input.action === 'detail') {
        [result] = await this.#review([result]);
        if (!result) throw failure('not-found', 'unavailable_item');
        if (result.playable === false && (result.kind === 'movie' || result.kind === 'series')) {
          const editions = await this.#editions(result, input, signal);
          if (editions.length) {
            result = {...result, providers: editions};
            ttl = 0;
          }
        }
        await this.#observe([result]);
      } else if (input.action === 'resolve' || result.items?.length) {
        const detailInput = parseInput({action: 'detail', id, locale: input.locale});
        const detail = await this.run(p, detailInput, signal).catch(() => null);
        if (detail)
          await this.#observe([{...detail.value, units: input.action === 'resolve' ? [result] : result.items}]);
      }
    }
    if (Buffer.byteLength(JSON.stringify(result)) > maxResultSize)
      throw failure('out-of-range', 'result_too_large');
    return {result, ttlSeconds: Math.floor(ttl / 1000)};
  }
  async probe(p, signal) {
    if (!p.enabled || p.maintenance || !p.health) return;
    const ctx = this.http.context(
      p,
      {locale: 'id', kind: p.kinds[0], query: '', page: 1, filters: {}, sort: 'popular', refresh: true},
      signal
    );
    return this.health.run(p, () => p.health(ctx), {probe: true});
  }
  async synchronize(p, signal) {
    const id = p.id;
    const started = this.now();
    let count = 0,
      status = 'online';
    try {
      const state = await this.db.doc(`nova_sync_state/${id}`).get();
      const cursor = state.get('cursor') ?? 0;
      const kind = p.kinds[cursor % p.kinds.length];
      const round = Math.floor(cursor / p.kinds.length);
      const input = parseInput({
        action: 'search',
        locale: 'id',
        kind,
        sort: round % 4 === 3 ? 'trending' : 'latest',
      });
      const result = await this.run(p, input, signal, true);
      if (result.stale) throw failure('unavailable', 'stale_provider');
      const items = await this.#review(result.value.items);
      const checksum = digest(JSON.stringify(items));
      const scope = `${kind}_${input.sort}`;
      const checksums = state.get('checksums') ?? {};
      if (checksums[scope] !== checksum) {
        await this.#observe(items);
        count = items.length;
      }
      await this.verifyRequests(this, items, signal);
      const nextSync = this.now() + p.intervalMinutes * 60000;
      await state.ref.set({
        cursor: cursor + 1,
        checksums: {...checksums, [scope]: checksum},
        nextSync,
        lastSync: this.now(),
      });
      Object.assign(this.health.stats(id), {lastSync: this.now(), nextSync});
      return {count};
    } catch (error) {
      status = 'degraded';
      throw error;
    } finally {
      const at = this.now();
      await this.log.add({
        provider: id,
        at,
        status,
        count,
        latencyMs: at - started,
        error: this.health.stats(id).error,
        expiresAt: at + 7 * 86400000,
      });
    }
  }
  async manage({provider, action, ...data}, uid) {
    await this.registry.load();
    if (action === 'admin.providers') {
      const logs = await this.log.orderBy('at', 'desc').limit(40).get();
      const providers = this.registry.list();
      const states = await this.db.getAll(...providers.map((p) => this.db.doc(`nova_sync_state/${p.id}`)));
      for (const [i, state] of states.entries())
        if (state.exists)
          Object.assign(providers[i], {lastSync: state.get('lastSync'), nextSync: state.get('nextSync')});
      return {providers, logs: logs.docs.map((d) => d.data()), canManage: true};
    }
    if (action === 'admin.configure') {
      const result = await this.registry.configure(uid, {provider, ...data});
      await this.clear(provider);
      return result;
    }
    if (action === 'admin.clear') {
      await this.clear(provider);
      return {cleared: true};
    }
    const p = this.registry.get(provider);
    if (!p.enabled || p.scheduled === false) throw failure('failed-precondition', 'sync_unavailable');
    return this.synchronize(p, AbortSignal.timeout(18000));
  }
}
module.exports = {ContentEngine};
