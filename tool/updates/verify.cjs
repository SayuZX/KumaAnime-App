'use strict';

const {createHash} = require('node:crypto');
const {createReadStream, constants} = require('node:fs');
const {lstat, readFile} = require('node:fs/promises');
const {join} = require('node:path');
const {parseArgs} = require('node:util');
const {baseUrl, channels, check, maxEnvelope, publicKey, verifyManifest} = require('../../server/updates-manifest.cjs');

const patchMagic = Buffer.from('HDIFFSF20&\0');

async function hash(stream, expectedSize, patch = false) {
  const hash = createHash('sha256');
  let size = 0;
  for await (const bytes of stream) {
    if (patch && size < patchMagic.length) {
      const end = Math.min(size + bytes.length, patchMagic.length);
      check(patchMagic.subarray(size, end).equals(bytes.subarray(0, end - size)), 'Invalid HDiffPatch format');
    }
    size += bytes.length;
    if (expectedSize != null) check(size <= expectedSize, 'Object too large');
    hash.update(bytes);
  }
  check((expectedSize == null || size === expectedSize) && (!patch || size > patchMagic.length), 'Object truncated');
  return {size, sha256: hash.digest('hex')};
}

async function fileHash(path, size, patch = false) {
  check((await lstat(path)).isFile(), 'Expected a regular file');
  return hash(createReadStream(path, {flags: constants.O_RDONLY | constants.O_NOFOLLOW}), size, patch);
}

async function readManifest(path, channel, key, origin) {
  const stat = await lstat(path);
  check(stat.isFile() && stat.size <= maxEnvelope, 'Invalid manifest file');
  const bytes = await readFile(path);
  return {bytes, payload: verifyManifest(bytes, channel, key, origin)};
}

function files(payload) {
  const unique = new Map();
  function add(file) {
    const existing = unique.get(file.url);
    if (existing) check(existing.size === file.size && existing.sha256 === file.sha256, 'Conflicting object identity');
    else unique.set(file.url, file);
  }
  for (const {files, delta} of payload.modules) {
    files.forEach(add);
    if (!delta) continue;
    for (const release of delta.releases) release.parts.forEach(add);
    delta.patches.forEach(add);
  }
  return unique.values();
}

async function download(url, channel, origin) {
  const headers = {'Accept-Encoding': 'identity'};
  if (channel === 'internal') {
    check(url.startsWith(`${origin}/updates/`) && process.env.NOVA_INTERNAL_TOKEN, 'Internal verification requires an authorized Firebase ID token');
    headers.Authorization = `Bearer ${process.env.NOVA_INTERNAL_TOKEN}`;
  }
  const response = await fetch(url, {redirect: 'error', headers, signal: AbortSignal.timeout(600_000)});
  check(response.status === 200, `Update endpoint returned HTTP ${response.status}`);
  return response;
}

async function verifyOnline(release, origin) {
  const {channel} = release.payload;
  const manifest = await download(`${origin}/updates/manifest?channel=${channel}`, channel, origin);
  const expected = createHash('sha256').update(release.bytes).digest('hex');
  check((await hash(manifest.body, release.bytes.length)).sha256 === expected, 'Published manifest differs from signed release');
  for (const {size, url, sha256, path} of files(release.payload)) {
    const object = await download(url, channel, origin);
    const patch = url.endsWith('.patch');
    if (patch) check(object.headers.get('content-disposition') === `attachment; filename="${path}"` &&
      object.headers.get('etag') === `"${sha256}"`, 'Invalid patch download headers');
    check(object.headers.get('accept-ranges') === 'bytes' && (await hash(object.body, size, patch)).sha256 === sha256,
      `Remote object unavailable or corrupt: ${sha256}`);
  }
}

async function verifyLocal(dir, payload) {
  for (const {sha256, size, url} of files(payload)) {
    check((await fileHash(join(dir, 'objects', sha256), size, url.endsWith('.patch'))).sha256 === sha256, `Corrupt object: ${sha256}`);
  }
}

async function main() {
  const {values} = parseArgs({options: {
    root: {type: 'string'}, channel: {type: 'string'}, 'base-url': {type: 'string'}, online: {type: 'boolean'},
  }});
  const {root, channel} = values;
  check(root && channels.has(channel), 'Pass --root and --channel');
  const origin = baseUrl(values['base-url']);
  const dir = join(root, channel);
  const release = await readManifest(join(dir, 'manifest.json'), channel, publicKey(), origin);
  if (values.online) await verifyOnline(release, origin);
  else await verifyLocal(dir, release.payload);
  console.log(JSON.stringify({channel, generation: release.payload.generation, verified: true}));
}

module.exports = {download, fileHash, files, readManifest, verifyLocal, verifyOnline};
if (require.main === module) main().catch(error => { console.error(error.message); process.exitCode = 1; });
