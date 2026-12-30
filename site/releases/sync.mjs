import {createHash} from 'node:crypto';
import {constants, createReadStream, createWriteStream} from 'node:fs';
import {pipeline} from 'node:stream/promises';
import {lstat, readFile, rename, rm, writeFile} from 'node:fs/promises';
import {pathToFileURL} from 'node:url';
import {abis, check, checkPatchHeader, compare, maxEnvelope, maxPatchHeader, releaseKey, stableManifest} from './manifest.mjs';
import {compatiblePatch, legacyOrigin, stablePath, trustedFile, updateOrigin} from '../public/assets/update-files.js';

const apkMagic = Buffer.from([0x50, 0x4b, 3, 4]);
const patchMagic = Buffer.from('HDIFFSF20&\0');
const repo = 'SayuZX/KumaAnime-App';
const github = `https://github.com/${repo}/releases`;
const api = `https://api.github.com/repos/${repo}/releases`;
const historyLimit = 20;

async function bytes(response, limit) {
  check(response.ok && response.body && Number(response.headers.get('content-length')) <= limit,
    `Unexpected response (${response.status})`);
  const chunks = [];
  let size = 0;
  for await (const chunk of response.body) {
    size += chunk.length;
    check(size <= limit, 'Oversized response');
    chunks.push(chunk);
  }
  return Buffer.concat(chunks, size);
}

function get(request, url, headers) {
  return request(url, {headers, redirect: 'manual', signal: AbortSignal.timeout(12_000)});
}

// Read only the format header. A 200 HTML error page, expired redirect or
// delta for different APK sizes must never turn into an installer link.
async function probe(request, file, magic, requireIdentity = false) {
  const length = magic === patchMagic ? Math.min(file.size, maxPatchHeader) : Math.max(4, magic.length);
  const headers = {Range: `bytes=0-${length - 1}`, 'Accept-Encoding': 'identity'};
  let response = await get(request, file.url, headers);
  if (file.url.startsWith(`${github}/download/`) && response.status === 302) {
    await response.body?.cancel();
    const target = new URL(response.headers.get('location'));
    check(target.origin === 'https://release-assets.githubusercontent.com' && !target.username && !target.password,
      'Unexpected GitHub asset host');
    response = await get(request, target.href, headers);
  }
  try {
    check(response.status === 206 && response.headers.get('content-range') === `bytes 0-${length - 1}/${file.size}`,
      'Invalid artifact range');
    const etag = response.headers.get('etag');
    if (file.sha256 && (etag || requireIdentity)) check(etag === `"${file.sha256}"`, 'Incorrect artifact identity');
    const data = await bytes(response, length);
    check(data.length === length && data.subarray(0, magic.length).equals(magic), 'Incorrect artifact format');
    if (magic === patchMagic) checkPatchHeader(data, file.size, file);
  } finally {
    if (!response.bodyUsed) await response.body?.cancel();
  }
  return file;
}

async function optional(label, work) {
  try {
    return await work();
  } catch (error) {
    // Never log redirect URLs: GitHub asset redirects contain temporary tokens.
    console.warn(`${label} unavailable (${error.name})`);
    return null;
  }
}

function published(item) {
  return item?.draft === false && item.prerelease === false && typeof item.tag_name === 'string' &&
    item.html_url === `${github}/tag/${item.tag_name}` && Number.isFinite(Date.parse(item.published_at));
}

async function publicReleases(request) {
  const response = await get(request, `${api}?per_page=30`);
  const list = JSON.parse(await bytes(response, maxEnvelope));
  check(Array.isArray(list), 'Invalid public release list');
  return list.filter(published);
}

async function windows(request, list, version) {
  const item = list.find(release => release.tag_name === `v${version}`);
  const name = `Nova-${version}-Installer.exe`;
  const asset = item?.assets?.find(entry => entry.name === name && entry.state === 'uploaded');
  if (!asset) return null;
  const url = `${github}/download/v${version}/${name}`;
  check(asset.browser_download_url === url && Number.isSafeInteger(asset.size) && asset.size > 4,
    'Unexpected Windows installer');
  return probe(request, {url, size: asset.size}, Buffer.from('MZ'));
}

