import {createPublicKey, verify} from 'node:crypto';

export const maxEnvelope = 4 * 1024 * 1024;
export const abis = ['universal', 'arm64-v8a', 'armeabi-v7a', 'x86_64'];
export const releaseKey = createPublicKey({
  format: 'jwk',
  key: {kty: 'OKP', crv: 'Ed25519', x: Buffer.from('VEAQyQbAki7Ok9N/qnyyoEXQQ/1r1lvLDU53V8pflKE=', 'base64').toString('base64url')},
});

export function check(ok, message) {
  if (!ok) throw new Error(message);
}

function versionParts(version) {
  check(typeof version === 'string' && /^(0|[1-9]\d{0,3})\.(0|[1-9]\d{0,3})\.\d{6}\.\d{2}$/.test(version), 'Invalid version');
  const [major, minor, date, revision] = version.split('.');
  const day = new Date(Date.UTC(2000 + Number(date.slice(0, 2)), Number(date.slice(2, 4)) - 1, Number(date.slice(4))));
  check(day.toISOString().slice(2, 10).replaceAll('-', '') === date && revision !== '00', 'Invalid release date or sequence');
  return [+major, +minor, +date, +revision];
}

export function compare(left, right) {
  const a = versionParts(left), b = versionParts(right);
  for (let i = 0; i < a.length; i++) if (a[i] !== b[i]) return a[i] - b[i];
  return 0;
}

function decode(value) {
  check(typeof value === 'string', 'Missing signed data');
  const bytes = Buffer.from(value, 'base64');
  check(bytes.toString('base64') === value, 'Invalid base64 data');
  return bytes;
}

function validateCatalog(entry, key) {
  const {applicationId, signerSha256, releases, patches} = entry.delta;
  check(applicationId === 'app.kumaanime' && /^[0-9a-f]{64}$/.test(signerSha256) &&
    Array.isArray(releases) && releases.length <= 256 && Array.isArray(patches) && patches.length <= 4096,
    'Invalid patch catalog');
  const builds = new Map();
  for (const release of releases) {
    const {version, versionCode, parts} = release;
    check(compare(version, entry.version) <= 0 && Number.isSafeInteger(versionCode) && versionCode > 0 &&
      Array.isArray(parts) && parts.length && parts[0].name === 'base', 'Invalid APK set');
    const base = parts[0];
    check(!builds.has(base.sha256) && /^[a-f0-9]{64}$/.test(base.sha256) &&
      Number.isSafeInteger(base.size) && base.size > 0, 'Invalid APK identity');
    builds.set(base.sha256, release);
  }
  const [full] = entry.files, current = builds.get(full.sha256);
  check(current?.version === entry.version && current.versionCode === +entry.buildNumber && current.parts.length === 1 &&
    full.size === current.parts[0].size && full.url === current.parts[0].url, 'Missing current APK');
  const seen = new Set();
  for (const patch of patches) {
    const source = builds.get(patch.sourceBase), target = builds.get(patch.targetBase);
    const before = source?.parts.find(item => item.name === patch.part);
    const after = target?.parts.find(item => item.name === patch.part);
    check(before && after && compare(source.version, target.version) < 0 && source.versionCode < target.versionCode &&
      patch.channel === 'stable' && patch.applicationId === applicationId && patch.architecture === entry.architecture &&
      patch.signerSha256 === signerSha256 && patch.algorithm === 'hdiff-sf20' && patch.sourceVersion === source.version &&
      patch.targetVersion === target.version && patch.sourceVersionCode === source.versionCode && patch.targetVersionCode === target.versionCode &&
      patch.sourceSize === before.size && patch.targetSize === after.size && patch.sourceSha256 === before.sha256 &&
      patch.targetSha256 === after.sha256 && /^[a-f0-9]{64}$/.test(patch.sha256) && !seen.has(patch.id) &&
      patch.id === `${patch.sourceBase}:${patch.targetBase}:${patch.part}`, 'Invalid patch identity');
    check(verify(null, Buffer.from(patch.sha256, 'hex'), key, decode(patch.signature)), 'Invalid patch signature');
    seen.add(patch.id);
  }
}

function validateInstaller(entry) {
  const {platform, architecture, distribution, version, buildNumber, files} = entry;
  check(entry.required === false && abis.includes(architecture) && Array.isArray(files) &&
    entry.dependencies && !Array.isArray(entry.dependencies) && typeof entry.dependencies === 'object' && !Object.keys(entry.dependencies).length,
    'Invalid installer metadata');
  check(compare(version, entry.minimumSupportedVersion) >= 0 && typeof buildNumber === 'string' &&
    typeof entry.notes === 'string' && entry.notes.length <= 16384 && Number.isFinite(Date.parse(entry.releaseDate)), 'Invalid release metadata');
  versionParts(entry.minAppVersion);
  if (entry.maxAppVersion != null) check(compare(entry.maxAppVersion, entry.minAppVersion) >= 0, 'Invalid compatibility window');
  if (platform === 'android') {
    check(/^[1-9]\d{0,9}$/.test(buildNumber) && +buildNumber <= 2100000000, 'Invalid Android build');
    if (distribution === 'apk') {
      const [file] = files;
      check(files.length === 1 && file.path === 'nova.apk' && !entry.storeUrl && typeof file.sha256 === 'string' &&
        /^[a-f0-9]{64}$/.test(file.sha256) && Number.isSafeInteger(file.size) && file.size > 0 &&
        typeof file.url === 'string' && file.url.endsWith(`/updates/files/stable/${file.sha256}`), 'Invalid APK');
      return;
    }
    check(distribution === 'play', 'Unknown Android distribution');
  } else {
    check(platform === 'ios' && ['testflight', 'appstore'].includes(distribution) &&
      /^\d{1,4}\.\d{1,2}\.\d{1,2}$/.test(buildNumber), 'Invalid iOS build');
  }
  check(architecture === 'universal' && !files.length && typeof entry.storeUrl === 'string', 'Invalid store listing');
}

export function stableManifest(bytes, key) {
  check(bytes.length <= maxEnvelope, 'Oversized manifest');
  const envelope = JSON.parse(bytes);
  const body = decode(envelope.payload);
  const signature = decode(envelope.signature);
  check(signature.length === 64 && verify(null, body, key, signature), 'Invalid manifest signature');
  const {schema, channel, generation, publishedAt, modules} = JSON.parse(body);
  check(schema === 1 && channel === 'stable' && Number.isSafeInteger(generation) && generation > 0 &&
    generation === Date.parse(publishedAt) && Array.isArray(modules) && modules.length, 'Invalid stable manifest');

  // Resource packs are never website downloads, even on a resource-only update.
  const installers = modules.filter(entry => entry.id === 'core');
  const seen = new Set();
  for (const entry of installers) {
    validateInstaller(entry);
    if (entry.delta) {
      check(entry.distribution === 'apk', 'Unexpected delta catalog');
      validateCatalog(entry, key);
    }
    const variant = `${entry.platform}:${entry.distribution}:${entry.architecture}`;
    check(!seen.has(variant), 'Duplicate installer');
    seen.add(variant);
  }
  return {generation, modules: installers};
}
