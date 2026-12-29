'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const {generateKeyPairSync} = require('node:crypto');
const {once} = require('node:events');
const {mkdtemp, mkdir, readFile, rm, writeFile, symlink, copyFile, link} = require('node:fs/promises');
const {createRequire} = require('node:module');
const {tmpdir} = require('node:os');
const {join, resolve} = require('node:path');
const express = createRequire(resolve(__dirname, '../functions/package.json'))('express');
const {mountUpdates} = require('./updates.cjs');
const {publicKey, verifyManifest} = require('./updates-manifest.cjs');
const {stageRelease} = require('../tool/updates/publish.cjs');
const {current, promote} = require('../tool/updates/promote.cjs');
const {verifyLocal} = require('../tool/updates/verify.cjs');

const origin = 'https://nova.example/nova-api';
const floor = '5.0.261229.01';
const app = [{distribution: 'play', storeUrl: 'https://play.google.com/store/apps/details?id=app.kumaanime'},
  {distribution: 'appstore', storeUrl: 'https://apps.apple.com/app/id123456789'},
  {distribution: 'testflight', storeUrl: 'https://testflight.apple.com/join/example'}];

async function fixture(t, channel = 'stable') {
  const temp = await mkdtemp(join(tmpdir(), 'nova-updates-test-'));
  t.after(() => rm(temp, {recursive: true, force: true}));
  const root = join(temp, 'origin'), resources = join(temp, 'build'), dir = join(root, channel);
  const {privateKey: signingKey, publicKey: signingPublic} = generateKeyPairSync('ed25519');
  const pin = Buffer.from(signingPublic.export({format: 'jwk'}).x, 'base64url').toString('base64');
  const key = publicKey(pin);
  const catalog = ['world.maps', 'world.audio', 'world'].map(id => ({id, notes: 'New maps', major: 1, minor: 2,
    required: id !== 'world.audio', dependencies: id === 'world' ? ['world.maps'] : []}));
  for (const {id} of catalog) await mkdir(join(resources, id), {recursive: true});
  const map = join(resources, 'world.maps', 'terrain.bin');
  await writeFile(map, 'abcdefghij');
  await writeFile(join(resources, 'world.audio', 'wind.ogg'), 'wind');
  await writeFile(join(resources, 'catalog.json'), JSON.stringify(catalog));
  const context = {root, channel, key, origin};
  async function stage(seq, changes = {resources}) {
    const stage = await mkdtemp(join(temp, 'stage-'));
    const release = {displayVersion: `5.0.261229.0${seq}`, notes: 'Release notes'};
    await stageRelease({...context, ...changes, stage, floor, release, signingKey});
    return {...context, stage};
  }
  async function start() {
    const api = express();
    mountUpdates(api, async req => ({novaInternal: req.headers.authorization === 'Bearer member' ? true : 'true'}), {root, pin, origin});
    const server = api.listen(0, '127.0.0.1');
    await once(server, 'listening');
    t.after(() => new Promise(done => server.close(done)));
    return (path, headers = {}, method = 'GET') => fetch(`http://127.0.0.1:${server.address().port}/v2/updates/${path}`, {headers, method});
  }
  const live = () => current(dir, channel, key, origin);
  return {dir, key, live, map, resources, stage, start};
}

test('signed snapshots preserve independent app, store and unchanged World modules', async t => {
  const {dir, stage, live, map} = await fixture(t);
  await promote(await stage(1));
  const first = await live();
  await promote(await stage(2, {app}));
  const published = await live();
  const modules = published.payload.modules;
  assert.deepEqual(modules.slice(0, 3), first.payload.modules);
  assert.deepEqual(modules.slice(3).map(entry => entry.buildNumber), ['261229020', '2612.29.2', '2612.29.2']);
  assert.deepEqual(await readFile(join(dir, 'releases', `${first.payload.generation}.json`)), first.bytes);
  await writeFile(map, 'changed');
  await promote(await stage(3));
  const next = (await live()).payload;
  assert.deepEqual(next.modules.slice(3), modules.slice(3));
  assert.deepEqual(next.modules[1], modules[1]);
  assert.equal(next.modules[0].version, '1.2.261229.03');
  assert.deepEqual(next.modules[2].dependencies, {'world.maps': '1.2.261229.03'});
  await verifyLocal(dir, next);
  assert.equal(await readFile(join(dir, 'objects', modules[0].files[0].sha256), 'utf8'), 'abcdefghij');
});

test('invalid signatures, replay, concurrent stale release and corrupted delta cannot replace live files', async t => {
  const {key, stage, live, map} = await fixture(t);
  const initial = await stage(1);
  await promote(initial);
  const {bytes} = await live();
  const tampered = JSON.parse(bytes);
  tampered.payload = Buffer.from('{}').toString('base64');
  assert.throws(() => verifyManifest(JSON.stringify(tampered), 'stable', key), /signature/);
  assert.throws(() => verifyManifest(bytes, 'internal', key), /manifest/);
  assert.throws(() => verifyManifest(bytes, 'stable', generateKeyPairSync('ed25519').publicKey), /signature/);
  await assert.rejects(promote(initial), /Stale/);
  await writeFile(map, 'updated');
  const stale = await stage(2);
  await promote(await stage(3));
  const accepted = await live();
  await assert.rejects(promote(stale), /Stale/);
  await writeFile(map, 'downgrade');
  await assert.rejects(stage(2), /downgrade/);
  const delta = await stage(4);
  const proposed = await current(join(delta.stage, 'stable'), 'stable', key, origin);
  await writeFile(join(delta.stage, 'stable', 'objects', proposed.payload.modules[0].files[0].sha256), 'corrupted');
  await assert.rejects(promote(delta), /Corrupt/);
  assert.deepEqual((await live()).bytes, accepted.bytes);
});