async function playStore(request, {storeUrl: url, version}) {
  const listing = new URL(url);
  check(listing.origin === 'https://play.google.com' && listing.pathname === '/store/apps/details' &&
    listing.searchParams.get('id') === 'app.kumaanime', 'Invalid Play listing');
  const response = await get(request, url);
  await response.body?.cancel();
  check(response.status === 200 && response.headers.get('content-type')?.startsWith('text/html'), 'Play listing unavailable');
  return {url, version};
}

async function iosStore(request, entry) {
  const {distribution, storeUrl: url, version, buildNumber, releaseDate, notes} = entry;
  const allowed = distribution === 'appstore'
    ? /^https:\/\/apps\.apple\.com\/(?:[a-z]{2}\/)?app\/(?:[\w.%~-]+\/)?id\d+$/
    : /^https:\/\/testflight\.apple\.com\/join\/[A-Za-z0-9]+$/;
  check(allowed.test(url), 'Invalid iOS invitation or listing');
  const response = await get(request, url);
  await response.body?.cancel();
  check(response.status === 200 && response.headers.get('content-type')?.startsWith('text/html'), 'iOS listing unavailable');
  return {distribution, url, version, buildNumber, releaseDate, notes};
}

function novaVersion(version) {
  if (typeof version !== 'string' || Number(version.split('.')[0]) < 5) return false;
  try {
    return compare(version, version) === 0;
  } catch {
    return false;
  }
}

function worldRelease(modules) {
  const world = modules.find(item => item.id === 'world');
  if (!world) return null;
  const resources = new Map(modules.map(item => [item.id, item]));
  const visited = new Set(), objects = new Set();
  let minAppVersion = world.minAppVersion;
  function include(module) {
    if (visited.has(module.id)) return 0;
    visited.add(module.id);
    if (compare(module.minAppVersion, minAppVersion) > 0) minAppVersion = module.minAppVersion;
    let bytes = 0;
    for (const {sha256, size} of module.files) {
      if (objects.has(sha256)) continue;
      objects.add(sha256);
      bytes += size;
    }
    for (const id of Object.keys(module.dependencies)) bytes += include(resources.get(id));
    return bytes;
  }
  let size = include(world);
  for (const module of modules) {
    if (module.required && module.id.startsWith('world.')) size += include(module);
  }
  // HD shares objects with the base install but doesn't raise its app requirement.
  const baseFloor = minAppVersion;
  const hd = resources.get('world.hd');
  const hdSize = hd ? include(hd) : 0;
  check(Number.isSafeInteger(size) && Number.isSafeInteger(hdSize), 'Invalid World download size');
  return {version: world.version, releaseDate: world.releaseDate, size, hdSize, minAppVersion: baseFloor};
}

function history(cache, releases, latest, modules) {
  const entries = new Map();
  function add({version, releaseDate, notes, url}) {
    const legacy = typeof version === 'string' && /^4\.\d+(?:\.\d+)?(?:-stable(?:-windows)?)?$/.test(version);
    if (!legacy && (!novaVersion(version) || (latest && compare(version, latest.version) >= 0))) return;
    if (typeof notes !== 'string' || !Number.isFinite(Date.parse(releaseDate))) return;
    const row = {version, releaseDate, notes: notes.slice(0, 16384), legacy};
    const tag = `${github}/tag/${legacy ? version : `v${version}`}`;
    if (url === tag || entries.get(version)?.url === tag) row.url = tag;
    entries.set(version, row);
  }
  for (const item of releases) {
    const version = item.tag_name.replace(/^v/, '');
    if (version.startsWith('4.') ? item.tag_name !== version : !latest || item.tag_name !== `v${version}`) continue;
    const body = typeof item.body === 'string' && !item.body.startsWith('**Full Changelog**:') ? item.body : '';
    add({version, releaseDate: item.published_at, notes: body || item.name || '', url: item.html_url});
  }
  // Signed release notes and dates take precedence over the GitHub mirror.
  for (const item of cache?.history ?? []) add(item);
  if (cache?.latest) add(cache.latest);
  // A retained patch describes its target, never the earlier source build.
  for (const {delta, version, architecture} of modules) {
    if (!delta || version !== latest?.version) continue;
    const apk = latest.apks.find(item => item.architecture === architecture);
    if (!apk?.previous?.length) continue;
    const prior = new Set(apk.previous.map(item => item.sha256));
    for (const {targetBase, targetVersion, releaseDate, notes} of delta.patches) {
      if (prior.has(targetBase) && !entries.has(targetVersion) && notes.trim()) {
        add({version: targetVersion, releaseDate, notes});
      }
    }
  }
  return [...entries.values()].sort((a, b) => Date.parse(b.releaseDate) - Date.parse(a.releaseDate)).slice(0, historyLimit);
}

