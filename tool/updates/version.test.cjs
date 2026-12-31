'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFile } = require('node:child_process');
const { promisify } = require('node:util');
const { describeVersion, reserveVersion } = require('./version.cjs');

function environment(t) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'nova-version-'));
  t.after(() => fs.rmSync(root, { recursive: true, force: true }));
  return { NOVA_VERSION_STATE: path.join(root, 'ci', 'last') };
}

test('UTC reservations distinguish display, platform and release identifiers', t => {
  const env = environment(t);
  const first = reserveVersion(env, new Date('2026-12-30T00:05:00+07:00'));
  assert.deepEqual(first, {
    displayVersion: '5.0.261229.01', semanticVersion: '5.0.26122901', build: '2026122901',
    androidCode: 261229010, iosBuild: '2612.29.1', releaseId: 26122901,
  });
  const second = reserveVersion(env, new Date('2026-12-29T23:59:59Z'));
  assert.equal(second.displayVersion, '5.0.261229.02');
  assert.ok(second.androidCode > first.androidCode + 4);
  assert.equal(reserveVersion(env, new Date('2026-12-30')).displayVersion, '5.0.261230.01');
  const next = reserveVersion(env, new Date('2027-01-01'));
  assert.equal(next.displayVersion, '5.0.270101.01');
  assert.equal(next.iosBuild, '2701.1.1');
});

test('stable app reservations honor the planned release day without reusing a build or freezing later dates', t => {
  const env = {...environment(t), NOVA_RELEASE_CHANNEL: 'stable'};
  const eve = new Date('2026-12-31T23:00:00Z');
  assert.equal(reserveVersion({...env, NOVA_RELEASE_CHANNEL: 'beta'}, eve).displayVersion, '5.0.261231.01');
  const first = reserveVersion(env, eve);
  assert.equal(first.displayVersion, '5.0.270101.01');
  assert.equal(first.androidCode, 270101010);
  assert.equal(reserveVersion(env, new Date('2027-01-01')).displayVersion, '5.0.270101.02');
  assert.equal(reserveVersion({...env, NOVA_VERSION_FLOOR: '27010104'}, eve).displayVersion, '5.0.270101.05');
  assert.equal(reserveVersion(env, new Date('2027-01-02')).displayVersion, '5.0.270102.01');
});

test('CI honors both persisted and external floors; one reservation serves all artifacts', t => {
  const env = environment(t);
  const now = new Date('2026-12-29');
  const first = reserveVersion({ ...env, NOVA_VERSION_FLOOR: '26122908' }, now);
  assert.equal(first.releaseId, 26122909);
  const explicit = { ...env, NOVA_DISPLAY_VERSION: first.displayVersion };
  assert.deepEqual(reserveVersion(explicit, new Date('2026-12-30')), first);
  assert.equal(reserveVersion({ ...env, NOVA_VERSION_FLOOR: '26122903' }, now).releaseId, 26122910);
  assert.throws(() => reserveVersion({ ...env, NOVA_DISPLAY_VERSION: '4.0.261229.02' }), /pubspec/);
});

test('backwards clocks, exhausted days and corrupt state cannot overwrite the high-water mark', t => {
  const env = environment(t);
  const now = new Date('2026-12-29');
  reserveVersion({ ...env, NOVA_VERSION_FLOOR: '26122998' }, now);
  assert.throws(() => reserveVersion(env, new Date('2026-12-28')), /clock/);
  assert.throws(() => reserveVersion(env, now), /99/);
  assert.equal(fs.readFileSync(env.NOVA_VERSION_STATE, 'utf8').trim(), '26122999');
  assert.equal(reserveVersion(env, new Date('2026-12-30')).releaseId, 26123001);
  fs.writeFileSync(env.NOVA_VERSION_STATE, '261231');
  assert.throws(() => reserveVersion(env, now), /release ID/);
  assert.equal(fs.readFileSync(env.NOVA_VERSION_STATE, 'utf8'), '261231');
});

test('reject impossible calendar dates and noncanonical sequences', () => {
  assert.equal(describeVersion('5.0.280229.09').iosBuild, '2802.29.9');
  for (const value of ['260229.01', '261332.01', '261229.00', '261229.1', '261229.100']) {
    assert.throws(() => describeVersion(`5.0.${value}`), /Invalid/);
  }
});

test('independent build processes cannot reserve the same version', async t => {
  const env = environment(t);
  const script = require.resolve('./version.cjs');
  const reserve = `console.log(require(process.argv[1]).reserveVersion(process.env, new Date('2026-12-29')).releaseId)`;
  const run = promisify(execFile);
  const builds = await Promise.all(Array.from({ length: 8 }, () => run(process.execPath, ['-e', reserve, script], { env })));
  assert.deepEqual(builds.map(({ stdout }) => Number(stdout)).sort(),
    [26122901, 26122902, 26122903, 26122904, 26122905, 26122906, 26122907, 26122908]);
});
