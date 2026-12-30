'use strict';

const {createPublicKey, verify} = require('node:crypto');
const {extname} = require('node:path');

const channels = new Set(['stable', 'beta', 'nightly', 'internal']);
const resources = new Set(['world', 'world.maps', 'world.assets', 'world.characters', 'world.environment',
  'world.textures', 'world.audio', 'world.animations', 'world.monsters', 'world.buildings', 'world.equipment',
  'world.regions', 'world.hd', 'avatar', 'effects', 'nameplates', 'stickers', 'themes', 'music', 'nchat',
  'localization', 'content']);
const extensions = new Set('json bin glb astc webp png jpg jpeg avif mp3 ogg wav m4a mp4 webm gz ktx2 atlas ttf woff2'.split(' '));
const suffixes = {universal: 0, 'armeabi-v7a': 1, 'arm64-v8a': 2, x86_64: 4};
const stores = {play: 'play.google.com', appstore: 'apps.apple.com', testflight: 'testflight.apple.com'};
const digest = /^[a-f0-9]{64}$/;
const maxEnvelope = 4 * 1024 * 1024;
const patchMagic = Buffer.from('HDIFFSF20&\0');
// Six base-128 integers follow the algorithm and empty compressor name.
const maxPatchHeader = patchMagic.length + 6 * 10;

function checkPatchHeader(header, size, expected) {
  check(header.subarray(0, patchMagic.length).equals(patchMagic), 'Invalid HDiffPatch format');
  let cursor = patchMagic.length;
  function read() {
    let value = 0;
    for (let i = 0; i < 10 && cursor < header.length; i++) {
      const byte = header[cursor++];
      value = value * 128 + (byte & 127);
      check(Number.isSafeInteger(value), 'Invalid HDiffPatch integer');
      if (!(byte & 128)) return value;
    }
    throw new Error('Invalid HDiffPatch header');
  }
  const target = read(), source = read(), covers = read(), step = read(), body = read(), compressed = read();
  check(target > 0 && source > 0 && covers > 0 && covers <= body && step <= 256 * 1024 &&
    !compressed && body === size - cursor, 'Invalid HDiffPatch stream bounds');
  if (expected && expected !== true) {
    check(target === expected.targetSize && source === expected.sourceSize, 'HDiffPatch source or target size mismatch');
  }
}

function check(ok, message) {
  if (!ok) throw new Error(message);
}

function decode(value, size) {
  check(typeof value === 'string', 'Missing base64 value');
  const bytes = Buffer.from(value, 'base64');
  check(bytes.toString('base64') === value && (!size || bytes.length === size), 'Invalid base64 value');
  return bytes;
}

function publicKey(value = process.env.NOVA_UPDATE_PUBLIC_KEY) {
  return createPublicKey({key: {kty: 'OKP', crv: 'Ed25519', x: decode(value, 32).toString('base64url')}, format: 'jwk'});
}

function versionParts(value) {
  check(typeof value === 'string' && /^(0|[1-9]\d{0,3})\.(0|[1-9]\d{0,3})\.\d{6}\.\d{2}$/.test(value), 'Invalid version');
  const [major, minor, date, sequence] = value.split('.');
  const utc = new Date(Date.UTC(2000 + Number(date.slice(0, 2)), Number(date.slice(2, 4)) - 1, Number(date.slice(4))));
  check(utc.toISOString().slice(2, 10).replaceAll('-', '') === date && sequence !== '00', 'Invalid release date or sequence');
  return [+major, +minor, +date, +sequence];
}

function compare(a, b) {
  const left = versionParts(a), right = versionParts(b);
  for (let i = 0; i < left.length; i++) if (left[i] !== right[i]) return left[i] - right[i];
  return 0;
}

function moduleKey(entry) {
  return entry.id !== 'core' ? entry.id : [entry.id, entry.platform, entry.distribution, entry.architecture].join(':');
}

function baseUrl(value) {
  const url = new URL(value);
  check(url.protocol === 'https:' && !url.username && !url.password && !url.search && !url.hash &&
    !/[^a-zA-Z0-9./_-]/.test(url.pathname), 'Invalid HTTPS base URL');
  return url.href.replace(/\/$/, '');
}