export async function verifiedMirror(path, {size, sha256}) {
  try {
    const stat = await lstat(path);
    if (!stat.isFile() || stat.size !== size) return false;
    const hash = createHash('sha256');
    for await (const chunk of createReadStream(path, {flags: constants.O_RDONLY | constants.O_NOFOLLOW})) hash.update(chunk);
    return hash.digest('hex') === sha256;
  } catch (error) {
    if (error.code === 'ENOENT') return false;
    throw error;
  }
}

export async function verifyDownload(request, {url, size, sha256}, destination) {
  const response = await request(url, {redirect: 'error', headers: {'Accept-Encoding': 'identity'}, signal: AbortSignal.timeout(180_000)});
  if (response.status !== 200 || Number(response.headers.get('content-length')) !== size) {
    await response.body?.cancel();
    throw new Error('Incorrect object size');
  }
  const hash = createHash('sha256');
  let total = 0;
  async function* checked(source) {
    for await (const chunk of source) {
      total += chunk.length;
      check(total <= size, 'Oversized object');
      hash.update(chunk);
      yield chunk;
    }
    check(total === size && hash.digest('hex') === sha256, 'Object does not match signed manifest');
  }
  if (destination) await pipeline(response.body, checked, createWriteStream(destination, {flags: 'wx', mode: 0o644}));
  else for await (const _ of checked(response.body)) { /* Verify without storing a second copy. */ }
}

// Historical installers and patches stay in Nova's immutable object store. Verify
// the exact proxy route used by the browser, streaming each new digest once.
async function publicObject(request, file, known, patch = false) {
  const suffix = patch ? '.patch' : '';
  check(trustedFile(file, suffix), 'Untrusted update host');
  const {sha256, size} = file;
  const url = updateOrigin + stablePath + sha256 + suffix;
  const object = {url, sha256, size};
  await probe(request, patch ? {...object, sourceSize: file.sourceSize, targetSize: file.targetSize} : object,
    patch ? patchMagic : apkMagic, true);
  if (known.get(sha256) !== size) await verifyDownload(request, object);
  return object;
}

// Legacy signed releases predate SDK metadata and were built for Android 7.0+.
const androidVersions = new Map([[24, '7.0'], [25, '7.1'], [26, '8.0'], [27, '8.1'], [28, '9'],
  [29, '10'], [30, '11'], [31, '12'], [32, '12L'], [33, '13'], [34, '14'], [35, '15'], [36, '16'], [37, '17']]);
function requirements({minSdkVersion = 24}) {
  return {minSdkVersion, androidVersion: androidVersions.get(minSdkVersion) ?? null};
}

async function androidDownload(request, core, known) {
  const {architecture, buildNumber, files: [{sha256, size, url}], delta} = core;
  const apk = {architecture, buildNumber, sha256, size, url, ...requirements(core)};
  check(trustedFile(apk), 'Untrusted APK host');
  await probe(request, apk, apkMagic);
  if (!delta) return apk;
  const sources = delta.releases.filter(entry => entry.parts.length === 1 && compare(entry.version, core.version) < 0)
    .sort((a, b) => b.versionCode - a.versionCode);
  apk.previous = [];
  for (const {version, versionCode, updaterVersion = 0, parts: [base]} of sources) {
    const prior = {version, buildNumber: String(versionCode), updaterVersion, sha256: base.sha256, size: base.size};
    const old = await optional('Previous APK', () => publicObject(request, base, known));
    if (old) prior.url = old.url;
    // A local import is one file. Never offer a split member or a chain step.
    const edge = delta.patches.find(item => item.sourceBase === base.sha256 && item.targetBase === sha256 && item.part === 'base');
    if (compatiblePatch(edge, prior, apk)) {
      const patch = await optional('Incremental patch', () => publicObject(request, edge, known, true));
      if (patch) prior.patch = {...patch, path: edge.path, minUpdaterVersion: edge.minUpdaterVersion,
        sourceSha256: edge.sourceSha256, targetSha256: edge.targetSha256};
    }
    apk.previous.push(prior);
  }
  return apk;
}

