'use strict';

const {execFileSync, spawnSync} = require('node:child_process');
const {copyFile, open, rm, stat} = require('node:fs/promises');
const {check} = require('../../server/updates-manifest.cjs');
const {fileHash} = require('../../tool/updates/verify.cjs');

function run(command, args, benchmark) {
  const mac = process.platform === 'darwin';
  const timer = mac ? ['-l'] : ['-f', 'rssKiB=%M'];
  const start = performance.now();
  const result = spawnSync(benchmark ? '/usr/bin/time' : command, benchmark ? [...timer, command, ...args] : args,
    {encoding: 'utf8', env: {PATH: process.env.PATH, LC_ALL: 'C'}});
  const elapsedMs = performance.now() - start;
  if (result.error) throw result.error;
  check(result.status === 0, `${command} failed: ${result.stderr || result.stdout}`);
  if (!benchmark) return;
  const peakRssBytes = mac ? Number(/(\d+)\s+maximum resident set size/.exec(result.stderr)?.[1]) :
    1024 * Number(/rssKiB=(\d+)/.exec(result.stderr)?.[1]);
  check(peakRssBytes > 0, `Failed to measure peak RSS of ${command}`);
  return {elapsedMs, peakRssBytes};
}

async function generate(source, target, patch, benchmark) {
  const generation = run('hdiffz', ['-SD-256k', '-s-128', '-c-no', '-p-1', source, target, patch], benchmark);
  return {generation, identity: await fileHash(patch, undefined, true)};
}

async function reconstruct(source, patch, output, target, targetIdentity, benchmark) {
  const application = run('nova-apply', [source, patch, output, String(targetIdentity.size)], benchmark);
  try {
    const reconstructed = await fileHash(output, targetIdentity.size);
    check(reconstructed.sha256 === targetIdentity.sha256, 'Reconstructed APK digest mismatch');
    if (target) execFileSync('cmp', ['-s', output, target], {env: {PATH: process.env.PATH}});
    return {application, reconstructed};
  } catch (error) {
    // nova-apply only succeeds after exclusively creating this file.
    await rm(output, {force: true});
    throw error;
  }
}

async function measureStorage(patch, output) {
  const diff = await stat(patch), apk = await stat(output);
  return {temporaryBytes: diff.size + apk.size, allocatedBytes: (diff.blocks + apk.blocks) * 512};
}

async function rejectCorruption(source, patch, corrupt, target, output, size, identity) {
  await copyFile(patch, corrupt);
  const handle = await open(corrupt, 'r+');
  try {
    const byte = Buffer.alloc(1), offset = (await handle.stat()).size - 1;
    check((await handle.read(byte, 0, 1, offset)).bytesRead === 1, 'Empty patch');
    byte[0] ^= 1;
    check((await handle.write(byte, 0, 1, offset)).bytesWritten === 1, 'Unable to corrupt test patch');
  } finally {
    await handle.close();
  }
  const damaged = await fileHash(corrupt, identity.size);
  check(damaged.sha256 !== identity.sha256, 'Corrupt patch unexpectedly matched expected digest');
  const result = spawnSync('nova-apply', [source, corrupt, output, String(size)]);
  if (result.error) throw result.error;
  if (result.status === 1) return ['patch-digest', 'decoder'];
  check(result.status === 0, 'Corrupt patch crashed the decoder');
  const comparison = spawnSync('cmp', ['-s', output, target]);
  check([0, 1].includes(comparison.status), 'Unable to compare corruption test output');
  return comparison.status === 1 ? ['patch-digest', 'target-mismatch'] : ['patch-digest'];
}

module.exports = {generate, reconstruct, measureStorage, rejectCorruption};
