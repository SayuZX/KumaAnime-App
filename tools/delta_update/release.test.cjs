'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {copyFile, mkdir, mkdtemp, readFile, rm, truncate, writeFile} = require('node:fs/promises');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const {fileHash} = require('../../tool/updates/verify.cjs');
const {generate, reconstruct} = require('./patch.cjs');
const {history, inputSets, previousFile} = require('./release.cjs');

async function workspace(t) {
  const dir = await mkdtemp(join(tmpdir(), 'nova-delta-test-'));
  t.after(() => rm(dir, {recursive: true, force: true}));
  return dir;
}

test('truncated, wrong-size and wrong-source patches cannot replace a verified target', async t => {
  const dir = await workspace(t);
  const [source, target, patch, output, wrong, truncated] =
    ['source', 'target', 'update.patch', 'output', 'wrong', 'cut.patch'].map(name => join(dir, name));
  const bytes = Buffer.alloc(512 * 1024, 'Nova release binary');
  await writeFile(source, bytes);
  bytes.write('changed bytes', 275000);
  await writeFile(target, bytes);
  const expected = await fileHash(target);
  const {identity} = await generate(source, target, patch);
  assert.ok(identity.size < expected.size);
  await copyFile(patch, truncated);
  await truncate(truncated, identity.size - 1);
  await assert.rejects(reconstruct(source, truncated, output, target, expected), /nova-apply failed/);
  await assert.rejects(reconstruct(source, patch, output, target, {...expected, size: expected.size + 1}), /nova-apply failed/);
  await reconstruct(source, patch, output, target, expected);
  await writeFile(wrong, Buffer.alloc(bytes.length));
  await assert.rejects(reconstruct(wrong, patch, join(dir, 'rejected'), target, expected), /digest mismatch/);
  await assert.rejects(readFile(join(dir, 'rejected')), {code: 'ENOENT'});
  await assert.rejects(fileHash(patch, identity.size, {sourceSize: bytes.length + 1, targetSize: bytes.length}), /size mismatch/);
  await assert.rejects(fileHash(patch, identity.size, {sourceSize: bytes.length, targetSize: bytes.length + 1}), /size mismatch/);
  await assert.rejects(fileHash(truncated, undefined, true), /stream bounds/);
  await assert.rejects(reconstruct(wrong, patch, output, target, expected), /nova-apply failed/);
  assert.deepEqual(await readFile(output), bytes);
});

test('only retained versions and complete sequential edges survive the catalog window', () => {
  const releases = [1, 2, 3, 4].map(i => ({version: `5.0.261229.0${i}`, parts: [{sha256: String(i)}]}));
  const patches = [{sourceBase: '1', targetBase: '4'}, {sourceBase: '2', targetBase: '3'}, {sourceBase: '3', targetBase: '4'}];
  const old = {delta: {releases: releases.toReversed(), patches}};
  const retained = history(old, 3);
  assert.deepEqual(retained.releases.map(item => item.version), releases.slice(1).toReversed().map(item => item.version));
  assert.deepEqual(retained.patches, patches.slice(1));
  retained.releases[0].updaterVersion = 0;
  assert.equal(old.delta.releases[0].updaterVersion, undefined);
  assert.deepEqual(history(old, 1).patches, patches.slice(1));
  assert.throws(() => history(old, '1.5'), /NOVA_DELTA_PREVIOUS/);
  assert.throws(() => history(old, '9'), /NOVA_DELTA_PREVIOUS/);
});

test('invalid, duplicate and incomplete split sets cannot create ambiguous patch paths', () => {
  const spec = {file: 'universal.apk'}, set = {base: 'base.apk', feature: 'feature.apk', 'config.en': 'en.apk'};
  for (const splits of [null, [{}], [{base: 'base.apk'}], [{base: 'base.apk', '../feature': 'feature.apk'}], [set, set]]) {
    assert.throws(() => inputSets({...spec, splits}), /split|APK/);
  }
  assert.deepEqual(inputSets({...spec, splits: [set]})[1].map(part => part.name), ['base', 'config.en', 'feature']);
});

test('missing local sources cannot trigger fetches outside authorized update roots', async t => {
  const root = await workspace(t), channel = 'stable', origin = 'https://nova.example/api';
  const sha256 = 'a'.repeat(64), size = 3;
  const url = `https://other.invalid/api/updates/files/stable/${sha256}`;
  await assert.rejects(previousFile({size, sha256, url}, {root, channel, origin, host: origin}, root), /Unapproved/);
});

test('a wrong local object under a trusted digest fails closed rather than falling through to a download', async t => {
  const root = await workspace(t), origin = 'https://nova.example/api', channel = 'internal';
  const sha256 = 'a'.repeat(64), size = 3;
  await mkdir(join(root, channel, 'objects'), {recursive: true});
  await writeFile(join(root, channel, 'objects', sha256), 'bad');
  const url = `${origin}/updates/files/${channel}/${sha256}`;
  await assert.rejects(previousFile({size, sha256, url}, {root, channel, origin, host: origin}, root), /checksum/);
});
