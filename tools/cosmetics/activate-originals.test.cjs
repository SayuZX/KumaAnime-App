'use strict';
const {test} = require('node:test');
const assert = require('node:assert/strict');
const {createHash} = require('node:crypto');
const {mkdtempSync, mkdirSync, writeFileSync, rmSync, existsSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const {openStore} = require('../../server/nova-store.cjs');
const {inventory, activate, install} = require('./activate-originals.cjs');
const sha = data => createHash('sha256').update(data).digest('hex');
const bytes = new Map();
function media(folder, suffix, data) {
  const sha256 = sha(data);
  const path = `${folder}/${sha256}.${suffix}`;
  bytes.set(path, data);
  return {sha256, path, bytes: data.length};
}
const thumbnail = media('thumbnails', 'webp', 'preview');
const layer = {start: 0, duration: 800, zIndex: 100, loop: false, loopDelay: 0};
const items = [
  {id: 'avatar_blue', slot: 'avatar', thumbnail, motion: media('avatar-decorations', 'png', 'blue')},
  {id: 'effect_sky', slot: 'effect', thumbnail, layers: [
    {...layer, motion: media('profile-effects', 'png', 'sky')},
    {...layer, start: 800, loop: true, motion: media('profile-effects', 'png', 'rain')},
  ]},
];
const data = Buffer.from(JSON.stringify({version: '4', items}));
const pin = sha(data);
const path = `manifests/${pin}.json`;
bytes.set(path, data);
const download = async url => new Response(bytes.get(url.pathname.slice('/cosmetics/'.length)));

test('approval binds every layer, rejects traversal and cannot install over a corrupt object', t => {
  const altered = Buffer.from(data.toString().replace('"start":800', '"start":900'));
  assert.throws(() => inventory(altered, pin), /stale/);
  const unsafe = Buffer.from(data.toString().replace('profile-effects/', '../'));
  assert.throws(() => inventory(unsafe, sha(unsafe)));
  const dir = mkdtempSync(join(tmpdir(), 'nova-release-'));
  t.after(() => rmSync(dir, {recursive: true, force: true}));
  const root = join(dir, 'root'), stage = join(dir, 'stage');
  mkdirSync(root);
  for (const [key, value] of bytes) {
    mkdirSync(join(stage, key.split('/')[0]), {recursive: true});
    writeFileSync(join(stage, key), value);
  }
  const last = items[1].layers[1].motion.path;
  writeFileSync(join(stage, last), 'bad!');
  assert.throws(() => install(stage, root, pin), /mismatch/);
  assert(!existsSync(join(root, path)));
  writeFileSync(join(stage, last), bytes.get(last));
  install(stage, root, pin);
  assert(existsSync(join(root, last)));
  assert(existsSync(join(root, path)));
});

test('activation retains grants and the legacy pin, rejects transformed CDN responses and stale writers', async t => {
  const db = openStore(':memory:');
  t.after(() => db.terminate());
  const ref = db.doc('app_config/avatar_decorations');
  const grant = {access: 'achievement', grantId: 'individual'};
  const previous = sha('legacy');
  await ref.set({items: {effect_sky: grant}, membershipSource: 'nova-api', enabled: true,
    cdnBaseUrl: 'https://cdn.example.test', catalogSha256: previous});
  await assert.rejects(activate(db, pin, previous, url => url.pathname.endsWith('.png') ?
    new Response('wrong') : download(url)), /transformed/);
  assert.equal((await ref.get()).get('originalsSha256'), undefined);
  await activate(db, pin, previous, download);
  const config = (await ref.get()).data();
  assert.deepEqual(config.items, {effect_sky: grant, avatar_blue: {access:'premium'}});
  assert.equal(config.catalogSha256, previous);
  assert.equal(config.originalsSha256, pin);
  await assert.rejects(activate(db, pin, previous, download), /Another release/);
});
