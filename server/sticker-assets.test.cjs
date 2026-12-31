'use strict';

const assert = require('node:assert/strict');
const {once} = require('node:events');
const {mkdir, mkdtemp, readFile, rm, symlink} = require('node:fs/promises');
const {createRequire} = require('node:module');
const {tmpdir} = require('node:os');
const {join, resolve} = require('node:path');
const test = require('node:test');
const express = createRequire(resolve(__dirname, '../functions/package.json'))('express');
const {mountStickerAssets} = require('./sticker-assets.cjs');

const root = resolve(__dirname, '../assets/stickers');
const bunny = {wave: 'Bunny-01-Dadah', jump: 'Bunny-02-Lompat', wink: 'Bunny-03-Kedip', peek: 'Bunny-04-Cilukba'};
const wave = 'nchat.bunny.wave.v1.webp';

async function origin(t, directory = root) {
  const api = express();
  api.disable('etag');
  api.enable('case sensitive routing');
  api.enable('strict routing');
  api.use((req, res, next) => {
    res.set({'Cache-Control': 'no-store, private', 'X-Content-Type-Options': 'nosniff'});
    next();
  });
  mountStickerAssets(api, {root: directory});
  const server = api.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => new Promise(done => server.close(done)));
  const base = `http://127.0.0.1:${server.address().port}/v2/stickers/art/`;
  return (path, options) => fetch(base + path, {redirect: 'manual', ...options});
}

function assertAnimatedWebP(bytes) {
  assert.equal(bytes.toString('ascii', 0, 4), 'RIFF');
  assert.equal(bytes.toString('ascii', 8, 16), 'WEBPVP8X');
  assert.equal(bytes[20] & 0x12, 0x12, 'alpha and animation flags');
  let frames = 0, loops;
  for (let pos = 12; pos < bytes.length;) {
    const chunk = bytes.toString('ascii', pos, pos + 4);
    const size = bytes.readUInt32LE(pos + 4);
    if (chunk === 'ANIM') loops = bytes.readUInt16LE(pos + 12);
    if (chunk === 'ANMF') frames++;
    pos += 8 + size + (size & 1);
  }
  assert.equal(loops, 0, 'infinite playback');
  assert.ok(frames > 1, 'multiple animation frames');
}

function assertPublic(response) {
  const cache = response.headers.get('cache-control');
  for (const directive of ['public', 'max-age=31536000', 'immutable', 'no-transform']) {
    assert.ok(cache.split(/,\s*/).includes(directive), directive);
  }
  assert.doesNotMatch(cache, /private|no-store/);
  assert.equal(response.headers.get('x-content-type-options'), 'nosniff');
  assert.equal(response.headers.get('set-cookie'), null);
  assert.equal(response.headers.get('location'), null);
}

async function assertRejected(response, status) {
  assert.equal(response.status, status, response.url);
  assert.equal(response.headers.get('cache-control'), 'no-store, private');
  assert.equal(response.headers.get('location'), null);
  assert.equal(response.headers.get('etag'), null);
  assert.equal(await response.text(), '');
}

test('each versioned manifest entry resolves to one public animation and one still', async t => {
  const get = await origin(t);
  const {version, stickers} = await (await get('../manifest.json')).json();
  assert.equal(version, 1);
  assert.deepEqual(stickers.map(s => s.stickerId).sort(), Object.keys(bunny).map(id => `nchat.bunny.${id}.v1`).sort());
  for (const item of stickers) {
    assert.deepEqual([item.type, item.packId, item.assetVersion, item.format, item.animated], ['sticker', 'bunny', 1, 'webp', true]);
    for (const name of [item.image, item.thumbnail]) {
      const file = await get(`../${name}`, {method: 'HEAD'});
      assert.equal(file.status, 200);
      assertPublic(file);
    }
  }
});

