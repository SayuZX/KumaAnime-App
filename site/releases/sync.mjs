import {readFile, rename, rm, writeFile} from 'node:fs/promises';
import {pathToFileURL} from 'node:url';
import manifest from '../../server/updates-manifest.cjs';

const {check, compare, maxEnvelope, publicKey, verifyManifest} = manifest;
const origin = 'https://ai.axiomcreative.xyz/nova-api';
const repo = 'SayuZX/KumaAnime-App';
const github = `https://github.com/${repo}/releases`;
const api = `https://api.github.com/repos/${repo}/releases`;
// Same Ed25519 pin as lib/core/update/verification/update_verifier.dart.
const pin = publicKey('VEAQyQbAki7Ok9N/qnyyoEXQQ/1r1lvLDU53V8pflKE=');
const abis = ['universal', 'arm64-v8a', 'armeabi-v7a', 'x86_64'];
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

// Check only the magic bytes and total length. A 200 HTML error page, expired
// redirect or partial upload must never turn into an installer link.
async function probe(request, file, magic) {
  const headers = {Range: 'bytes=0-3', 'Accept-Encoding': 'identity'};
  let response = await get(request, file.url, headers);
  if (file.url.startsWith(`${github}/download/`) && response.status === 302) {
    await response.body?.cancel();
    const target = new URL(response.headers.get('location'));
    check(target.origin === 'https://release-assets.githubusercontent.com' && !target.username && !target.password,
      'Unexpected GitHub asset host');
    response = await get(request, target.href, headers);
  }
  try {
    check(response.status === 206 && response.headers.get('content-range') === `bytes 0-3/${file.size}`,
      'Invalid artifact range');
    const etag = response.headers.get('etag');
    if (file.sha256 && etag) check(etag === `"${file.sha256}"`, 'Incorrect APK identity');
    const data = await bytes(response, 4);
    check(data.length === 4 && data.subarray(0, magic.length).equals(magic), 'Incorrect artifact format');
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

function history(cache, releases, latest) {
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
  return [...entries.values()].sort((a, b) => Date.parse(b.releaseDate) - Date.parse(a.releaseDate)).slice(0, historyLimit);
}

async function latestRelease(request, modules, releases) {
  const core = modules.filter(item => item.id === 'core' && novaVersion(item.version))
    .sort((a, b) => compare(b.version, a.version));
  const android = core.filter(item => item.distribution === 'apk');
  const ios = core.filter(item => item.platform === 'ios');
  const current = android.find(item => item.version === android[0].version && item.architecture === 'universal') ?? android[0] ?? ios[0];
  if (!current) return null;
  const {version, releaseDate, notes} = current;
  const candidates = android.filter(item => item.version === version)
    .sort((a, b) => abis.indexOf(a.architecture) - abis.indexOf(b.architecture));
  const downloads = candidates.map(({architecture, buildNumber, files: [{sha256, size, url}]}) =>
    optional(architecture, () => {
      check(url === `${origin}/updates/files/stable/${sha256}`, 'Untrusted APK host');
      return probe(request, {architecture, buildNumber, sha256, size, url}, Buffer.from([0x50, 0x4b, 3, 4]));
    }));
  const [apks, installer, listings] = await Promise.all([
    Promise.all(downloads),
    optional('Windows installer', () => windows(request, releases, version)),
    Promise.all(ios.map(item => optional('iOS listing', () => iosStore(request, item)))),
  ]);
  const listing = listings.find(item => item?.distribution === 'appstore') ?? listings.find(Boolean);
  // The signed minimumSupportedVersion is an app update floor, not an OS version.
  // android/app/build.gradle targets minSdkVersion 24 (Android 7.0).
  return {version, releaseDate, notes, channel: 'stable', minSdkVersion: 24, androidVersion: '7.0',
    apks: apks.filter(Boolean), windows: installer, ios: listing ?? null};
}

export async function syncReleases(destination, {request = fetch, key = pin} = {}) {
  let cache;
  try {
    cache = JSON.parse(await readFile(destination, 'utf8'));
    check(cache.schema === 1 && Number.isSafeInteger(cache.generation), 'Invalid release cache');
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
  }
  const response = await get(request, `${origin}/updates/manifest?channel=stable`);
  const payload = verifyManifest(await bytes(response, maxEnvelope), 'stable', key, origin);
  check(!cache || payload.generation >= cache.generation, 'Stale signed manifest');
  const releases = await optional('GitHub Releases', () => publicReleases(request)) ?? [];
  const latest = await latestRelease(request, payload.modules, releases);
  const result = {schema: 1, generation: payload.generation, checkedAt: new Date().toISOString(),
    latest, history: history(cache, releases, latest)};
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
  if (!file) throw new Error('Usage: node site/releases/sync.mjs /path/to/releases.json');
  try {
    const feed = await syncReleases(file);
    console.log(`Stable: ${feed.latest?.version ?? 'no app release'}; ${feed.history.length} earlier releases`);
  } catch (error) {
    console.error('Release sync failed:', error.message);
    process.exitCode = 1;
  }
}
