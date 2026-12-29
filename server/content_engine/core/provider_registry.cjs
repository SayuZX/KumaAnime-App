'use strict';

const {integer, valid, only, exact, map} = require('../../nova-access-common.cjs');
const {kinds, safeUrl} = require('./catalog.cjs');
const {failure} = require('./request.cjs');
const minute = 60000;
const policies = {
  anime: [20, 60],
  donghua: [30, 60],
  series: [60, 60],
  movie: [120, 120],
  manga: [30, 60],
  comic: [30, 60],
};
const fields = ['priority', 'enabled', 'intervalMinutes', 'ttlMinutes'];
function validSettings(value, provider) {
  return exact(value, [...fields, 'version']) &&
    integer(value.version, 1, Number.MAX_SAFE_INTEGER) &&
    typeof value.enabled === 'boolean' &&
    integer(value.priority, 0, 100) &&
    integer(value.intervalMinutes, provider.minIntervalMinutes, 1440) &&
    integer(value.ttlMinutes, provider.minTtlMinutes, 1440);
}

class ProviderRegistry {
  #providers = new Map();
  constructor(db, adapters, health, now = Date.now) {
    this.db = db;
    this.health = health;
    this.now = now;
    this.ref = db.doc('app_config/nova_content');
    for (const adapter of adapters.flat()) {
      if (
        !/^[a-z0-9_-]{1,48}$/.test(adapter.id) ||
        this.#providers.has(adapter.id) ||
        !adapter.name ||
        !adapter.license ||
        !safeUrl(adapter.site) ||
        !adapter.kinds?.length ||
        !adapter.kinds.every((kind) => kinds.has(kind)) ||
        !adapter.hosts?.length ||
        typeof adapter.search !== 'function' ||
        typeof adapter.detail !== 'function'
      ) {
        throw new TypeError(`invalid_provider: ${adapter.id}`);
      }
      const [interval, ttl] = policies[adapter.kinds[0]] ?? [60, 60];
      const minIntervalMinutes = adapter.minIntervalMinutes ?? 15;
      const minTtlMinutes = adapter.minTtlMinutes ?? 5;
      const intervalMinutes = Math.max(minIntervalMinutes, adapter.intervalMinutes ?? interval);
      const ttlMinutes = Math.max(minTtlMinutes, Math.ceil((adapter.ttlMs ?? ttl * minute) / minute));
      this.#providers.set(adapter.id, {
        priority: 50,
        enabled: true,
        ...adapter,
        version: 0,
        minTtlMinutes,
        minIntervalMinutes,
        intervalMinutes,
        ttlMinutes,
        ttlMs: ttlMinutes * minute,
      });
    }
  }
  async load() {
    const data = (await this.ref.get()).get('providers') ?? {};
    if (!map(data)) throw failure('failed-precondition', 'invalid_provider_config');
    for (const [id, current] of this.#providers) {
      if (!Object.hasOwn(data, id)) continue;
      const saved = data[id];
      const version = integer(saved?.version, 1, Number.MAX_SAFE_INTEGER) ? saved.version : 0;
      if (version && version <= current.version) continue;
      if (!validSettings(saved, current)) {
        // Never enable or accelerate a source from a partial remote record.
        this.#providers.set(id, {...current, enabled: false, version: version || current.version});
        continue;
      }
      this.#providers.set(id, {...current, ...saved, ttlMs: saved.ttlMinutes * minute});
    }
  }
  all() {
    return [...this.#providers.values()].sort((a, b) => a.priority - b.priority || a.id.localeCompare(b.id));
  }
  get(id) {
    const provider = this.#providers.get(id);
    if (!provider) throw failure('not-found', 'unknown_provider');
    return provider;
  }
  list() {
    return this.all().map((p) => {
      const {
        id,
        name,
        priority,
        enabled,
        version,
        intervalMinutes,
        ttlMinutes,
        kinds,
        site,
        license,
        minTtlMinutes,
        minIntervalMinutes,
      } = p;
      const info = this.health.stats(id);
      return {
        id,
        name,
        priority,
        enabled,
        version,
        intervalMinutes,
        ttlMinutes,
        kinds,
        site,
        license,
        minTtlMinutes,
        minIntervalMinutes,
        ...info,
        scheduled: p.scheduled !== false,
        lastSync: info.lastSync ?? 0,
        nextSync: info.nextSync ?? 0,
        status: !enabled ? 'disabled' : p.maintenance ? 'maintenance' : info.status,
      };
    });
  }
  async configure(uid, {provider: id, patch, version}) {
    const current = this.get(id);
    valid(
      integer(version, 0, Number.MAX_SAFE_INTEGER - 1) && only(patch, fields) && Object.keys(patch).length
    );
    const update = await this.db.runTransaction(async (tx) => {
      const config = (await tx.get(this.ref)).data() ?? {};
      const settings = config.providers ?? {};
      if (!map(settings)) throw failure('failed-precondition', 'invalid_provider_config');
      const saved = settings[id];
      if ((saved?.version ?? 0) !== version) throw failure('aborted', 'version_conflict');
      const base = validSettings(saved, current) ? saved : current;
      const {enabled, priority, intervalMinutes, ttlMinutes} = {...base, ...patch};
      const value = {enabled, priority, intervalMinutes, ttlMinutes, version: version + 1};
      valid(validSettings(value, current));
      tx.set(this.ref, {...config, providers: {...settings, [id]: value}});
      tx.create(this.db.collection('nova_provider_history').doc(), {uid, provider: id, at: this.now(), ...value});
      return value;
    });
    if (this.get(id).version < update.version)
      this.#providers.set(id, {...current, ...update, ttlMs: update.ttlMinutes * minute});
    return update;
  }
}
module.exports = {ProviderRegistry};
