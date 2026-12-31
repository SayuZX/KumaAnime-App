'use strict';

const {statfs} = require('node:fs/promises');
const {fail, integer, map} = require('../nova-access-common.cjs');

const MiB = 1024 * 1024;
const day = 86400;

function configuration(env) {
  function number(key, fallback, min = 1, max = Number.MAX_SAFE_INTEGER) {
    const value = Number(env[`NOVA_MEDIA_${key}`] ?? fallback);
    if (!integer(value, min, max)) throw new Error(`invalid_media_${key.toLowerCase()}`);
    return value;
  }
  let iceServers;
  try { iceServers = JSON.parse(env.NOVA_MEDIA_ICE_SERVERS ?? '[]'); }
  catch { throw new Error('invalid_media_ice_servers'); }
  if (!Array.isArray(iceServers) || iceServers.length > 8 || !iceServers.every(server => {
    if (!map(server)) return false;
    const urls = Array.isArray(server.urls) ? server.urls : [server.urls];
    return urls.length > 0 && urls.length <= 8 && urls.every(url => typeof url === 'string' && /^(stuns?|turns?):[^\s]+$/.test(url));
  })) throw new Error('invalid_media_ice_servers');
  const maxParallel = number('MAX_PARALLEL', 2, 1, 16);
  const chunkSize = number('CHUNK_SIZE', 256 * 1024, 16384, 4 * MiB);
  const maxBytes = number('MAX_BYTES', 256 * MiB, 1, 4 * 1024 * MiB);
  const ttlSeconds = number('TTL_SECONDS', 30 * day);
  const peerBytes = Math.min(maxBytes, number('PEER_BYTES', 32 * MiB, 0));
  return {
    root: env.NOVA_MEDIA_DIR,
    public: {maxBytes, chunkSize, maxParallel, ttlSeconds, peerBytes, iceServers, viewOnce: true, mediaForward: true},
    userParallel: number('USER_PARALLEL', 2, 1, 16),
    quota: number('QUOTA_BYTES', 4096 * MiB), userQuota: number('USER_BYTES', 512 * MiB),
    reserve: number('RESERVE_BYTES', 8192 * MiB, 0),
    idle: number('IDLE_SECONDS', day) * 1000, ticket: number('TICKET_SECONDS', 120, 1, 600) * 1000,
    clean: number('CLEAN_SECONDS', 60, 1, day) * 1000,
    bandwidth: number('BANDWIDTH', 16 * MiB), userBandwidth: number('USER_BANDWIDTH', 8 * MiB),
  };
}

async function capacity(path) {
  const disk = await statfs(path);
  return {capacityBytes: disk.blocks * disk.bsize, freeBytes: disk.bavail * disk.bsize};
}

function busy(reason) { fail('resource-exhausted', reason); }

// Limit simultaneous binary requests separately from reservations. An offline
// outbox must not monopolize either I/O slot while waiting for a retry.
function admission(config) {
  const users = new Map();
  const global = {at: 0, active: 0, budget: 0};
  const counters = {uploadedBytes: 0, downloadedBytes: 0, startedAt: Date.now()};
  function refill(bucket, rate, now) {
    const burst = Math.max(rate, config.public.chunkSize + 40);
    bucket.budget = Math.min(burst, bucket.budget + Math.max(0, now - bucket.at) * rate / 1000);
    bucket.at = now;
  }
  function acquire(uid, bytes) {
    const now = Date.now();
    let user = users.get(uid);
    if (!user) {
      user = {active: 0, at: 0, budget: 0};
      users.set(uid, user);
    }
    if (global.active >= config.public.maxParallel || user.active >= config.userParallel) busy('media_busy');
    refill(global, config.bandwidth, now);
    refill(user, config.userBandwidth, now);
    if (bytes > user.budget || bytes > global.budget) busy('media_bandwidth');
    user.budget -= bytes;
    global.budget -= bytes;
    global.active++;
    user.active++;
    return () => { global.active--; user.active--; };
  }
  function sweep() {
    const before = Date.now() - Math.max(60000, 1000 * (config.public.chunkSize + 40) / config.userBandwidth);
    for (const [uid, user] of users) if (!user.active && user.at < before) users.delete(uid);
  }
  return {acquire, sweep, counters, metrics: () => ({...counters, active: global.active})};
}

module.exports = {configuration, capacity, admission, busy};
