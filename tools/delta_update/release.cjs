'use strict';

const {createHash, sign} = require('node:crypto');
const {createWriteStream} = require('node:fs');
const {mkdtemp, rm} = require('node:fs/promises');
const {tmpdir} = require('node:os');
const {join, resolve} = require('node:path');
const {pipeline} = require('node:stream/promises');
const {baseUrl, check, compare} = require('../../server/updates-manifest.cjs');
const {inspectSet} = require('../../tool/updates/android.cjs');
const {download, fileHash} = require('../../tool/updates/verify.cjs');
const {generate, reconstruct} = require('./patch.cjs');

const layout = set => set.parts.map(part => part.name).join(':');
const base = set => set.parts[0].sha256;
const total = parts => parts.reduce((sum, part) => sum + part.size, 0);

function inputSets(spec) {
  const part = (name, file) => {
    check(/^[A-Za-z0-9_][A-Za-z0-9._-]{0,239}$/.test(name) && typeof file === 'string' && file.endsWith('.apk'), 'Invalid APK part name or path');
    return {name, file: resolve(file)};
  };
  const sets = [[part('base', spec.file)]];
  if (spec.splits === undefined) return sets;
  check(Array.isArray(spec.splits), 'Expected an array of complete split APK sets');
  const layouts = new Set();
  for (const set of spec.splits) {
    check(set && Object.hasOwn(set, 'base'), 'A split release requires base.apk');
    const names = Object.keys(set).filter(name => name !== 'base').sort();
    check(names.length && !layouts.has(names.join(':')), 'Missing or duplicate split configuration');
    layouts.add(names.join(':'));
    sets.push(['base', ...names].map(name => part(name, set[name])));
  }
  return sets;
}

function history(previous, limit) {
  check(/^[1-8]$/.test(String(limit)), 'NOVA_DELTA_PREVIOUS must be between 1 and 8');
  if (!previous) return {releases: [], patches: []};
  if (!previous.delta) {
    const {sha256, size, url} = previous.files[0];
    return {releases: [{version: previous.version, versionCode: Number(previous.buildNumber),
      parts: [{name: 'base', sha256, size, url}]}], patches: []};
  }
  const {releases, patches} = previous.delta;
  // Keep sequential routes even when only one new direct edge is requested.
  const versions = [...new Set(releases.map(item => item.version))].sort((a, b) => compare(b, a)).slice(0, Math.max(3, Number(limit)));
  const retained = releases.filter(item => versions.includes(item.version)).map(item => ({...item}));
  const known = new Set(retained.map(base));
  return {releases: retained, patches: patches.filter(item => known.has(item.sourceBase) && known.has(item.targetBase))};
}

async function previousFile({sha256, size, url}, {root, channel, origin, host}, work) {
  const local = join(root, channel, 'objects', sha256);
  try {
    check((await fileHash(local, size)).sha256 === sha256, 'Incorrect previous APK checksum');
    return local;
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
  }
  const approved = new Set([origin, host]);
  if (channel !== 'internal' && process.env.NOVA_API_BASE_URL) approved.add(baseUrl(process.env.NOVA_API_BASE_URL));
  check([...approved].some(base => url === `${base}/updates/files/${channel}/${sha256}`), 'Unapproved previous APK origin');
  const response = await download(url, channel, origin);
  const file = join(work, `${sha256}.apk`), hash = createHash('sha256');
  let length = 0;
  await pipeline(response.body, async function* (stream) {
    for await (const chunk of stream) {
      length += chunk.length;
      check(length <= size, 'Oversized previous APK');
      hash.update(chunk);
      yield chunk;
    }
  }, createWriteStream(file, {flags: 'wx', mode: 0o600}));
  check(length === size && hash.digest('hex') === sha256, 'Incorrect previous APK checksum or length');
  return file;
}

