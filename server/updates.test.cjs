'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const {createHash, generateKeyPairSync, sign} = require('node:crypto');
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
  return {dir, key, live, map, resources, stage, start, context, signingKey, temp};
}

async function deltaFixture(t, channel = 'stable', updaterVersion = 1) {
  const {context, dir, key, signingKey, start, temp} = await fixture(t, channel);
  const stage = join(temp, 'delta'), source = join(stage, channel);
  const objects = new Map();
  const sha = data => createHash('sha256').update(data).digest('hex');
  function object(bytes, suffix = '') {
    const sha256 = sha(bytes);
    objects.set(sha256, bytes);
    return {size: bytes.length, sha256, url: `${origin}/updates/files/${channel}/${sha256}${suffix}`};
  }
  function release(seq, names) {
    const parts = names.map((name, index) => {
      const bytes = Buffer.alloc(64, name.length);
      bytes[0] = seq + 10 * names.length + index;
      return {name, ...object(bytes)};
    });
    return {version: `5.0.261229.0${seq}`, versionCode: 261229000 + 10 * seq, updaterVersion: 1, parts};
  }
  const singles = [1, 2].map(seq => release(seq, ['base']));
  const splits = [1, 2].map(seq => release(seq, ['base', 'config.en']));
  if (updaterVersion === null) delete singles[0].updaterVersion;
  else singles[0].updaterVersion = updaterVersion;
  const releaseDate = '2026-12-29T03:00:00.000Z';
  const identity = {applicationId: 'app.kumaanime', signerSha256: sha('certificate')};
  function edge([from, to]) {
    const sourceBase = from.parts[0].sha256, targetBase = to.parts[0].sha256;
    return from.parts.map(({name: part, size: sourceSize, sha256: sourceSha256}, i) => {
      const {size: targetSize, sha256: targetSha256} = to.parts[i];
      // Single-stream HDIFFSF20: one changed literal followed by a 63-byte unchanged cover.
      const data = Buffer.concat([Buffer.from('HDIFFSF20&\0'),
        Buffer.from([64, 64, 1, 4, 7, 0, 3, 1, 1, 1, 63, 63, objects.get(targetSha256)[0]])]);
      const file = object(data, '.patch');
      const suffix = to.parts.length === 1 ? '' : `-${part}-${targetBase.slice(0, 8)}`;
      return {...identity, ...file, id: `${sourceBase}:${targetBase}:${part}`, channel, architecture: 'universal',
        algorithm: 'hdiff-sf20', minUpdaterVersion: 1, part, sourceBase, targetBase,
        sourceVersion: from.version, targetVersion: to.version, sourceVersionCode: from.versionCode,
        targetVersionCode: to.versionCode, sourceSize, targetSize, sourceSha256, targetSha256,
        path: `Nova-universal-${from.version}-to-${to.version}${suffix}.patch`, releaseDate, notes: 'New release',
        signature: sign(null, Buffer.from(file.sha256, 'hex'), signingKey).toString('base64')};
    });
  }
  const delta = {...identity, releases: [...singles, ...splits], patches: [...edge(singles), ...edge(splits)]};
  const {version, versionCode, parts} = singles[1];
  const core = {id: 'core', platform: 'android', distribution: 'apk', architecture: 'universal', version,
    buildNumber: String(versionCode), minAppVersion: floor, minimumSupportedVersion: floor, required: false,
    dependencies: {}, files: [{path: 'nova.apk', ...parts[0]}], notes: 'New release', releaseDate, delta};
  function envelope(entry) {
    const bytes = Buffer.from(JSON.stringify({schema: 1, channel, publishedAt: releaseDate, generation: Date.parse(releaseDate),
      previousDigest: null, previousGeneration: 0, modules: [entry]}));
    return JSON.stringify({payload: bytes.toString('base64'), signature: sign(null, bytes, signingKey).toString('base64')});
  }
  await mkdir(join(source, 'objects'), {recursive: true});
  for (const [digest, bytes] of objects) await writeFile(join(source, 'objects', digest), bytes);
  await writeFile(join(source, 'manifest.json'), envelope(core));
  return {core, dir, objects, source, start, publish: () => promote({...context, stage}),
    verify: entry => verifyManifest(envelope(entry), channel, key, origin)};
}

