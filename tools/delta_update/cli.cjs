#!/usr/bin/env node
'use strict';

const {link, mkdtemp, rm} = require('node:fs/promises');
const {tmpdir} = require('node:os');
const {dirname, join, resolve} = require('node:path');
const {parseArgs} = require('node:util');
const {baseUrl, check, compare, publicKey} = require('../../server/updates-manifest.cjs');
const {inspectSet} = require('../../tool/updates/android.cjs');
const {fileHash, readManifest} = require('../../tool/updates/verify.cjs');
const {generate, reconstruct, measureStorage, rejectCorruption} = require('./patch.cjs');

const usage = `Usage: node tools/delta_update/cli.cjs generate|benchmark|apply|verify
  --source old.apk --patch update.patch [--architecture ABI]
  generate and benchmark require --target official-new.apk and create a new patch.
  apply and verify accept --manifest manifest.json [--channel stable] instead of --target.
  apply also requires --output rebuilt.apk. Existing files are never replaced.
Set NOVA_ANDROID_CERT_SHA256 and add Android build-tools and the setup.sh output to PATH.
Set NOVA_UPDATE_PUBLIC_KEY to the trusted Nova Ed25519 pin when using --manifest.`;

async function signedTarget(values, from, original, patch) {
  const channel = values.channel ?? 'stable';
  const origin = channel === 'internal' ? baseUrl(process.env.NOVA_API_BASE_URL) : undefined;
  const {payload} = await readManifest(values.manifest, channel, publicKey(), origin);
  const core = payload.modules.find(item => item.distribution === 'apk' && item.architecture === from.architecture);
  const delta = core?.delta;
  check(delta?.signerSha256 === from.signerSha256 && delta.applicationId === from.applicationId,
    'No signed release for this package and architecture');
  const edge = delta.patches.find(p => p.part === 'base' && p.sourceBase === original.sha256 &&
    p.sourceVersion === from.version && p.sourceVersionCode === from.versionCode && p.sourceSize === original.size &&
    p.sha256 === patch.sha256 && p.size === patch.size && p.minUpdaterVersion <= 1 && p.algorithm === 'hdiff-sf20');
  check(edge && delta.releases.some(set => set.parts.length === 1 && set.parts[0].sha256 === edge.targetBase),
    'Patch is not authorized for this single APK');
  return {...from, version: edge.targetVersion, versionCode: edge.targetVersionCode,
    sha256: edge.targetSha256, size: edge.targetSize};
}

async function main() {
  const options = Object.fromEntries(['source', 'target', 'patch', 'output', 'architecture', 'manifest', 'channel']
    .map(key => [key, {type: 'string'}]));
  const {values, positionals} = parseArgs({options: {...options, help: {type: 'boolean'}}, allowPositionals: true});
  if (values.help) return console.log(usage);
  const [command] = positionals, benchmark = command === 'benchmark', create = benchmark || command === 'generate';
  check(positionals.length === 1 && (create || command === 'verify' || command === 'apply') &&
    values.source && values.patch?.endsWith('.patch') && (values.manifest ? !create && !values.target : values.target && !values.channel) &&
    (command === 'apply' ? values.output?.endsWith('.apk') : values.output == null), usage);
  const source = resolve(values.source), target = values.target && resolve(values.target), destination = resolve(values.patch);
  const inspect = (file, expected) => inspectSet([{name: 'base', file}], expected);
  const from = await inspect(source, {architecture: values.architecture});
  const original = await fileHash(source);
  const supplied = create ? null : await fileHash(destination, undefined, true);
  const to = values.manifest ? await signedTarget(values, from, original, supplied) :
    await inspect(target, {architecture: from.architecture});
  check(compare(to.version, from.version) > 0 && to.versionCode > from.versionCode, 'APK version and code must advance');
  const official = target ? await fileHash(target) : {sha256: to.sha256, size: to.size};
  const parent = create ? dirname(destination) : values.output ? dirname(resolve(values.output)) : tmpdir();
  const dir = await mkdtemp(join(parent, '.nova-delta-'));
  try {
    const patch = create ? join(dir, 'release.patch') : destination;
    const {identity, generation} = create ? await generate(source, target, patch, benchmark) : {identity: supplied};
    const output = join(dir, 'rebuilt.apk');
    const result = await reconstruct(source, patch, output, target, official, benchmark);
    const verified = await inspect(output, to);
    const report = {source: {...from, ...original}, target: {...verified, ...official}, patch: identity,
      inAppCompatible: from.updaterVersion >= 1 && verified.updaterVersion >= 1,
      reductionPercent: 100 * (1 - identity.size / official.size), generation, ...result};
    if (benchmark) {
      report.storage = await measureStorage(patch, output);
      await rm(output);
      report.corruptionRejectedBy = await rejectCorruption(source, patch, join(dir, 'corrupt.patch'), target, output, official.size, identity);
    }
    if (create) await link(patch, destination);
    if (values.output) await link(output, resolve(values.output));
    console.log(JSON.stringify(report));
  } finally {
    await rm(dir, {recursive: true, force: true});
  }
}

main().catch(error => { console.error(error.message); process.exitCode = 1; });