function validateCore(entry) {
  const {distribution, architecture, platform, buildNumber, minimumSupportedVersion, version, files} = entry;
  check(!entry.required && !Object.keys(entry.dependencies).length && Object.hasOwn(suffixes, architecture) &&
    platform === (['apk', 'play'].includes(distribution) ? 'android' : 'ios'), 'Invalid core platform');
  check(compare(version, minimumSupportedVersion) >= 0 && typeof buildNumber === 'string' &&
    (platform === 'android' ? /^[1-9]\d{0,9}$/.test(buildNumber) && +buildNumber <= 2100000000 : /^\d{1,4}\.\d{1,2}\.\d{1,2}$/.test(buildNumber)), 'Invalid core version');
  if (entry.critical != null) check(typeof entry.critical === 'boolean', 'Invalid critical flag');
  if (entry.critical || entry.mandatoryReason != null) check(typeof entry.mandatoryReason === 'string' && entry.mandatoryReason.trim(), 'Missing mandatory reason');
  if (distribution === 'apk') {
    check(files.length === 1 && files[0].path === 'nova.apk' && !entry.storeUrl, 'Invalid APK');
    if (entry.minSdkVersion != null) check(Number.isSafeInteger(entry.minSdkVersion) && entry.minSdkVersion > 0,
      'Invalid minimum Android SDK');
  } else {
    const store = new URL(entry.storeUrl);
    check(Object.hasOwn(stores, distribution) && store.origin === `https://${stores[distribution]}` && !store.hash &&
      !/[\\\s]/.test(entry.storeUrl) && (entry.size == null || (Number.isSafeInteger(entry.size) && entry.size > 0)) &&
      !store.username && !store.password && architecture === 'universal' && files.length === 0 &&
      (distribution !== 'play' || (store.pathname === '/store/apps/details' && store.searchParams.getAll('id').length === 1 &&
        store.searchParams.get('id') === 'app.kumaanime')),
    'Invalid official store URL');
  }
}

function validateDelta(entry, channel, key, object) {
  const {applicationId, signerSha256, releases, patches} = entry.delta;
  check(applicationId === 'app.kumaanime' && typeof signerSha256 === 'string' && digest.test(signerSha256) &&
    Array.isArray(releases) && releases.length && releases.length <= 256 &&
    Array.isArray(patches) && patches.length <= 4096, 'Invalid delta catalog');
  const builds = new Map(), configurations = new Set();
  for (const {version, versionCode, parts, updaterVersion} of releases) {
    check(updaterVersion === undefined || (Number.isSafeInteger(updaterVersion) && updaterVersion >= 0), 'Invalid APK updater version');
    const order = compare(version, entry.version);
    check(Number.isSafeInteger(versionCode) && versionCode > 0 && versionCode <= 2100000000 && order <= 0 &&
      Array.isArray(parts) && parts.length && parts.length <= 256 &&
      (parts.length > 1 || (order === 0 ? versionCode === +entry.buildNumber : versionCode < +entry.buildNumber)),
    'Invalid APK release');
    const members = new Map(), digests = new Set();
    let size = 0;
    for (const [index, part] of parts.entries()) {
      const {name} = part;
      check(typeof name === 'string' && name.length <= 240 && /^[a-zA-Z0-9_-][a-zA-Z0-9._-]*$/.test(name) &&
        (index === 0 ? name === 'base' : name !== 'base' && (index === 1 || name > parts[index - 1].name)),
      'Invalid APK split order');
      object(part);
      check(!digests.has(part.sha256), 'Duplicate APK split binary');
      digests.add(part.sha256);
      members.set(name, part);
      size += part.size;
    }
    const base = parts[0].sha256, names = [...members.keys()].join(':');
    const config = `${version}:${names}`;
    check(!builds.has(base) && !configurations.has(config) && Number.isSafeInteger(size), 'Ambiguous APK release');
    builds.set(base, {version, versionCode, members, names, size});
    configurations.add(config);
  }
  const full = entry.files[0], current = builds.get(full.sha256);
  check(current?.version === entry.version && current.names === 'base' && current.size === full.size &&
    current.members.get('base').url === full.url, 'Missing current single APK');

  const edges = new Map(), paths = new Set();
  for (const patch of patches) {
    const {sourceBase, targetBase, part, path, signature, notes, releaseDate, minUpdaterVersion} = patch;
    const from = builds.get(sourceBase), to = builds.get(targetBase);
    check(from && to && from.names === to.names && from.members.has(part) &&
      from.versionCode < to.versionCode && compare(from.version, to.version) < 0, 'Incompatible patch edge');
    const before = from.members.get(part), after = to.members.get(part);
    const edgeId = `${sourceBase}:${targetBase}`;
    check(patch.id === `${edgeId}:${part}` && patch.applicationId === applicationId && patch.signerSha256 === signerSha256 &&
      patch.architecture === entry.architecture && patch.channel === channel && patch.algorithm === 'hdiff-sf20' &&
      Number.isSafeInteger(minUpdaterVersion) && minUpdaterVersion > 0 &&
      patch.sourceVersion === from.version && patch.targetVersion === to.version &&
      patch.sourceVersionCode === from.versionCode && patch.targetVersionCode === to.versionCode &&
      patch.sourceSha256 === before.sha256 && patch.targetSha256 === after.sha256 &&
      patch.sourceSize === before.size && patch.targetSize === after.size &&
      typeof notes === 'string' && notes.length <= 16384 && typeof releaseDate === 'string' && Number.isFinite(Date.parse(releaseDate)),
    'Invalid patch metadata');
    check(typeof path === 'string' && path.length <= 255 && /^[a-zA-Z0-9_-][a-zA-Z0-9._-]*\.patch$/.test(path) &&
      !paths.has(path.toLowerCase()), 'Unsafe or duplicate patch filename');
    paths.add(path.toLowerCase());
    object(patch, true);
    check(verify(null, Buffer.from(patch.sha256, 'hex'), key, decode(signature, 64)), 'Invalid patch signature');
    const edge = edges.get(edgeId) ?? {to, parts: new Set(), size: 0, minUpdaterVersion, notes, releaseDate};
    check(!edge.parts.has(part) && edge.minUpdaterVersion === minUpdaterVersion && edge.notes === notes &&
      edge.releaseDate === releaseDate, 'Inconsistent patch set');
    edge.parts.add(part);
    edge.size += patch.size;
    edges.set(edgeId, edge);
  }
  for (const {to, parts, size} of edges.values()) {
    check(parts.size === to.members.size && Number.isSafeInteger(size), 'Incomplete or oversized patch set');
  }
}