test('signed delta rejects invalid part identities, cross-channel objects and incomplete split edges', async t => {
  const {core, verify} = await deltaFixture(t, 'internal');
  const {delta, ...legacy} = core;
  assert.deepEqual(verify(legacy).modules, [legacy]);
  assert.deepEqual(verify(core).modules, [core]);
  assert.throws(() => verify({...core, ...app[0], files: []}), /delta module/);
  for (const change of [
    d => { d.patches[0].signature = d.patches[1].signature; },
    d => { d.patches[0].sourceSha256 = d.patches[0].targetSha256; },
    d => { d.patches[0].sourceVersionCode++; },
    d => { d.patches[0].architecture = 'arm64-v8a'; },
    d => { d.patches[0].path = '../release.patch'; },
    d => { d.patches[0].url = d.patches[0].url.slice(0, -6); },
    d => { d.patches[0].url = d.patches[0].url.replace(origin, 'https://other.example'); },
    d => { d.patches[0].sourceBase = d.releases[2].parts[0].sha256; },
    d => { d.patches[2].minUpdaterVersion++; },
    d => { d.patches.pop(); },
    d => { d.patches.push({...d.patches[0], path: 'duplicate.patch'}); },
    d => { d.releases[2].parts.reverse(); },
    d => { d.releases[1].versionCode++; },
    d => { d.releases[0].updaterVersion = -1; },
    d => { d.releases[0].parts[0].url = d.releases[0].parts[0].url.replace(origin, 'https://other.example'); },
  ]) {
    const candidate = structuredClone(delta);
    change(candidate);
    assert.throws(() => verify({...core, delta: candidate}), String(change));
  }
});

test('a complete signed patch stays eligible even when most bytes change', async t => {
  const {core, verify} = await deltaFixture(t);
  const patch = core.delta.patches[0];
  patch.size = Math.ceil(patch.targetSize * 0.95);
  assert.equal(verify(core).modules[0].delta.patches[0].size, patch.size);
});

test('promotion and local checks cover previous split APKs and every patch before distribution', async t => {
  const {core, dir, source, publish, verify, objects} = await deltaFixture(t);
  const digest = core.delta.patches.at(-1).sha256;
  const path = join(source, 'objects', digest);
  await writeFile(path, Buffer.alloc(objects.get(digest).length));
  await assert.rejects(verifyLocal(source, verify(core)), /Invalid HDiffPatch format/);
  await assert.rejects(publish(), /Invalid HDiffPatch format/);
  await assert.rejects(readFile(join(dir, 'manifest.json')), {code: 'ENOENT'});
  await writeFile(path, objects.get(digest));
  await publish();
  const payload = verify(core);
  await verifyLocal(dir, payload);
  await rm(join(dir, 'objects', core.delta.releases[2].parts[1].sha256));
  await assert.rejects(verifyLocal(dir, payload), {code: 'ENOENT'});
});

test('discovery filters exact source identities and patch downloads use signed names and byte ranges', async t => {
  const {core, publish, start, objects} = await deltaFixture(t);
  await publish();
  const request = await start();
  const [patch, ...split] = core.delta.patches;
  const query = `architecture=universal&version=${floor}&versionCode=${patch.sourceVersionCode}&sourceBase=${patch.sourceBase}`;
  const check = await (await request(`check?${query}`)).json();
  assert.deepEqual(check.patches, [patch]);
  assert.equal(check.modules[0].version, core.version);
  assert.deepEqual((await (await request(`patches?sourceBase=${split[0].sourceBase}`)).json()).patches, split);
  const cluster = await (await request(`check?sourceBase=${split[0].sourceBase}`)).json();
  assert.deepEqual(cluster.modules[0].files.map(file => file.path), ['base', 'config.en']);
  assert.deepEqual(cluster.modules[0].files.map(file => file.sha256), split.map(part => part.targetSha256));
  const fallback = await (await request(`check?architecture=arm64-v8a&version=${floor}`)).json();
  assert.equal(fallback.modules[0].architecture, 'universal');
  assert.deepEqual(fallback.patches, []);
  for (const filter of ['signerSha256=' + 'f'.repeat(64), 'distribution=play', 'applicationId=other']) {
    assert.deepEqual((await (await request(`patches?${query}&${filter}`)).json()).patches, []);
    assert.deepEqual((await (await request(`check?${query}&${filter}`)).json()).modules, []);
  }
  assert.equal((await request('check?version=bad')).status, 400);
  assert.equal((await (await request('latest')).json()).modules[0].files[0].sha256, patch.targetSha256);
  assert.equal((await (await request('changelog')).json()).changelog[0].notes, core.notes);
  const path = `files/stable/${patch.sha256}.patch`;
  const response = await request(path, {Range: 'bytes=4-', 'If-Range': `"${patch.sha256}"`});
  assert.equal(response.status, 206);
  assert.equal(response.headers.get('content-disposition'), `attachment; filename="${patch.path}"`);
  assert.match(response.headers.get('cache-control'), /immutable/);
  assert.deepEqual(Buffer.from(await response.arrayBuffer()), objects.get(patch.sha256).subarray(4));
  assert.equal((await request(path.slice(0, -6))).status, 404);
  assert.equal((await request(`files/stable/${patch.targetSha256}.patch`)).status, 404);
});

