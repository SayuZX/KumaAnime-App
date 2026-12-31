#!/usr/bin/env node
'use strict';
// Run as the webroot owner for install, then as the gateway account for activate.
// The operator approves one exact manifest digest including all layer references.
const {createHash} = require('node:crypto');
const {readFileSync, lstatSync, mkdirSync, linkSync, chmodSync, statfsSync} = require('node:fs');
const {join, resolve} = require('node:path');
const {strict: assert} = require('node:assert');
const sha = data => createHash('sha256').update(data).digest('hex');
const digest = /^[a-f0-9]{64}$/;

function inventory(bytes, approval) {
  assert(digest.test(approval) && sha(bytes) === approval, 'Missing or stale distribution approval');
  const catalog = JSON.parse(bytes);
  assert(catalog.version === '4' && catalog.items.length > 0 && catalog.items.length <= 2500);
  const files = new Map(), ids = new Set();
  function media(ref, folder, suffix) {
    assert(digest.test(ref.sha256) && ref.path === `${folder}/${ref.sha256}.${suffix}`);
    const limit = suffix === 'png' ? 24 << 20 : folder === 'thumbnails' ? 512 << 10 : 8 << 20;
    assert(Number.isSafeInteger(ref.bytes) && ref.bytes > 0 && ref.bytes <= limit);
    if (files.has(ref.path)) assert.equal(files.get(ref.path).bytes, ref.bytes);
    files.set(ref.path, ref);
  }
  for (const row of catalog.items) {
    const {id, slot} = row;
    assert(typeof id === 'string' && /^[a-z0-9][a-z0-9_-]{0,62}$/.test(id) && id !== 'none' && !ids.has(id));
    assert.equal(slot, id.startsWith('effect_') ? 'effect' : id.startsWith('nameplate_') ? 'nameplate' : 'avatar');
    ids.add(id);
    media(row.thumbnail, 'thumbnails', 'webp');
    if (slot !== 'effect') assert(!row.layers);
    if (slot === 'avatar') media(row.motion, 'avatar-decorations', 'png');
    if (slot === 'nameplate') media(row.motion, 'nameplates', 'webp');
    if (slot === 'effect') {
      assert(Array.isArray(row.layers) && row.layers.length >= 1 && row.layers.length <= 8);
      assert(!row.motion && row.layers.reduce((sum, layer) => sum + layer.motion.bytes, 0) <= 32 << 20);
      for (const layer of row.layers) {
        assert(typeof layer.loop === 'boolean' && layer.duration > 0);
        for (const k of ['start', 'duration', 'loopDelay', 'zIndex']) {
          assert(Number.isSafeInteger(layer[k]) && layer[k] >= 0 && layer[k] <= 3600000);
        }
        media(layer.motion, 'profile-effects', 'png');
      }
    }
  }
  return {files, ids};
}

function verified(path, ref) {
  const stat = lstatSync(path, {throwIfNoEntry: false});
  if (!stat) return false;
  assert(stat.isFile() && stat.size === ref.bytes && sha(readFileSync(path)) === ref.sha256,
    `Immutable asset mismatch: ${ref.path}`);
  return true;
}

function install(stage, root, pin) {
  assert(lstatSync(root).isDirectory() && lstatSync(stage).isDirectory());
  assert(digest.test(pin));
  const path = `manifests/${pin}.json`;
  const bytes = readFileSync(join(stage, path));
  const {files, ids} = inventory(bytes, pin);
  files.set(path, {path, bytes: bytes.length, sha256: pin});
  const free = statfsSync(root);
  assert(free.bavail * free.bsize > 8 * 2 ** 30, 'Preserve Nova media reserve');
  const pending = [];
  for (const folder of new Set([...files.keys()].map(name => name.split('/')[0]))) {
    mkdirSync(join(root, folder), {recursive: true});
    assert(lstatSync(join(root, folder)).isDirectory() && lstatSync(join(stage, folder)).isDirectory());
  }
  for (const ref of files.values()) {
    if (verified(join(root, ref.path), ref)) continue;
    assert(verified(join(stage, ref.path), ref), `Missing original: ${ref.path}`);
    pending.push(ref.path);
  }
  // Staging and nginx share a volume. Link, never overwrite, and expose the manifest last.
  for (const name of pending) {
    const source = join(stage, name);
    chmodSync(source, 0o644);
    linkSync(source, join(root, name));
  }
  console.log({items: ids.size, verified: files.size, installed: pending.length, pin});
}

async function activate(db, pin, expected, download = fetch) {
  const ref = db.doc('app_config/avatar_decorations');
  const before = await ref.get();
  const config = before.data();
  assert(config.enabled && config.items && config.membershipSource === 'nova-api');
  assert(digest.test(expected) && (config.originalsSha256 ?? config.catalogSha256) === expected,
    'Another release is active');
  const base = new URL(config.cdnBaseUrl.replace(/\/+$/, '') + '/cosmetics/');
  assert(base.protocol === 'https:' && !base.username && !base.password && !base.search && !base.hash);
  assert(digest.test(pin));
  async function get(name) {
    const res = await download(new URL(name, base), {redirect: 'error', signal: AbortSignal.timeout(60000)});
    assert.equal(res.status, 200, name);
    return Buffer.from(await res.arrayBuffer());
  }
  const {ids, files} = inventory(await get(`manifests/${pin}.json`), pin);
  const checked = new Set();
  for (const [name, item] of files) {
    const folder = name.split('/')[0];
    if (checked.has(folder)) continue;
    assert.equal(sha(await get(name)), item.sha256, `CDN transformed ${name}`);
    checked.add(folder);
  }
  const items = {...config.items};
  let added = 0;
  for (const id of ids) {
    if (Object.hasOwn(items, id)) continue;
    assert(/^(avatar|effect|nameplate)_[a-z0-9_-]+$/.test(id), `Unmapped legacy ID: ${id}`);
    items[id] = {access: 'premium'};
    added++;
  }
  // Subscribers on older app versions keep the v3.1 checksum. A single CAS
  // publishes the new pin and access policies to the live NovaStore stream.
  await ref.update({items, originalsSha256: pin}, {lastUpdateTime: before.updateTime});
  console.log({added, retained: ids.size - added, pin});
}

async function main([action, stage, root, expected]) {
  const pin = process.env.NOVA_ORIGINALS_APPROVED_SHA256;
  if (action === 'install') return install(resolve(stage), resolve(root), pin);
  assert.equal(action, 'activate');
  const {openStore} = require(resolve(stage, 'server/nova-store.cjs'));
  assert(lstatSync(root).isFile());
  const db = openStore(root);
  try { await activate(db, pin, expected); } finally { await db.terminate(); }
}
if (require.main === module) main(process.argv.slice(2)).catch(error => { console.error(error); process.exitCode = 1; });
module.exports = {install, activate, inventory};