async function latestRelease(request, modules, releases, cache) {
  const core = modules.filter(item => item.id === 'core' && novaVersion(item.version))
    .sort((a, b) => compare(b.version, a.version));
  const android = core.filter(item => item.distribution === 'apk');
  const ios = core.filter(item => item.platform === 'ios');
  const play = core.find(item => item.distribution === 'play');
  const current = android.find(item => item.version === android[0].version && item.architecture === 'universal') ?? android[0] ?? play ?? ios[0];
  if (!current) return null;
  const {version, releaseDate, notes} = current;
  const candidates = android.filter(item => item.version === version)
    .sort((a, b) => abis.indexOf(a.architecture) - abis.indexOf(b.architecture));
  const known = new Map();
  for (const apk of cache?.latest?.apks ?? []) {
    for (const file of apk.previous ?? []) {
      if (file.url) known.set(file.sha256, file.size);
      if (file.patch) known.set(file.patch.sha256, file.patch.size);
    }
  }
  const downloads = candidates.map(item => optional(item.architecture, () => androidDownload(request, item, known)));
  const [apks, installer, listings, playListing] = await Promise.all([
    Promise.all(downloads),
    optional('Windows installer', () => windows(request, releases, version)),
    Promise.all(ios.map(item => optional('iOS listing', () => iosStore(request, item)))),
    play ? optional('Play listing', () => playStore(request, play)) : null,
  ]);
  const listing = listings.find(item => item?.distribution === 'appstore') ?? listings.find(Boolean);
  return {version, releaseDate, notes, channel: 'stable', ...requirements(current),
    apks: apks.filter(Boolean), windows: installer, ios: listing ?? null, play: playListing};
}

export async function syncReleases(destination, {request = fetch, key = releaseKey} = {}) {
  let cache;
  try {
    cache = JSON.parse(await readFile(destination, 'utf8'));
    check(cache.schema === 1 && Number.isSafeInteger(cache.generation), 'Invalid release cache');
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
  }
  const path = '/updates/manifest?channel=stable';
  let response = await get(request, updateOrigin + path);
  // Older deployments may not have the site proxy yet. A bad signature or a
  // rollback is never a reason to retry verification against another endpoint.
  if ([404, 502, 503, 504].includes(response.status)) {
    await response.body?.cancel();
    response = await get(request, legacyOrigin + path);
  }
  const payload = stableManifest(await bytes(response, maxEnvelope), key);
  check(!cache || payload.generation > cache.generation || (payload.generation === cache.generation &&
    (!cache.manifestDigest || payload.digest === cache.manifestDigest)), 'Stale or conflicting signed manifest');
  const releases = await optional('GitHub Releases', () => publicReleases(request)) ?? [];
  const latest = await latestRelease(request, payload.modules, releases, cache);
  const result = {schema: 1, generation: payload.generation, manifestDigest: payload.digest, checkedAt: new Date().toISOString(),
    latest, world: worldRelease(payload.modules), history: history(cache, releases, latest, payload.modules)};
  const temp = `${destination}.${process.pid}.tmp`;
  try {
    await writeFile(temp, JSON.stringify(result) + '\n', {flag: 'wx', mode: 0o644});
    await rename(temp, destination);
  } finally {
    await rm(temp, {force: true});
  }
  return result;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const file = process.argv[2];
  if (!file) throw new Error('Usage: node releases/sync.mjs /path/to/releases.json');
  try {
    const feed = await syncReleases(file);
    console.log(`Stable: ${feed.latest?.version ?? 'no app release'}; ${feed.history.length} earlier releases`);
  } catch (error) {
    console.error('Release sync failed:', error.message);
    process.exitCode = 1;
  }
}
