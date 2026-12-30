'use strict';

const {constants} = require('node:fs');
const {open} = require('node:fs/promises');
const {join} = require('node:path');
const {pipeline} = require('node:stream/promises');
const {channels, compare, digest, maxEnvelope, publicKey, suffixes, verifyManifest, versionParts} = require('./updates-manifest.cjs');

function byteRange(header, size) {
  const match = /^bytes=(\d*)-(\d*)$/i.exec(header);
  if (!match || (!match[1] && !match[2])) return;
  const start = match[1] ? Number(match[1]) : Math.max(0, size - Number(match[2]));
  const end = match[1] && match[2] ? Math.min(size - 1, Number(match[2])) : size - 1;
  if (start <= end) return {start, end};
}

function updateChoice(item, {sourceBase, versionCode, version}) {
  if (version != null && compare(item.version, version) <= 0) return;
  const {delta, ...release} = item;
  if (sourceBase && delta) {
    const source = delta.releases.find(set => set.parts[0].sha256 === sourceBase);
    if (source?.parts.length > 1) {
      const target = delta.releases.find(set => set.version === item.version &&
        set.parts.length === source.parts.length && set.parts.every((part, index) => part.name === source.parts[index].name));
      if (!target || target.versionCode <= source.versionCode) return;
      release.buildNumber = String(target.versionCode);
      release.files = target.parts.map(({name, ...file}) => ({...file, path: name}));
    }
  }
  if (versionCode != null && (item.platform !== 'android' || +release.buildNumber <= +versionCode)) return;
  return release;
}

// These are discovery views. Only /manifest carries the signed installation authority.
function discover(view, query, {channel, generation, publishedAt, modules}, res) {
  const {architecture, distribution, version, versionCode, sourceBase, signerSha256, applicationId, updaterVersion} = query;
  if (Object.values(query).some(value => typeof value !== 'string') ||
      (architecture != null && !Object.hasOwn(suffixes, architecture)) ||
      (distribution != null && !['apk', 'play', 'appstore', 'testflight'].includes(distribution)) ||
      [sourceBase, signerSha256].some(hash => hash != null && !digest.test(hash)) ||
      [versionCode, updaterVersion].some(code => code != null && !/^[1-9]\d{0,9}$/.test(code))) return res.status(400).end();
  if (version != null) {
    try { versionParts(version); } catch { return res.status(400).end(); }
  }
  const result = {channel, generation, publishedAt};
  const matches = modules.filter(item => (architecture == null || architecture === item.architecture ||
    (view === 'check' && item.distribution === 'apk' && item.architecture === 'universal')) &&
    (distribution == null || distribution === item.distribution) &&
    (applicationId == null || (item.platform === 'android' && applicationId === 'app.kumaanime')) &&
    (signerSha256 == null || item.delta?.signerSha256 === signerSha256));
  if (view === 'changelog') {
    result.changelog = matches.map(({id, version, architecture, distribution, notes, releaseDate}) =>
      ({id, version, architecture, distribution, notes, releaseDate}));
    return res.json(result);
  }
  const core = matches.filter(item => item.id === 'core');
  if (view === 'latest') {
    result.modules = core.map(({delta, ...release}) => release);
  } else if (view === 'check') {
    const split = sourceBase && core.find(item => item.delta?.releases.some(set =>
      set.parts.length > 1 && set.parts[0].sha256 === sourceBase));
    result.modules = (split ? [split] : core).map(item => updateChoice(item, query)).filter(Boolean);
    if (architecture && result.modules.some(item => item.distribution === 'apk' && item.architecture === architecture)) {
      result.modules = result.modules.filter(item => item.distribution !== 'apk' || item.architecture === architecture);
    }
  }
  if (view !== 'latest') {
    result.patches = [];
    for (const item of core) {
      const {delta} = item;
      if (!delta || (architecture != null && item.architecture !== architecture)) continue;
      const support = new Map(delta.releases.map(set => [set.parts[0].sha256, set.updaterVersion]));
      for (const patch of delta.patches) {
        // Legacy manifests did not attest that the installed APK has a decoder.
        const available = support.get(patch.sourceBase) ?? Number(updaterVersion ?? 0);
        if (available >= patch.minUpdaterVersion && (sourceBase == null || patch.sourceBase === sourceBase) &&
            (version == null || version === patch.sourceVersion) &&
            (versionCode == null || +versionCode === patch.sourceVersionCode) &&
            (updaterVersion == null || +updaterVersion >= patch.minUpdaterVersion)) result.patches.push(patch);
      }
    }
  }
  return res.json(result);
}

