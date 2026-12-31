'use strict';

const {realpath} = require('node:fs/promises');
const {join} = require('node:path');
const {registeredStickers, greetingMetadata} = require('../functions/lib/src/nchat/greetings.js');

const prefix = '/v2/stickers/art';
const assets = new Map();
for (const {stickerId, packId, version, fileName} of registeredStickers) {
  for (const ext of ['webp', 'png']) {
    const name = `${stickerId}.${ext}`;
    assets.set(`${prefix}/${name}`, {
      path: join(packId, `v${version}`, `${fileName}.${ext}`),
      headers: {
        'Content-Type': `image/${ext}`,
        'Cache-Control': 'public, max-age=31536000, immutable, no-transform',
        'ETag': `"${name}"`,
      },
    });
  }
}

function mountStickerAssets(api, {root = process.env.NOVA_STICKER_ROOT || join(__dirname, '../assets/stickers')} = {}) {
  let directory;
  const manifest = JSON.stringify({version: 1, stickers: registeredStickers.map(({stickerId}) => ({
    type: 'sticker', ...greetingMetadata(stickerId), image: `art/${stickerId}.webp`, thumbnail: `art/${stickerId}.png`,
  }))});
  api.get('/v2/stickers/manifest.json', (_req, res) => {
    res.set('Cache-Control', 'public, max-age=300, must-revalidate').type('json').send(manifest);
  });
  api.use(prefix, async (req, res) => {
    if (req.originalUrl.includes('?')) return res.status(400).end();
    const asset = assets.get(req.originalUrl);
    if (!asset) return res.status(404).end();
    if (req.method !== 'GET' && req.method !== 'HEAD') return res.set('Allow', 'GET, HEAD').status(405).end();

    let file;
    try {
      directory ??= await realpath(root);
      file = join(directory, asset.path);
      if (await realpath(file) !== file) return res.status(404).end();
    } catch (error) {
      return res.status(['ENOENT', 'ENOTDIR', 'ELOOP'].includes(error.code) ? 404 : 503).end();
    }

    res.sendFile(file, {headers: asset.headers}, error => {
      if (!error || res.destroyed) return;
      if (res.headersSent) return res.destroy();
      // sendFile sets representation headers before evaluating preconditions and ranges.
      res.set('Cache-Control', 'no-store, private');
      for (const header of ['Content-Type', 'Content-Length', 'Last-Modified', 'ETag', 'Accept-Ranges']) {
        res.removeHeader(header);
      }
      if (error.status !== 416) res.removeHeader('Content-Range');
      if (error.code === 'EISDIR') return res.status(404).end();
      res.status(error.status || 503).end();
    });
  });
}

module.exports = {mountStickerAssets};