async function edge(source, target, entry, {object, options, signerSha256, applicationId}) {
  const {architecture, notes, releaseDate} = entry;
  const {channel, signingKey} = options;
  const work = await mkdtemp(join(tmpdir(), 'nova-patch-'));
  try {
    const inputs = [], rebuilt = [], generated = [];
    for (const part of source.parts) inputs.push({name: part.name, file: await previousFile(part, options, work)});
    const installed = await inspectSet(inputs, {architecture, version: source.version, versionCode: source.versionCode});
    source.updaterVersion = installed.updaterVersion;
    // A legacy APK cannot acquire a decoder by applying its first patch.
    if (!installed.updaterVersion) return [];
    for (const [i, input] of inputs.entries()) {
      const file = join(work, `${i}.patch`), output = join(work, `${i}.apk`);
      const {identity} = await generate(input.file, target.files[i].file, file);
      await reconstruct(input.file, file, output, target.files[i].file, target.parts[i]);
      generated.push({...identity, file});
      rebuilt.push({name: input.name, file: output});
    }
    await inspectSet(rebuilt, {architecture, version: target.version, versionCode: target.versionCode});
    if (total(generated) * 10 >= total(target.parts) * 9) return [];
    const sourceBase = base(source), targetBase = base(target), patches = [];
    for (const [i, {file, sha256, size}] of generated.entries()) {
      const from = source.parts[i], to = target.parts[i], part = to.name;
      const suffix = generated.length > 1 ? `-${part.slice(0, 100)}-${i}-${targetBase.slice(0, 12)}` : '';
      const path = `Nova-${architecture}-${source.version}-to-${target.version}${suffix}.patch`;
      const patch = await object(file, path, {sha256, size});
      patches.push({...patch, url: `${patch.url}.patch`, id: `${sourceBase}:${targetBase}:${part}`,
        applicationId, signerSha256, channel, architecture, algorithm: 'hdiff-sf20', minUpdaterVersion: 1,
        part, sourceBase, targetBase, sourceVersion: source.version, targetVersion: target.version,
        sourceVersionCode: source.versionCode, targetVersionCode: target.versionCode,
        sourceSize: from.size, targetSize: to.size, sourceSha256: from.sha256, targetSha256: to.sha256,
        signature: sign(null, Buffer.from(sha256, 'hex'), signingKey).toString('base64'), releaseDate, notes});
    }
    return patches;
  } finally {
    await rm(work, {recursive: true, force: true});
  }
}

async function packApk(spec, entry, previous, object, options) {
  const {architecture, version} = entry, versionCode = Number(entry.buildNumber);
  const limit = options.previousCount ?? process.env.NOVA_DELTA_PREVIOUS ?? 3;
  const {releases, patches} = history(previous, limit);
  const bases = new Set(releases.map(base)), targets = new Map();
  const sets = inputSets(spec);
  const identity = await inspectSet(sets[0], {architecture, version, versionCode}, true);
  const {applicationId, signerSha256} = identity;
  check(!previous?.delta || previous.delta.signerSha256 === signerSha256, 'Release signer does not match history');
  for (const files of sets) {
    const info = files === sets[0] ? identity : await inspectSet(files, {architecture, version}, true);
    const parts = [];
    for (const {name, file} of files) {
      const artifact = await object(file, 'nova.apk');
      if (files === sets[0]) entry.files.push(artifact);
      const {sha256, size, url} = artifact;
      parts.push({name, sha256, size, url});
    }
    const release = {version, versionCode: info.versionCode, updaterVersion: info.updaterVersion, parts};
    check(!bases.has(base(release)), 'Duplicate release base APK');
    bases.add(base(release));
    targets.set(layout(release), {...release, files});
  }
  const generated = new Map();
  releases.sort((a, b) => compare(b.version, a.version));
  for (const source of releases) {
    const target = targets.get(layout(source));
    if (!target) continue;
    check(compare(source.version, target.version) < 0 && source.versionCode < target.versionCode, 'APK release downgrade');
    const count = generated.get(target) ?? 0;
    if (source.updaterVersion === 0 || count >= Number(limit)) continue;
    const added = await edge(source, target, entry, {object, options, signerSha256, applicationId});
    if (!added.length) continue;
    patches.push(...added);
    generated.set(target, count + 1);
  }
  for (const {version, versionCode, updaterVersion, parts} of targets.values()) {
    releases.push({version, versionCode, updaterVersion, parts});
  }
  const support = new Map(releases.map(release => [base(release), release.updaterVersion]));
  entry.delta = {applicationId, signerSha256, releases,
    patches: patches.filter(patch => support.get(patch.sourceBase) >= patch.minUpdaterVersion)};
}

module.exports = {packApk, history, inputSets, previousFile};