function validate(payload, channel, origin, key) {
  const {modules, generation, publishedAt} = payload;
  check(payload.schema === 1 && channels.has(channel) && channel === payload.channel &&
    Number.isSafeInteger(generation) && generation > 0 && generation === Date.parse(publishedAt) &&
    Array.isArray(modules) && modules.length > 0, 'Invalid update manifest');
  const entries = new Map(), identities = new Map();
  function object({size, sha256, url}, patch = false) {
    const identity = identities.get(sha256);
    check(Number.isSafeInteger(size) && size > 0 && typeof sha256 === 'string' && digest.test(sha256) &&
      (!identity || (identity.size === size && identity.patch === patch)), 'Invalid file identity');
    if (!identity) identities.set(sha256, {size, patch});
    const expectedPath = `/updates/files/${channel}/${sha256}${patch ? '.patch' : ''}`;
    check(baseUrl(url) === url && url.endsWith(expectedPath) &&
      (channel !== 'internal' || !origin || url === baseUrl(origin) + expectedPath), 'Invalid object URL');
  }
  for (const entry of modules) {
    const {id, version, required, files, dependencies, minAppVersion, maxAppVersion, notes} = entry;
    const core = id === 'core';
    check((core || resources.has(id)) && !entries.has(moduleKey(entry)) &&
      typeof required === 'boolean' && (!required || id.startsWith('world')) &&
      typeof notes === 'string' && notes.length <= 16384 && Number.isFinite(Date.parse(entry.releaseDate)) &&
      Array.isArray(files) && files.length <= 4096 && dependencies && typeof dependencies === 'object' &&
      !Array.isArray(dependencies), 'Invalid module');
    entries.set(moduleKey(entry), entry);
    versionParts(version);
    versionParts(minAppVersion);
    if (maxAppVersion != null) check(compare(maxAppVersion, minAppVersion) >= 0, 'Invalid compatibility window');
    if (core) validateCore(entry);
    else check(!entry.critical && entry.mandatoryReason == null && entry.distribution == null && entry.storeUrl == null &&
      (files.length || Object.keys(dependencies).length), 'Empty or invalid resource module');
    const paths = new Set();
    for (const file of files) {
      const {path} = file;
      check(typeof path === 'string' && path.length <= 240 && path.split('/').every(part => /^[a-zA-Z0-9_-][a-zA-Z0-9._-]*$/.test(part)) &&
        !paths.has(path.toLowerCase()) && (core || extensions.has(extname(path).slice(1).toLowerCase())), 'Unsafe resource path');
      paths.add(path.toLowerCase());
      object(file);
    }
    if (Object.hasOwn(entry, 'delta')) {
      check(core && entry.distribution === 'apk' && entry.delta && typeof entry.delta === 'object', 'Invalid delta module');
      validateDelta(entry, channel, key, object);
    }
  }
  const visiting = new Set(), done = new Set();
  function visit(entry) {
    if (done.has(entry)) return;
    check(!visiting.has(entry), 'Cyclic dependencies');
    visiting.add(entry);
    for (const [id, floor] of Object.entries(entry.dependencies)) {
      const dep = entries.get(id);
      check(resources.has(id) && dep && compare(dep.version, floor) >= 0, 'Unsatisfied dependency');
      visit(dep);
    }
    visiting.delete(entry);
    done.add(entry);
  }
  for (const entry of modules) visit(entry);
  return payload;
}

function verifyManifest(bytes, channel, key, origin) {
  check(bytes.length <= maxEnvelope, 'Oversized manifest');
  const envelope = JSON.parse(bytes);
  const payload = decode(envelope.payload);
  check(verify(null, payload, key, decode(envelope.signature, 64)), 'Invalid manifest signature');
  return validate(JSON.parse(payload), channel, origin, key);
}

module.exports = {baseUrl, channels, check, checkPatchHeader, compare, digest, maxEnvelope, maxPatchHeader,
  moduleKey, publicKey, resources, suffixes, verifyManifest, versionParts};
