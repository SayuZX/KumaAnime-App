'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { performance } = require('node:perf_hooks');

function packageVersion() {
  const spec = fs.readFileSync(path.join(__dirname, '../../pubspec.yaml'), 'utf8');
  const version = /^version:\s*(\d+\.\d+)\.(\d+)\b/m.exec(spec);
  if (!version) throw new Error('Expected a numeric version in pubspec.yaml');
  return {series: version[1], patch: version[2]};
}

function releaseSeries() {
  return packageVersion().series;
}

function validateId(id) {
  if (!/^\d{8}$/.test(id) || id.endsWith('00')) throw new Error(`Invalid YYMMDDSS release ID: ${id}`);
  const date = `20${id.slice(0, 2)}-${id.slice(2, 4)}-${id.slice(4, 6)}`;
  const instant = new Date(`${date}T00:00:00Z`);
  if (Number.isNaN(instant.getTime()) || !instant.toISOString().startsWith(date)) {
    throw new Error(`Invalid release date: ${date}`);
  }
  return Number(id);
}

function describeVersion(displayVersion) {
  const parts = /^((?:0|[1-9]\d*)\.(?:0|[1-9]\d*))\.(\d{6})\.(\d{2})$/.exec(displayVersion);
  if (!parts) throw new Error(`Invalid display version: ${displayVersion}`);
  const [, series, day, sequence] = parts;
  const releaseId = validateId(day + sequence);
  return {
    displayVersion,
    semanticVersion: `${series}.${releaseId}`,
    build: `20${day}${sequence}`,
    androidCode: releaseId * 10,
    iosBuild: [day.slice(0, 4), day.slice(4), sequence].map(Number).join('.'),
    releaseId,
  };
}

function lockState(lock) {
  const deadline = performance.now() + 5000;
  const wait = new Int32Array(new SharedArrayBuffer(4));
  while (true) {
    try {
      return fs.openSync(lock, 'wx', 0o600);
    } catch (error) {
      if (error.code !== 'EEXIST') throw error;
      if (performance.now() >= deadline) {
        throw new Error(`Version state locked: ${lock}. Check for an interrupted build before removing the lock.`);
      }
      Atomics.wait(wait, 0, 0, 25);
    }
  }
}

function readState(state) {
  try {
    return validateId(fs.readFileSync(state, 'utf8').trim());
  } catch (error) {
    if (error.code === 'ENOENT') return 0;
    throw error;
  }
}

function reserveVersion(env = process.env, now = new Date()) {
  const {series, patch} = packageVersion();
  if (env.NOVA_DISPLAY_VERSION) {
    const version = describeVersion(env.NOVA_DISPLAY_VERSION);
    if (!version.displayVersion.startsWith(`${series}.`)) throw new Error('Version does not match pubspec.yaml');
    return version;
  }

  const day = now.toISOString().slice(0, 10).replaceAll('-', '');
  if (!/^20\d{6}$/.test(day)) throw new Error(`Unsupported UTC date: ${day}`);
  // Stable app builds may be prepared before launch day. Never pin a build
  // sequence or push unrelated World and prerelease builds to a future date.
  const planned = env.NOVA_RELEASE_CHANNEL === 'stable' && patch.length === 8
    ? validateId(patch) : 0;
  const base = Math.max(Number(day.slice(2)) * 100, planned - planned % 100);
  const floor = env.NOVA_VERSION_FLOOR || '0';
  const minimum = floor === '0' ? 0 : validateId(floor);
  const state = env.NOVA_VERSION_STATE || path.join(os.homedir(), '.config', 'nova', 'build-version');
  fs.mkdirSync(path.dirname(state), { recursive: true });
  const lock = `${state}.lock`;
  const fd = lockState(lock);
  try {
    let version;
    try {
      const previous = Math.max(minimum, readState(state));
      if (previous >= base + 100) throw new Error('UTC clock is behind the last reserved release');
      const sequence = Math.max(0, previous - base, planned - base - 1) + 1;
      if (sequence > 99) throw new Error('All 99 release numbers for this UTC day are reserved');
      const releaseDay = String(base / 100).padStart(6, '0');
      version = describeVersion(`${series}.${releaseDay}.${String(sequence).padStart(2, '0')}`);
      fs.writeFileSync(fd, `${String(version.releaseId).padStart(8, '0')}\n`);
      fs.fsyncSync(fd);
    } finally {
      fs.closeSync(fd);
    }
    // Replacing the high-water mark and releasing its lock must be one operation.
    fs.renameSync(lock, state);
    return version;
  } catch (error) {
    fs.unlinkSync(lock);
    throw error;
  }
}

module.exports = { describeVersion, releaseSeries, reserveVersion };

if (require.main === module) {
  try {
    console.log(JSON.stringify(reserveVersion()));
  } catch (error) {
    console.error(`Nova version: ${error.message}`);
    process.exitCode = 1;
  }
}
