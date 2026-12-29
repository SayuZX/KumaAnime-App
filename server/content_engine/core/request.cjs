'use strict';

const {setTimeout: delay} = require('node:timers/promises');
const {createHash} = require('node:crypto');
const {performance} = require('node:perf_hooks');
const client = 'NovaContent/1.0 (https://github.com/SayuZX/KumaAnime-App)';
const maxBytes = 8 * 1024 * 1024;
const cacheBudget = 16 * 1024 * 1024;
const failure = (code, reason) => Object.assign(new Error(reason), {code});
const digest = (value) => createHash('sha256').update(value).digest('hex');

// A cancelled subscriber must not terminate a request another search still uses.
class SharedRequests {
  #inFlight = new Map();
  run(key, signal, work) {
    if (signal?.aborted) return Promise.reject(signal.reason);
    let entry = this.#inFlight.get(key);
    if (!entry) {
      const controller = new AbortController();
      entry = {controller, users: 0};
      entry.promise = Promise.resolve()
        .then(() => work(controller.signal))
        .finally(() => {
          if (this.#inFlight.get(key) === entry) this.#inFlight.delete(key);
        });
      this.#inFlight.set(key, entry);
    }
    entry.users++;
    return new Promise((resolve, reject) => {
      let done = false;
      const finish = (complete, value) => {
        if (done) return;
        done = true;
        signal?.removeEventListener('abort', cancel);
        if (!--entry.users && signal?.aborted) {
          if (this.#inFlight.get(key) === entry) this.#inFlight.delete(key);
          entry.controller.abort();
        }
        complete(value);
      };
      const cancel = () => finish(reject, signal.reason);
      signal?.addEventListener('abort', cancel, {once: true});
      entry.promise.then(
        (value) => finish(resolve, value),
        (error) => finish(reject, error)
      );
    });
  }
}

class RequestQueue {
  #running = 0;
  #waiting = [];
  constructor(limit = 4) {
    this.limit = limit;
  }
  async run(signal, work) {
    signal.throwIfAborted();
    if (this.#running >= this.limit) {
      if (this.#waiting.length >= 48) throw failure('resource-exhausted', 'queue_full');
      await new Promise((resolve, reject) => {
        const take = () => {
          signal.removeEventListener('abort', cancel);
          resolve();
        };
        const cancel = () => {
          const index = this.#waiting.indexOf(take);
          if (index >= 0) this.#waiting.splice(index, 1);
          reject(signal.reason);
        };
        this.#waiting.push(take);
        signal.addEventListener('abort', cancel, {once: true});
      });
    } else this.#running++;
    try {
      signal.throwIfAborted();
      return await work();
    } finally {
      const take = this.#waiting.shift();
      if (take) take();
      else this.#running--;
    }
  }
}

class RequestManager {
  #queue = new RequestQueue();
  #shared = new SharedRequests();
  #responses = new Map();
  #epochs = new Map();
  #used = 0;
  #slots = new Map();
  constructor({request = fetch, now = Date.now, wait = delay} = {}) {
    this.request = request;
    this.now = now;
    this.wait = wait;
  }
  clear(id) {
    this.#epochs.set(id, (this.#epochs.get(id) ?? 0) + 1);
    for (const [key, entry] of this.#responses)
      if (entry.owner === id) {
        this.#responses.delete(key);
        this.#used -= entry.bytes;
      }
  }
  async get(provider, raw, options, signal, {refresh = false, json = false} = {}) {
    signal?.throwIfAborted();
    const url = new URL(raw);
    if (
      url.protocol !== 'https:' ||
      url.username ||
      url.password ||
      url.port ||
      !provider.hosts.includes(url.hostname)
    )
      throw failure('invalid-argument', 'unapproved_origin');
    const method = (options?.method ?? 'GET').toUpperCase();
    if (!['GET', 'POST', 'HEAD'].includes(method)) throw failure('invalid-argument', 'invalid_method');
    const headers = new Headers(options?.headers);
    if (!headers.has('user-agent')) headers.set('user-agent', client);
    if (!headers.has('accept'))
      headers.set('accept', json ? 'application/json' : 'text/html, text/plain, application/xml');
    const epoch = this.#epochs.get(provider.id) ?? 0;
    const key = digest(
      JSON.stringify([
        provider.id,
        provider.version,
        epoch,
        json,
        method,
        url.href,
        options?.body ?? '',
        Array.from(headers),
      ])
    );
    const cached = this.#responses.get(key);
    if (cached && !refresh && cached.expires > this.now()) return cached.value;
    return this.#shared.run(key, signal, async (shared) => {
      if (cached?.etag) headers.set('if-none-match', cached.etag);
      else if (cached?.modified) headers.set('if-modified-since', cached.modified);
      const spacing = Math.max(100, provider.minIntervalMs ?? 1000);
      const slot = this.#slots.get(url.hostname) ?? {next: 0, cooldown: 0};
      this.#slots.set(url.hostname, slot);
      for (let attempt = 0; ; attempt++) {
        shared.throwIfAborted();
        const start = Math.max(this.now(), slot.next, slot.cooldown);
        if (start - this.now() > 12000) throw failure('resource-exhausted', 'rate_limited');
        slot.next = start + spacing;
        if (start > this.now()) await this.wait(start - this.now(), undefined, {signal: shared});
        try {
          const result = await this.#queue.run(shared, async () => {
            if (slot.cooldown > this.now()) throw failure('resource-exhausted', 'rate_limited');
            const cutoff = AbortSignal.any([shared, AbortSignal.timeout(provider.timeoutMs ?? 8500)]);
            const response = await this.request(url, {
              headers,
              method,
              body: options?.body,
              redirect: 'error',
              signal: cutoff,
            });
            if (cached && response.status === 304) return {...cached};
            if (!response.ok) {
              await response.body?.cancel();
              if (response.status === 429 || response.status === 503) {
                const retry = response.headers.get('retry-after') ?? '';
                const milliseconds = /^\d+$/.test(retry) ? Number(retry) * 1000 : Date.parse(retry) - this.now();
                slot.cooldown =
                  this.now() + Math.max(3000, spacing, Number.isFinite(milliseconds) ? milliseconds : 0);
                throw failure('resource-exhausted', 'rate_limited');
              }
              if (response.status === 404) throw failure('not-found', 'not_found');
              if (response.status === 451) throw failure('failed-precondition', 'region_unavailable');
              if (response.status === 401 || response.status === 403)
                throw failure('permission-denied', 'source_denied');
              throw failure(response.status >= 500 ? 'unavailable' : 'failed-precondition', 'upstream_rejected');
            }
            if (Number(response.headers.get('content-length')) > maxBytes) {
              await response.body?.cancel();
              throw failure('out-of-range', 'oversized');
            }
            const chunks = [];
            let bytes = 0;
            if (response.body)
              for await (const chunk of response.body) {
                bytes += chunk.byteLength;
                if (bytes > maxBytes) throw failure('out-of-range', 'oversized');
                chunks.push(chunk);
              }
            const text = Buffer.concat(chunks, bytes).toString('utf8');
            let value = text;
            if (json) {
              try {
                value = JSON.parse(text);
              } catch {
                throw failure('failed-precondition', 'malformed_metadata');
              }
            }
            // Charge a conservative object overhead for parsed metadata, not just UTF-8 bytes.
            return {
              value,
              bytes: Math.max(text.length * 2, bytes * (json ? 4 : 1)),
              owner: provider.id,
              etag: response.headers.get('etag'),
              modified: response.headers.get('last-modified'),
              noStore: /no-store|private/i.test(response.headers.get('cache-control') ?? ''),
            };
          });
          if ((this.#epochs.get(provider.id) ?? 0) !== epoch)
            throw failure('aborted', 'provider_changed');
          if (this.#responses.delete(key)) this.#used -= cached.bytes;
          if (!result.noStore && result.bytes <= cacheBudget / 2) {
            result.expires = this.now() + provider.ttlMs;
            this.#responses.set(key, result);
            this.#used += result.bytes;
            while (this.#used > cacheBudget || this.#responses.size > 512) {
              const [first, row] = this.#responses.entries().next().value;
              this.#responses.delete(first);
              this.#used -= row.bytes;
            }
          }
          return result.value;
        } catch (error) {
          if (shared.aborted) throw shared.reason;
          if (error.name === 'TimeoutError') throw failure('deadline-exceeded', 'upstream_timeout');
          if (error.code && !['unavailable', 'resource-exhausted'].includes(error.code)) throw error;
          if (attempt >= 2 || (method === 'POST' && !provider.readOnlyPost))
            throw error.code ? error : failure('unavailable', 'upstream_io');
          await this.wait(300 * 2 ** attempt, undefined, {signal: shared});
        }
      }
    });
  }
  context(provider, input, signal) {
    const read = (url, options, json) => this.get(provider, url, options, signal, {refresh: input.refresh, json});
    return {
      ...input,
      signal,
      json: (url, options) => read(url, options, true),
      text: (url, options) => read(url, options, false),
    };
  }
}

class HealthMonitor {
  #byId = new Map();
  constructor(now = Date.now) {
    this.now = now;
  }
  stats(id) {
    if (!this.#byId.has(id))
      this.#byId.set(id, {
        status: 'offline',
        failures: 0,
        successes: 0,
        consecutive: 0,
        latencyMs: 0,
        until: 0,
        error: '',
      });
    return this.#byId.get(id);
  }
  async run(provider, task, {probe = false} = {}) {
    const state = this.stats(provider.id);
    if (!provider.enabled) throw failure('failed-precondition', 'disabled');
    if (!probe && state.until > this.now()) throw failure('unavailable', 'circuit_open');
    const start = performance.now();
    try {
      const result = await task();
      if (result === false) throw failure('unavailable', 'probe_failed');
      state.status = 'online';
      state.consecutive = state.until = 0;
      state.error = '';
      state.successes++;
      return result;
    } catch (error) {
      if (
        error.name === 'AbortError' ||
        error.code === 'aborted' ||
        error.code === 'not-found' ||
        (error.code === 'permission-denied' && error.message !== 'source_denied')
      )
        throw error;
      state.failures++;
      state.consecutive++;
      const throttled = error.code === 'resource-exhausted';
      state.status = throttled ? 'rateLimited' : state.consecutive >= 3 ? 'offline' : 'degraded';
      state.error = throttled
        ? 'rate_limited'
        : error.name === 'TimeoutError'
          ? 'timeout'
          : error.code === 'failed-precondition'
            ? 'invalid_response'
            : 'source_unavailable';
      if (throttled || state.consecutive >= 3)
        state.until = this.now() + Math.min(300000, 10000 * 2 ** Math.min(5, state.consecutive - 1));
      console.warn(
        JSON.stringify({category: 'provider', id: provider.id, error: state.error, failures: state.consecutive})
      );
      throw error;
    } finally {
      state.latencyMs = Math.round(performance.now() - start);
    }
  }
}
module.exports = {RequestManager, RequestQueue, SharedRequests, HealthMonitor, digest, failure};
