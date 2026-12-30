'use strict';

const fs = require('node:fs');
const {join, resolve} = require('node:path');
const {execFileSync, spawn} = require('node:child_process');
const {once} = require('node:events');
const {setTimeout: wait} = require('node:timers/promises');

const project = resolve(__dirname, '../..');
const channelNames = new Set(['stable', 'internal', 'beta', 'nightly']);
const check = (ok, message) => { if (!ok) throw new Error(message); };

function musicEnvironment(mode, channel = 'stable') {
  check(channelNames.has(channel), 'Unknown release channel');
  if (mode === 'debug' || mode === 'profile') return 'development';
  check(mode === 'release', 'Unknown music build type');
  return channel === 'stable' ? 'production' : 'staging';
}

function readConfig(directory, file) {
  const path = join(directory, file);
  if (!fs.existsSync(path)) return {};
  try {
    const json = JSON.parse(fs.readFileSync(path, 'utf8'));
    if (json && typeof json === 'object' && !Array.isArray(json)) return json;
  } catch { /* Never echo a parse error containing credential data. */ }
  throw new Error(`Invalid configuration: ${file}`);
}

function resolveMusic(platform, mode, {env = process.env, directory = project} = {}) {
  check(['android', 'ios', 'windows'].includes(platform), 'Invalid music platform');
  const stage = musicEnvironment(mode, env.NOVA_RELEASE_CHANNEL || 'stable');
  const field = `YOUTUBE_${platform.toUpperCase()}_API_KEY`;
  const qualified = `${field}_${stage.toUpperCase()}`;
  // Explicit build input > environment-specific file > a platform key shared
  // across builds. Old installations used a single Android-only key.
  const pick = source => source[qualified] || source[field] || (platform === 'android' ? source.YOUTUBE_API_KEY : undefined);
  const key = pick(env) || pick(readConfig(directory, `.env.${stage}.json`)) ||
    pick(readConfig(directory, '.env.json')) || pick(readConfig(directory, 'assets/config/keys.json'));
  if (!key && mode !== 'release') return {NOVA_MUSIC_ENV: stage};
  check(typeof key === 'string' && /^AIza[\w-]{35}$/.test(key.trim()), `Missing or malformed ${qualified}`);
  return {NOVA_MUSIC_ENV: stage, YOUTUBE_API_KEY: key.trim()};
}

function prepare(platform, mode, output) {
  const settings = resolveMusic(platform, mode);
  check(output, 'Pass the private build-input filename');
  fs.writeFileSync(output, JSON.stringify(settings), {mode: 0o600, flag: 'wx'});
}

function androidIdentity(apk) {
  const options = {encoding: 'utf8', maxBuffer: 8 * 1024 * 1024, stdio: ['ignore', 'pipe', 'pipe']};
  const signer = execFileSync('apksigner', ['verify', '--print-certs', apk], options);
  const certs = [...signer.matchAll(/^Signer #\d+ certificate SHA-1 digest: ([\da-f]{40})\s*$/gmi)];
  const info = execFileSync('aapt', ['dump', 'badging', apk], options);
  const pkg = /^package: name='([^']+)'/m.exec(info)?.[1];
  check(certs.length === 1 && /^app\.kumaanime(?:\.godot)?$/.test(pkg), 'Missing or ambiguous Android identity');
  return {packageName: pkg, certificate: certs[0][1].toUpperCase(), debug: /^application-debuggable/m.test(info)};
}

async function containsCredential(stream, key) {
  const needle = Buffer.from(key);
  let tail = Buffer.alloc(0), found = false;
  for await (const bytes of stream) {
    if (found) continue;
    const chunk = tail.length ? Buffer.concat([tail, bytes]) : bytes;
    found = chunk.includes(needle);
    tail = chunk.subarray(Math.max(0, chunk.length - needle.length + 1));
  }
  return found;
}

async function checkPayload(file, key, debug) {
  const entries = execFileSync('unzip', ['-Z1', file], {encoding: 'utf8', maxBuffer: 8 * 1024 * 1024}).split('\n');
  const pattern = debug ? /^assets\/flutter_assets\/kernel_blob.bin$/ : /^(?:base\/)?lib\/[\w-]+\/libapp\.so$/;
  const binaries = entries.filter(entry => pattern.test(entry));
  check(binaries.length, 'Flutter payload missing from artifact');
  for (const binary of binaries) {
    const child = spawn('unzip', ['-p', file, binary], {stdio: ['ignore', 'pipe', 'ignore']});
    const [present, [exit]] = await Promise.all([containsCredential(child.stdout, key), once(child, 'close')]);
    check(exit === 0 && present, `YouTube configuration missing from ${binary}`);
  }
  return binaries.length;
}

