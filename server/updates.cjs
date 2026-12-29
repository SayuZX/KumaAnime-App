'use strict';

const {constants} = require('node:fs');
const {open} = require('node:fs/promises');
const {join} = require('node:path');
const {pipeline} = require('node:stream/promises');
const {channels, digest, maxEnvelope, publicKey, verifyManifest} = require('./updates-manifest.cjs');

function byteRange(header, size) {
  const match = /^bytes=(\d*)-(\d*)$/i.exec(header);
  if (!match || (!match[1] && !match[2])) return;
  const start = match[1] ? Number(match[1]) : Math.max(0, size - Number(match[2]));
  const end = match[1] && match[2] ? Math.min(size - 1, Number(match[2])) : size - 1;
  if (start <= end) return {start, end};
}

function mountUpdates(api, authenticate, {
  root = process.env.NOVA_UPDATE_ROOT || '/var/lib/nova/updates',
  pin = process.env.NOVA_UPDATE_PUBLIC_KEY,
  origin = process.env.NOVA_API_BASE_URL,
} = {}) {
  // The update tree belongs to the release account. The gateway never writes it or holds a signing key.
  const key = pin && publicKey(pin);
  const cache = new Map();
  async function serve(req, res) {
    const object = req.params.digest;
    const channel = object ? req.params.channel : req.query.channel;
    res.set('Cache-Control', 'private, no-store');
    res.set('X-Content-Type-Options', 'nosniff');
    if (!channels.has(channel) || (object && !digest.test(object))) return res.status(400).end();
    if (!key) return res.status(503).end();
    if (channel === 'internal') {
      const claims = await authenticate(req);
      if (claims.novaInternal !== true) return res.status(403).end();
    }
    const filename = object ? join('objects', object) : 'manifest.json';
    let file;
    try {
      file = await open(join(root, channel, filename), constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK);
      const stat = await file.stat();
      const {size} = stat;
      if (!stat.isFile() || !size || (!object && size > maxEnvelope)) return res.status(503).end();
      if (!object) {
        const cached = cache.get(channel);
        const revision = `${stat.dev}:${stat.ino}:${stat.ctimeMs}:${size}`;
        if (cached?.revision === revision) return res.type('application/json').send(cached.bytes);
        const bytes = await file.readFile();
        const payload = verifyManifest(bytes, channel, key, origin);
        if (cached && payload.generation < cached.generation) return res.status(503).end();
        cache.set(channel, {revision, bytes, generation: payload.generation});
        return res.type('application/json').send(bytes);
      }
      const etag = `"${object}"`;
      res.set({'ETag': etag, 'Accept-Ranges': 'bytes', 'Content-Type': 'application/octet-stream'});
      let range;
      if (req.headers.range && (!req.headers['if-range'] || req.headers['if-range'] === etag)) {
        range = byteRange(req.headers.range, size);
        if (!range) return res.status(416).set('Content-Range', `bytes */${size}`).end();
        res.status(206).set('Content-Range', `bytes ${range.start}-${range.end}/${size}`);
      }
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
  api.get('/v2/updates/manifest', serve);
  api.get('/v2/updates/files/:channel/:digest', serve);
}

module.exports = {mountUpdates};