test('the four public Bunny IDs serve original looping WebP and transparent PNG bytes', async t => {
  const get = await origin(t);
  for (const [gesture, fileName] of Object.entries(bunny)) {
    for (const ext of ['webp', 'png']) {
      const response = await get(`nchat.bunny.${gesture}.v1.${ext}`);
      assert.equal(response.status, 200);
      assertPublic(response);
      assert.equal(response.headers.get('content-type'), `image/${ext}`);
      const expected = await readFile(join(root, 'bunny/v1', `${fileName}.${ext}`));
      assert.equal(response.headers.get('content-length'), String(expected.length));
      const bytes = Buffer.from(await response.arrayBuffer());
      assert.ok(bytes.equals(expected), `unexpected bytes for ${gesture}.${ext}`);
      if (ext === 'webp') assertAnimatedWebP(bytes);
      else {
        assert.equal(bytes.toString('hex', 0, 8), '89504e470d0a1a0a');
        assert.equal(bytes[25], 6, 'RGBA PNG');
      }
    }
  }
});

test('HEAD, validation and ranges use the public representation independent of credentials', async t => {
  const get = await origin(t);
  const head = await get(wave, {method: 'HEAD', headers: {Authorization: 'Bearer private-token', Cookie: 'sid=private-token'}});
  assert.equal(head.status, 200);
  assertPublic(head);
  assert.doesNotMatch(JSON.stringify([...head.headers]), /private-token|authorization|cookie/i);
  assert.equal(await head.text(), '');
  const etag = head.headers.get('etag');
  assert.ok(etag);
  const fresh = await get(wave, {headers: {'If-None-Match': etag, 'Cache-Control': 'max-age=0'}});
  assert.equal(fresh.status, 304);
  assertPublic(fresh);
  assert.equal(await fresh.text(), '');
  const part = await get(wave, {headers: {Range: 'bytes=0-3', 'If-Range': etag}});
  assert.equal(part.status, 206);
  assertPublic(part);
  const size = head.headers.get('content-length');
  assert.equal(part.headers.get('content-range'), `bytes 0-3/${size}`);
  assert.equal(await part.text(), 'RIFF');
  const invalid = await get(wave, {headers: {Range: `bytes=${size}-`}});
  assert.equal(invalid.headers.get('content-range'), `bytes */${size}`);
  await assertRejected(invalid, 416);
  await assertRejected(await get(wave, {headers: {'If-Match': '"obsolete"'}}), 412);
});

test('rejects aliases, paths, unknown versions, unsupported formats, query strings and writes', async t => {
  const get = await origin(t);
  for (const path of ['nchat.bunny.unknown.v1.webp', 'nchat.bunny.wave.v2.webp', 'nchat.bunny.wave.v1.gif',
    'Bunny-01-Dadah.png', 'bunny/v1/Bunny-01-Dadah.webp', '%2e%2e%2fserver%2fnchat.cjs',
    'nchat%2ebunny.wave.v1.webp', `${wave}/`, `${wave}%00`, wave.toUpperCase()]) {
    await assertRejected(await get(path), 404);
  }
  await assertRejected(await get(`${wave}?token=private-token`), 400);
  const post = await get(wave, {method: 'POST'});
  assert.equal(post.headers.get('allow'), 'GET, HEAD');
  await assertRejected(post, 405);
});

test('missing files, directories and symlinks in a deployment root never redirect or become public', async t => {
  const dir = await mkdtemp(join(tmpdir(), 'nova-stickers-'));
  t.after(() => rm(dir, {recursive: true, force: true}));
  const get = await origin(t, dir);
  await assertRejected(await get(wave), 404);
  const pack = join(dir, 'bunny/v1');
  await mkdir(join(pack, `${bunny.wave}.webp`), {recursive: true});
  await assertRejected(await get(wave), 404);
  await symlink(__filename, join(pack, `${bunny.peek}.png`));
  await assertRejected(await get('nchat.bunny.peek.v1.png'), 404);
});