async function probe(key, identity, request = fetch) {
  const headers = {'X-Goog-Api-Key': key};
  if (identity.certificate) {
    const sha1 = identity.certificate.replaceAll(':', '').trim().toUpperCase();
    check(/^[A-F\d]{40}$/.test(sha1) && identity.packageName, 'Invalid Android signer or package');
    headers['X-Android-Package'] = identity.packageName;
    headers['X-Android-Cert'] = sha1;
  } else if (identity.bundle) {
    check(/^[A-Za-z0-9.-]+$/.test(identity.bundle), 'Invalid iOS bundle identifier');
    headers['X-Ios-Bundle-Identifier'] = identity.bundle;
  } else check(identity.desktop, 'Missing application identity');
  check(/^AIza[\w-]{35}$/.test(key), 'Missing or malformed YouTube client key');
  // Metadata only: no search quota, song names, media URLs or playback.
  const url = new URL('https://youtube.googleapis.com/youtube/v3/videos');
  url.search = new URLSearchParams({part: 'snippet', chart: 'mostPopular', regionCode: 'ID',
    videoCategoryId: '10', fields: 'items(snippet(categoryId))', maxResults: '1'});
  for (let attempt = 0; ; attempt++) {
    let response;
    try {
      response = await request(url, {headers, redirect: 'error', signal: AbortSignal.timeout(10000)});
    } catch {
      if (attempt >= 2) throw new Error('YouTube metadata network unavailable');
    }
    if (response && (attempt >= 2 || ![408, 500, 502, 503, 504].includes(response.status))) {
      const result = await response.json().catch(() => null);
      if (!response.ok) {
        const value = result?.error?.details?.[0]?.reason || result?.error?.errors?.[0]?.reason;
        const reason = typeof value === 'string' && /^[a-z_]{2,80}$/i.test(value) ? value : 'request_failed';
        throw new Error(`YouTube metadata HTTP ${response.status} (${reason})`);
      }
      check(result?.items?.[0]?.snippet?.categoryId === '10', 'YouTube returned no Indonesian music category');
      return;
    }
    await response?.body?.cancel();
    await wait(250 * 2 ** attempt);
  }
}

async function smoke(mode, files) {
  const {YOUTUBE_API_KEY: key, NOVA_MUSIC_ENV: stage} = resolveMusic('android', mode);
  check(files.length && key, 'A configured Android artifact is required');
  const checked = new Set();
  for (const file of files) {
    const play = file.endsWith('.aab');
    const identity = play ? {packageName: 'app.kumaanime', certificate: process.env.NOVA_PLAY_CERT_SHA1} : androidIdentity(file);
    check(!play || identity.certificate, 'Set NOVA_PLAY_CERT_SHA1 to the Play app signing certificate, not the upload key');
    check(Boolean(identity.debug) === (mode === 'debug'), 'Artifact and music build types differ');
    const count = await checkPayload(file, key, identity.debug);
    const id = `${identity.packageName}:${identity.certificate}`;
    if (!checked.has(id)) await probe(key, identity);
    checked.add(id);
    console.log(`Nova Music ${stage}: ${identity.packageName}, ${count} Flutter payload(s), category 10 / ID OK`);
  }
}

async function main([action, platform, mode, ...args]) {
  if (action === 'prepare') return prepare(platform, mode, args[0]);
  if (action === 'smoke' && platform === 'android') return smoke(mode, args);
  if (action === 'smoke' && (platform === 'ios' || platform === 'windows')) {
    const {YOUTUBE_API_KEY: key} = resolveMusic(platform, mode);
    const identity = platform === 'ios' ? {bundle: args[0]} : {desktop: true};
    check(platform !== 'ios' || args[0], 'Missing signed iOS bundle ID');
    await probe(key, identity);
    console.log(`Nova Music ${platform}: category 10 / ID OK`);
    return;
  }
  throw new Error('Expected prepare or smoke, platform, build type and artifact');
}
module.exports = {musicEnvironment, resolveMusic, containsCredential, probe, checkPayload, androidIdentity};
if (require.main === module) main(process.argv.slice(2)).catch(error => {
  console.error(error.message.replace(/AIza[\w-]{35}/g, '[redacted]'));
  process.exitCode = 1;
});