function mountUpdates(api, authenticate, {
  root = process.env.NOVA_UPDATE_ROOT || '/var/lib/nova/updates',
  pin = process.env.NOVA_UPDATE_PUBLIC_KEY,
  origin = process.env.NOVA_API_BASE_URL,
} = {}) {
  // The update tree belongs to the release account. The gateway never writes it or holds a signing key.
  const key = pin && publicKey(pin);
  const cache = new Map(), pending = new Map();
  const flags = constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK;
  async function snapshot(channel) {
    const file = await open(join(root, channel, 'manifest.json'), flags);
    try {
      const stat = await file.stat();
      if (!stat.isFile() || !stat.size || stat.size > maxEnvelope) throw new Error('Invalid manifest');
      const cached = cache.get(channel);
      const revision = `${stat.dev}:${stat.ino}:${stat.ctimeMs}:${stat.size}`;
      if (cached?.revision === revision) return cached;
      const bytes = await file.readFile();
      const payload = verifyManifest(bytes, channel, key, origin);
      if (cached && payload.generation <= cached.payload.generation && !cached.bytes.equals(bytes)) {
        throw new Error('Stale manifest');
      }
      const objects = new Map();
      for (const {files, delta} of payload.modules) {
        for (const file of files) objects.set(file.sha256, file);
        if (!delta) continue;
        for (const release of delta.releases) {
          for (const file of release.parts) objects.set(file.sha256, file);
        }
        for (const patch of delta.patches) if (!objects.has(patch.sha256)) objects.set(patch.sha256, patch);
      }
      const current = {revision, bytes, payload, objects};
      cache.set(channel, current);
      return current;
    } finally {
      await file.close();
    }
  }
  async function serve(req, res) {
    const {digest: name} = req.params;
    const patch = name?.endsWith('.patch');
    const object = patch ? name.slice(0, -6) : name;
    const channel = name ? req.params.channel : req.query.channel ?? 'stable';
    res.set('Cache-Control', 'private, no-store');
    res.set('X-Content-Type-Options', 'nosniff');
    if (!channels.has(channel) || (name && !digest.test(object))) return res.status(400).end();
    if (!key) return res.status(503).end();
    if (channel === 'internal') {
      const claims = await authenticate(req);
      if (claims.novaInternal !== true) return res.status(403).end();
    }
    let file;
    try {
      if (!pending.has(channel)) pending.set(channel, snapshot(channel).finally(() => pending.delete(channel)));
      const current = await pending.get(channel);
      if (!object) {
        const view = req.route.path.slice('/v2/updates/'.length);
        return view === 'manifest' ? res.type('application/json').send(current.bytes) :
          discover(view, req.query, current.payload, res);
      }
      const record = current.objects.get(object);
      if (!record || patch !== record.url.endsWith('.patch')) return res.status(404).end();
      file = await open(join(root, channel, 'objects', object), flags);
      const stat = await file.stat();
      const {size} = stat;
      if (!stat.isFile() || record.size !== size) return res.status(503).end();
      const etag = `"${object}"`;
      res.set({'ETag': etag, 'Accept-Ranges': 'bytes', 'Content-Type': 'application/octet-stream'});
      let range;
      if (req.headers.range && (!req.headers['if-range'] || req.headers['if-range'] === etag)) {
        range = byteRange(req.headers.range, size);
        if (!range) return res.status(416).set('Content-Range', `bytes */${size}`).end();
        res.status(206).set('Content-Range', `bytes ${range.start}-${range.end}/${size}`);
      }
      if (patch) res.set('Content-Disposition', `attachment; filename="${record.path}"`);
      if (channel !== 'internal') res.set('Cache-Control', 'public, max-age=31536000, immutable, no-transform');
      res.set('Content-Length', String(range ? range.end - range.start + 1 : size));
      if (req.method === 'HEAD') return res.end();
      await pipeline(file.createReadStream(range), res);
    } catch (error) {
      if (res.destroyed) return;
      if (error.code === 'ENOENT' || error.code === 'ELOOP') return res.status(404).end();
      if (res.headersSent) return res.destroy();
      console.error('nova_updates_unavailable', error.code ?? error.name);
      res.status(503).end();
    } finally {
      await file?.close();
    }
  }
  for (const route of ['manifest', 'latest', 'check', 'patches', 'changelog', 'files/:channel/:digest']) {
    api.get(`/v2/updates/${route}`, serve);
  }
}

module.exports = {mountUpdates};
