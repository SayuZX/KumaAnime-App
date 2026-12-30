'use strict';

const {constants} = require('node:fs');
const {createHash} = require('node:crypto');
const {chmod, copyFile, link, mkdir, mkdtemp, readdir, rename, rm, rmdir, writeFile} = require('node:fs/promises');
const {join} = require('node:path');
const {parseArgs, isDeepStrictEqual} = require('node:util');
const {baseUrl, channels, check, compare, moduleKey, publicKey} = require('../../server/updates-manifest.cjs');
const {fileHash, files, readManifest} = require('./verify.cjs');

async function current(dir, channel, key, origin) {
  try {
    return await readManifest(join(dir, 'manifest.json'), channel, key, origin);
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
    return null;
  }
}

function parentDigest(previous) {
  return previous ? createHash('sha256').update(previous.bytes).digest('hex') : null;
}

function checkAdvance(previous, next) {
  const generation = previous?.payload.generation ?? 0;
  check(next.previousGeneration === generation && next.previousDigest === parentDigest(previous) &&
    next.generation > generation, 'Stale release; rebase on the current manifest');
  const updates = new Map(next.modules.map(entry => [moduleKey(entry), entry]));
  for (const old of previous?.payload.modules ?? []) {
    const entry = updates.get(moduleKey(old));
    check(entry, 'Cannot remove a published module');
    if (isDeepStrictEqual(entry, old)) continue;
    check(compare(entry.version, old.version) > 0, `Version downgrade or reuse: ${moduleKey(old)}`);
    if (old.id === 'core') {
      const floorChange = compare(entry.minimumSupportedVersion, old.minimumSupportedVersion);
      check(floorChange >= 0, 'Cannot lower support floor');
      if (floorChange > 0) check(entry.mandatoryReason?.trim(), 'Raising the support floor requires an explicit reason');
      if (old.platform === 'android') check(Number(entry.buildNumber) > Number(old.buildNumber), 'Android build downgrade');
    }
  }
}

async function installObject(source, target, temp, file) {
  const {sha256, size, url} = file;
  const patch = url.endsWith('.patch') && file;
  const destination = join(target, 'objects', sha256);
  try {
    check((await fileHash(destination, size, patch)).sha256 === sha256, `Corrupt immutable object: ${sha256}`);
    return;
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
  }
  const staging = join(temp, sha256);
  await copyFile(join(source, 'objects', sha256), staging, constants.COPYFILE_EXCL);
  check((await fileHash(staging, size, patch)).sha256 === sha256, `Corrupt incoming object: ${sha256}`);
  await chmod(staging, 0o444);
  await link(staging, destination);
}

async function promote({root, stage, channel, key, origin}) {
  check(channels.has(channel), 'Invalid channel');
  const source = join(stage, channel), dir = join(root, channel);
  const incoming = await readManifest(join(source, 'manifest.json'), channel, key, origin);
  const {payload, bytes} = incoming;
  const snapshots = join(dir, 'releases');
  await mkdir(snapshots, {recursive: true, mode: 0o755});
  await mkdir(join(dir, 'objects'), {recursive: true, mode: 0o755});
  const lock = join(dir, '.promoting');
  await mkdir(lock, {mode: 0o700});
  try {
    const previous = await current(dir, channel, key, origin);
    checkAdvance(previous, payload);
    const last = (await readdir(snapshots)).reduce((max, file) => Math.max(max, Number.parseInt(file, 10) || 0), 0);
    check((previous?.payload.generation ?? 0) >= last, 'Manifest missing or rolled back');
    if (previous && previous.payload.generation === last) {
      const snapshot = await readManifest(join(snapshots, `${last}.json`), channel, key, origin);
      check(previous.bytes.equals(snapshot.bytes), 'Conflicting snapshot');
    }
    const temp = await mkdtemp(join(dir, '.release-'));
    try {
      for (const object of files(payload)) await installObject(source, dir, temp, object);
      const next = join(temp, 'manifest.json');
      await writeFile(next, bytes, {mode: 0o444, flush: true});
      const live = join(dir, 'manifest.json');
      // Recover a missing snapshot after interruption between the atomic swap and hard link.
      if (previous && previous.payload.generation > last) await link(live, join(snapshots, `${previous.payload.generation}.json`));
      await rename(next, live);
      await link(live, join(snapshots, `${payload.generation}.json`));
      return {channel, generation: payload.generation, manifest: live};
    } finally {
      await rm(temp, {recursive: true, force: true});
    }
  } finally {
    await rmdir(lock);
  }
}

async function main() {
  const {values} = parseArgs({options: {
    root: {type: 'string', default: '/var/lib/nova/updates'}, stage: {type: 'string'},
    channel: {type: 'string'}, 'base-url': {type: 'string', default: process.env.NOVA_API_BASE_URL},
  }});
  console.log(JSON.stringify(await promote({...values, origin: baseUrl(values['base-url']), key: publicKey()})));
}

module.exports = {checkAdvance, current, parentDigest, promote};
if (require.main === module) main().catch(error => { console.error(error.message); process.exitCode = 1; });
