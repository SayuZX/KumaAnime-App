'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {interval, checkCapacity} = require('./monitor.cjs');
const {credentials, limits, mediaConfigs} = require('./runtime.cjs');

const ceilings = limits(3, 2, 1);

test('link rate is per direction, based on elapsed time and counter deltas; resets invalidate the sample', () => {
  const a = {time: 500, total: 750, idle: 300, tx: 1000, rx: 100, drops: 10};
  const b = {time: 2500, total: 950, idle: 450, tx: 7501000, rx: 1000100, drops: 11};
  assert.deepEqual(interval(a, b), {cpuPct: 25, txMbps: 30, rxMbps: 4, drops: 1});
  assert.throws(() => interval(a, {...b, tx: 0}), /reset/);
});

test('a stalled room, overload, competing calls or credential-only idle session cannot qualify capacity', () => {
  const nominal = {sizes: [3, 3], otherRooms: 0, cpuPct: 50, availableMiB: 300, swapUsedPct: 3, txMbps: 50, rxMbps: 25, drops: 0};
  const trial = {mode: 'trial', budgetMbps: 100, elapsedSeconds: 61, ceilings, samples: Array(60).fill(nominal)};
  for (const problem of [{sizes: [2, 4]}, {sizes: [3]}, {otherRooms: 1}, {cpuPct: 76}, {rxMbps: 72}, {txMbps: 71},
    {txMbps: 0}, {drops: 1}, {swapUsedPct: 51}, {availableMiB: 250}]) {
    assert.throws(() => checkCapacity({...trial, samples: trial.samples.with(40, {...nominal, ...problem})}, ceilings));
  }
  assert.throws(() => checkCapacity(trial, limits(3, 2, 2)), /ceilings/);
  assert.throws(() => checkCapacity({...trial, mode: 'baseline'}, ceilings), /trial/);
  assert.throws(() => checkCapacity({...trial, elapsedSeconds: 5}, ceilings), /60s/);
  assert.throws(() => limits(12, 256, 4), /ports/);
});

test('NAT deployment keeps local ICE for TURN, isolates secrets and reuses credentials on reconfiguration', () => {
  const keys = credentials();
  const site = {local: '10.0.0.5', external: '203.0.113.1'};
  const config = mediaConfigs(site, ceilings, keys);
  const next = mediaConfigs(site, limits(4, 2, 1), credentials(keys));
  assert.equal(config['janus/janus.jcfg'], next['janus/janus.jcfg']);
  assert.match(config['janus/janus.jcfg'], /keep_private_host = true/);
  assert.match(config['turn/turnserver.conf'], /external-ip=203\.0\.113\.1\/10\.0\.0\.5/);
  assert.match(config['turn/turnserver.conf'], /allowed-peer-ip=10\.0\.0\.5\n/);
  assert.ok(!config['turn/turnserver.conf'].includes(keys.NOVA_JANUS_SECRET));
  assert.ok(!config['janus/janus.jcfg'].includes(keys.NOVA_TURN_SECRET));
  assert.equal(Object.keys(config).filter(f => config[f].includes(keys.NOVA_JANUS_ADMIN_KEY)).length, 2);
  assert.throws(() => credentials({...keys, NOVA_TURN_SECRET: keys.NOVA_JANUS_SECRET}), /independent/);
  assert.throws(() => credentials({...keys, NOVA_JANUS_SECRET: undefined}), /recover/);
});
