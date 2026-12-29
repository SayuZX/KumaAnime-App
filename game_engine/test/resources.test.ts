import assert from 'node:assert/strict';
import { test } from 'node:test';
import { readFileSync } from 'node:fs';
import { gzipSync } from 'node:zlib';
import { WorldFiles, paths, readAtlas, readMap, readTextures } from '../src/bridge/resources';
import { regions, spawn, roofs } from '../src/world/data';
import { extent } from '../src/world/atlas';
import { heights, roads, routes, side } from '../src/world/heightmap';
import { packPlanes } from '../src/renderer/planes';
import { loadModel } from '../src/renderer/glb';
import { terrainSize } from '../src/shaders/brush';

function file(input: WorldFiles, path: string, bytes: Uint8Array) {
  for (let offset = 0; offset < bytes.length; offset += 96 * 1024) {
    const data = Buffer.from(bytes.subarray(offset, offset + 96 * 1024)).toString('base64');
    input.receive({ type: 'resource', path, offset, size: bytes.length, data });
  }
}
function json(input: WorldFiles, path: string, data: unknown) {
  file(input, path, new TextEncoder().encode(JSON.stringify(data)));
}

test('WebView resources reject unknown files, gaps, repeats and partial data', () => {
  const r = new WorldFiles();
  const chunk = { type: 'resource' as const, path: paths.heights, size: 4, offset: 0, data: 'AAE=' };
  assert.throws(() => r.receive({ ...chunk, path: 'world/game.js' }));
  assert.throws(() => r.receive({ ...chunk, size: 1 << 30 }));
  r.receive(chunk);
  assert.throws(() => r.take(paths.heights));
  assert.throws(() => r.receive(chunk));
  assert.throws(() => r.receive({ ...chunk, offset: 3 }));
  r.receive({ ...chunk, offset: 2, data: 'Av8=' });
  assert.throws(() => r.receive(chunk));
  assert.deepEqual(r.take(paths.heights), Uint8Array.of(0, 1, 2, 255));
});

test('an independent atlas update can rename a destination but not reorder save keys or inject menu HTML', () => {
  const ids = Object.keys(regions);
  const update = (name: string, schema = 1) => {
    const input = new WorldFiles();
    const reversed = Object.fromEntries(Object.entries(regions).reverse());
    json(input, paths.atlas, { schema, roofs, spawn, regions: { ...reversed, city: { x: -3, z: 2, name } } });
    return readAtlas(input, ids, extent);
  };
  const updated = update('Kota Baru');
  assert.deepEqual(Object.keys(updated.regions), ids);
  assert.deepEqual(updated.regions.city, { x: -3, z: 2, name: 'Kota Baru' });
  assert.throws(() => update('Kota Baru', 2));
  assert.throws(() => update('<img src=x onerror=alert(1)>'));
  assert.throws(() => update('" autofocus onfocus=alert(1)'));
});

test('decompressed render and collision data match exactly; truncated or incompatible grids fail', () => {
  const relief = gzipSync(packPlanes(new Uint8Array(heights.buffer), 4, true));
  const input = new WorldFiles();
  json(input, paths.routes, routes);
  file(input, paths.heights, relief);
  file(input, paths.roads, gzipSync(roads));
  const map = readMap(input, side);
  assert.deepEqual(map.routes, routes);
  assert.deepEqual(map.heights, heights);
  assert.deepEqual(map.roads, roads);
  for (const data of [gzipSync(Uint8Array.of(1)), relief.subarray(0, 12), gzipSync(new Uint8Array(heights.byteLength + 4))]) {
    const bad = new WorldFiles();
    json(bad, paths.routes, routes);
    file(bad, paths.heights, data);
    file(bad, paths.roads, gzipSync(roads));
    assert.throws(() => readMap(bad, side));
  }
});

test('HD is optional and adds only the missing highest ASTC mip', () => {
  const brush = readFileSync(new URL('../assets/textures/brush.astc', import.meta.url));
  const terrain = readFileSync(new URL('../assets/textures/terrain.astc', import.meta.url));
  const top = terrainSize ** 2;
  function textures(high: boolean, detail: boolean) {
    const files = new WorldFiles();
    file(files, paths.brush, brush);
    file(files, paths.terrain, terrain.subarray(top));
    if (detail) file(files, paths.detail, terrain.subarray(0, top));
    return readTextures(files, high);
  }
  assert.equal(textures(false, true).detail, undefined);
  assert.equal(textures(true, false).detail, undefined);
  const high = textures(true, true);
  assert.deepEqual(Buffer.concat([high.detail!, high.terrain]), terrain);
});

test('GLB parser refuses external buffers and textual glTF even inside gzip', async () => {
  const bytes = readFileSync(new URL('../assets/models/actors.glb', import.meta.url));
  const end = bytes.readUInt32LE(12) + 20;
  const data = JSON.parse(bytes.subarray(20, end).toString());
  data.buffers[0].uri = 'https://example.invalid/mesh.bin';
  const json = Buffer.from(JSON.stringify(data));
  const modified = Buffer.concat([bytes.subarray(0, 20), json, bytes.subarray(end)]);
  modified.writeUInt32LE(modified.length, 8);
  modified.writeUInt32LE(json.length, 12);
  await assert.rejects(loadModel(gzipSync(modified)), /Model Nova World/);
  await assert.rejects(loadModel(json), /Model Nova World/);
});
