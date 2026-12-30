import {createHash, generateKeyPairSync, sign} from 'node:crypto';
import {mkdtemp, readFile, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {syncReleases} from '../releases/sync.mjs';
import {legacyOrigin, stablePath, updateOrigin} from '../public/assets/update-files.js';

export const version = '5.0.261229.02';
export const floor = '5.0.261229.01';
export const releaseDate = '2026-12-29T16:00:00Z';
export const generation = Date.parse('2026-12-30T00:00:00Z');

export function apk(architecture = 'universal', hash = 'a', host = legacyOrigin) {
  const sha256 = hash.repeat(64);
  return {id: 'core', distribution: 'apk', platform: 'android', architecture, buildNumber: '1200',
    minimumSupportedVersion: floor, version, minAppVersion: floor, releaseDate, notes: 'Nova changes',
    required: false, dependencies: {}, files: [{path: 'nova.apk', sha256, size: 12345, url: host + stablePath + sha256}]};
}

export async function fixture(t) {
  const dir = await mkdtemp(join(tmpdir(), 'nova-site-release-'));
  const cleanup = () => rm(dir, {recursive: true, force: true});
  t?.after(cleanup);
  const file = join(dir, 'releases.json');
  const {privateKey, publicKey: key} = generateKeyPairSync('ed25519');
  const requests = [];
  const files = new Map();
  function object(bytes, suffix = '') {
    const sha256 = createHash('sha256').update(bytes).digest('hex');
    const url = updateOrigin + stablePath + sha256 + suffix;
    files.set(url, bytes);
    return {size: bytes.length, sha256, url};
  }
  function android({split = false, architecture = 'universal', updaterVersion = 1} = {}) {
    const core = apk(architecture, 'a', updateOrigin);
    const delta = core.delta = {applicationId: 'app.kumaanime', signerSha256: '9'.repeat(64), releases: [], patches: []};
    const names = split ? ['base', 'config.en'] : ['base'];
    function release(version, versionCode) {
      const parts = names.map(name => {
        const bytes = Buffer.alloc(6000);
        bytes.set([0x50, 0x4b, 3, 4]);
        bytes.write(`${architecture}:${version}:${name}`, 4);
        return {name, ...object(bytes)};
      });
      delta.releases.push({version, versionCode, updaterVersion, parts});
      return parts;
    }
    const old = release(floor, 1190);
    const latest = release(version, +core.buildNumber);
    if (split) delta.releases.push({version, versionCode: +core.buildNumber, parts: [{...core.files[0], name: 'base'}]});
    else core.files = [{...latest[0], path: 'nova.apk'}];
    const sourceBase = old[0].sha256, targetBase = latest[0].sha256;
    for (const [index, part] of names.entries()) {
      // HDIFFSF20: replace the first 1200 bytes, copy the remaining 4800.
      const file = object(Buffer.concat([Buffer.from('HDIFFSF20&\0'),
        Buffer.from('ae70ae700108893a00060249308930a540a540', 'hex'),
        files.get(latest[index].url).subarray(0, 1200)]), '.patch');
      const signature = sign(null, Buffer.from(file.sha256, 'hex'), privateKey).toString('base64');
      const extra = split ? `-${part}-${targetBase.slice(0, 8)}` : '';
      delta.patches.push({...file, signature, id: `${sourceBase}:${targetBase}:${part}`, part, sourceBase, targetBase,
        sourceVersion: floor, targetVersion: version, sourceVersionCode: 1190, targetVersionCode: +core.buildNumber,
        sourceSha256: old[index].sha256, targetSha256: latest[index].sha256, sourceSize: old[index].size, targetSize: latest[index].size,
        applicationId: delta.applicationId, signerSha256: delta.signerSha256, channel: 'stable', architecture,
        path: `Nova-${architecture}-${floor}-to-${version}${extra}.patch`, algorithm: 'hdiff-sf20', minUpdaterVersion: 1,
        releaseDate, notes: core.notes});
    }
    return core;
  }
  async function publish(modules, {epoch = generation, releases = [], signer = privateKey, artifact, legacy = false} = {}) {
    const payload = Buffer.from(JSON.stringify({schema: 1, channel: 'stable', generation: epoch,
      publishedAt: new Date(epoch).toISOString(), modules}));
    const signature = sign(null, payload, signer).toString('base64');
    async function request(url, options) {
      requests.push(url);
      if (url === `${updateOrigin}/updates/manifest?channel=stable` && legacy) return new Response(null, {status: 404});
      if (url === `${legacy ? legacyOrigin : updateOrigin}/updates/manifest?channel=stable`) {
        return Response.json({signature, payload: payload.toString('base64')});
      }
      if (url.startsWith('https://api.github.com/repos/SayuZX/KumaAnime-App/releases?')) return Response.json(releases);
      if (artifact) return artifact(url, options);
      const bytes = files.get(url);
      if (!bytes) return new Response(Buffer.from([0x50, 0x4b, 3, 4]), {status: 206, headers: {'content-range': 'bytes 0-3/12345'}});
      const headers = {etag: `"${url.split('/').at(-1).slice(0, 64)}"`};
      if (!options.headers.Range) return new Response(bytes, {headers: {...headers, 'content-length': bytes.length}});
      const end = +options.headers.Range.split('-')[1];
      return new Response(bytes.subarray(0, end + 1), {status: 206, headers: {...headers, 'content-range': `bytes 0-${end}/${bytes.length}`}});
    }
    return syncReleases(file, {request, key});
  }
  return {publish, requests, files, android, cleanup, dir, saved: async () => JSON.parse(await readFile(file, 'utf8'))};
}