test('legacy release discovery requires a decoder and keeps a signed full installer available', async t => {
  for (const support of [null, 0]) {
    const {core, publish, start} = await deltaFixture(t, 'stable', support);
    await publish();
    const request = await start();
    const [patch] = core.delta.patches;
    const query = `sourceBase=${patch.sourceBase}&versionCode=${patch.sourceVersionCode}`;
    const result = await (await request(`check?${query}`)).json();
    assert.deepEqual(result.patches, []);
    assert.equal(result.modules[0].files[0].sha256, patch.targetSha256);
    const declared = await (await request(`check?${query}&updaterVersion=1`)).json();
    assert.deepEqual(declared.patches, support === null ? [patch] : []);
  }
});

test('private patch bytes and discovery views require an internal claim and never allow CDN storage', async t => {
  const {core, publish, start} = await deltaFixture(t, 'internal');
  await publish();
  const request = await start();
  for (const path of ['check', 'latest', 'patches', 'changelog'].map(name => `${name}?channel=internal`)
    .concat(`files/internal/${core.delta.patches[0].sha256}.patch`)) {
    assert.equal((await request(path, {Range: 'bytes=0-1'}, 'HEAD')).status, 403);
    const response = await request(path, {Authorization: 'Bearer member'});
    assert.equal(response.status, 200);
    assert.equal(response.headers.get('cache-control'), 'private, no-store');
    await response.arrayBuffer();
  }
});

test('the dated stable app notes reach signed clients and changelog without replacing World notes', async t => {
  const {context, signingKey, stage, start, live, temp} = await fixture(t);
  await promote(await stage(1));
  const world = (await live()).payload.modules;
  const notes = async name => (await readFile(resolve(__dirname, `../assets/release_notes/stable/${name}.txt`), 'utf8')).trim();
  const day = await notes('5.0.270101');
  const request = await start();
  for (const [displayVersion, expected] of [
    ['5.0.270101.01', day], ['5.0.270101.02', day],
    ['5.0.270101.06', await notes('5.0.270101.06')],
    ['5.0.270101.07', await notes('5.0.270101.07')],
  ]) {
    const target = {...context, stage: join(temp, displayVersion)};
    await stageRelease({...target, signingKey, app, floor, release: {displayVersion}});
    await promote(target);
    const {modules} = (await live()).payload;
    assert.deepEqual(modules.slice(0, world.length), world);
    const [listing] = (await (await request('changelog?channel=stable&distribution=play')).json()).changelog;
    assert.equal(listing.version, displayVersion);
    assert.equal(listing.notes, expected);
    assert.ok(modules.filter(m => m.id === 'core').every(m => m.notes === expected));
  }
});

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
  const orphan = createHash('sha256').update('unpublished').digest('hex');
  await writeFile(join(dir, 'objects', orphan), 'unpublished');
  assert.equal((await request(`files/stable/${orphan}`)).status, 404);
  const signed = join(dir, 'objects', digest);
  await rm(signed);
  await writeFile(signed, 'truncated');
  assert.equal((await request(path, {Range: 'bytes=0-1'})).status, 503);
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