test('a restored older signed manifest cannot be used to advance from a stale snapshot', async t => {
  const {dir, stage, live, map} = await fixture(t);
  await promote(await stage(1));
  const first = await live();
  await writeFile(map, 'new data');
  await promote(await stage(2));
  await rm(join(dir, 'manifest.json'));
  await link(join(dir, 'releases', `${first.payload.generation}.json`), join(dir, 'manifest.json'));
  await assert.rejects(promote(await stage(3)), /rolled back/);
});

test('a higher support floor requires a reason and a critical app release cannot omit it', async t => {
  const {stage} = await fixture(t);
  await promote(await stage(1, {app}));
  await assert.rejects(stage(2, {app: [{...app[0], minimumSupportedVersion: '5.0.261229.02'}]}), /explicit reason/);
  await assert.rejects(stage(2, {app: [{...app[0], critical: true}]}), /mandatory reason/);
});
test('publishing rejects code, symlinks, unauthorized stores and missing approval', async t => {
  const {stage, resources, map} = await fixture(t);
  const code = join(resources, 'world.maps', 'world.js');
  await writeFile(code, 'bad');
  await assert.rejects(stage(1), /Unsafe/);
  await rm(code);
  await symlink(map, join(resources, 'world.maps', 'link.bin'));
  await assert.rejects(stage(2), /Links/);
  await assert.rejects(stage(3, {app: [{distribution: 'play', storeUrl: 'https://other.example/app'}]}), /official store/);
  await mkdir(join(resources, 'effects'));
  await copyFile(map, join(resources, 'effects', 'effect.webp'));
  await writeFile(join(resources, 'catalog.json'), JSON.stringify([{id: 'effects', dependencies: [], required: false, major: 1, minor: 0}]));
  await assert.rejects(stage(4), /redistribution approval/);
});

test('gateway streams exact, open, suffix and conditional ranges; rejects invalid and unknown objects', async t => {
  const {stage, start, dir, live} = await fixture(t);
  await promote(await stage(1));
  const request = await start();
  const {payload, bytes} = await live();
  const manifest = await request('manifest?channel=stable');
  assert.equal(await manifest.text(), bytes.toString());
  const digest = payload.modules[0].files[0].sha256;
  const path = `files/stable/${digest}`;
  const head = await request(path, {}, 'HEAD');
  assert.equal(head.headers.get('content-length'), '10');
  assert.match(head.headers.get('cache-control'), /immutable/);
  const partial = await request(path, {Range: 'bytes=2-5', 'If-Range': `"${digest}"`});
  assert.equal(partial.status, 206);
  assert.equal(partial.headers.get('content-range'), 'bytes 2-5/10');
  assert.equal(await partial.text(), 'cdef');
  assert.equal(await (await request(path, {Range: 'bytes=-3'})).text(), 'hij');
  assert.equal(await (await request(path, {Range: 'bytes=7-'})).text(), 'hij');
  const full = await request(path, {Range: 'bytes=2-', 'If-Range': '"old"'});
  assert.equal(full.status, 200);
  assert.equal(await full.text(), 'abcdefghij');
  for (const range of ['bytes=10-', 'bytes=-0', 'bytes=0-2,4-7', 'bytes=4-2']) {
    const response = await request(path, {Range: range});
    assert.equal(response.status, 416);
    assert.equal(response.headers.get('content-range'), 'bytes */10');
  }
  const alias = 'f'.repeat(64);
  await symlink(join(dir, 'manifest.json'), join(dir, 'objects', alias));
  assert.equal((await request(`files/stable/${alias}`)).status, 404);
  assert.equal((await request('files/stable/bad')).status, 400);
  assert.equal((await request('manifest?channel=stable&channel=internal')).status, 400);
  assert.equal((await request(path, {}, 'POST')).status, 404);
});

test('internal claim gates manifest, GET, HEAD and Range; public digest paths cannot leak private files', async t => {
  const {stage, start, live} = await fixture(t, 'internal');
  await promote(await stage(1));
  const request = await start();
  const digest = (await live()).payload.modules[0].files[0].sha256;
  assert.equal((await request(`files/stable/${digest}`)).status, 404);
  for (const path of ['manifest?channel=internal', `files/internal/${digest}`]) {
    assert.equal((await request(path)).status, 403);
    assert.equal((await request(path, {Range: 'bytes=0-1'}, 'HEAD')).status, 403);
    const granted = await request(path, {Authorization: 'Bearer member'});
    assert.equal(granted.status, 200);
    assert.match(granted.headers.get('cache-control'), /private, no-store/);
    await granted.arrayBuffer();
  }
});
