#!/usr/bin/env node
'use strict';

const {link, mkdtemp, rm} = require('node:fs/promises');
const {tmpdir} = require('node:os');
const {dirname, join, resolve} = require('node:path');
const {parseArgs} = require('node:util');
const {check, compare} = require('../../server/updates-manifest.cjs');
const {inspectSet} = require('../../tool/updates/android.cjs');
const {fileHash} = require('../../tool/updates/verify.cjs');
const {generate, reconstruct, measureStorage, rejectCorruption} = require('./patch.cjs');

const usage = `Usage: node tools/delta_update/cli.cjs generate|benchmark|apply|verify
  --source old.apk --target official-new.apk --patch update.patch [--architecture ABI]
  apply requires --output rebuilt.apk. generate and benchmark create a new patch.
Set NOVA_ANDROID_CERT_SHA256 and add Android build-tools and the setup.sh output to PATH.`;

async function main() {
  const options = Object.fromEntries(['source', 'target', 'patch', 'output', 'architecture'].map(key => [key, {type: 'string'}]));
  const {values, positionals} = parseArgs({options: {...options, help: {type: 'boolean'}}, allowPositionals: true});
  if (values.help) return console.log(usage);
  const [command] = positionals, benchmark = command === 'benchmark', create = benchmark || command === 'generate';
  check(positionals.length === 1 && (create || command === 'verify' || command === 'apply') &&
    values.source && values.target && values.patch?.endsWith('.patch') &&
    (command === 'apply' ? values.output?.endsWith('.apk') : values.output == null), usage);
  const source = resolve(values.source), target = resolve(values.target), destination = resolve(values.patch);
  const inspect = (file, expected) => inspectSet([{name: 'base', file}], expected);
  const from = await inspect(source, {architecture: values.architecture});
  const to = await inspect(target, {architecture: from.architecture});
  check(compare(to.version, from.version) > 0 && to.versionCode > from.versionCode, 'APK version and code must advance');
  const original = await fileHash(source), official = await fileHash(target);
  const parent = create ? dirname(destination) : values.output ? dirname(resolve(values.output)) : tmpdir();
  const dir = await mkdtemp(join(parent, '.nova-delta-'));
  try {
    const patch = create ? join(dir, 'release.patch') : destination;
    const {identity, generation} = create ? await generate(source, target, patch, benchmark) : {identity: await fileHash(patch)};
    const output = join(dir, 'rebuilt.apk');
    const result = await reconstruct(source, patch, output, target, official, benchmark);
    await inspect(output, to);
    const report = {source: {...from, ...original}, target: {...to, ...official}, patch: identity,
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
