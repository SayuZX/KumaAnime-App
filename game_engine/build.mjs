import { build } from 'esbuild';
import { createServer } from 'node:http';
import { mkdir, readFile, copyFile, rm, writeFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { gzipSync } from 'node:zlib';
import { tsImport } from 'tsx/esm/api';

const { tileSize, radius, side, routes, heights, roads } = await tsImport('./src/world/heightmap.ts', import.meta.url);
const { regions, spawn, roofs, contacts, idle } = await tsImport('./src/world/data.ts', import.meta.url);
const { extent } = await tsImport('./src/world/atlas.ts', import.meta.url);
const { packPlanes } = await tsImport('./src/renderer/planes.ts', import.meta.url);
const { paths, models } = await tsImport('./src/bridge/resources.ts', import.meta.url);
const { terrainSize } = await tsImport('./src/shaders/brush.ts', import.meta.url);
const preview = process.argv.includes('--serve');
const out = resolve(preview ? '../build/nova-preview' : '../assets/nova_world');
const stage = resolve('../build/nova-resources');
const notes = {
  world: 'Atlas Nova World, titik awal dan palet warna.',
  'world.maps': 'Jalur perjalanan, ketinggian tanah dan medan tumbukan.',
  'world.assets': 'Model pendamping dan tunggangan.',
  'world.characters': 'Model karakter dan variasi jarak pandang.',
  'world.environment': 'Pepohonan, vegetasi, batu dan bentang alam.',
  'world.buildings': 'Gedung kota, permukiman dan balai klan.',
  'world.regions': 'Bentang wilayah tambahan, perkemahan dan tambang.',
  'world.monsters': 'Model dan kerangka bos arena.',
  'world.equipment': 'Model senjata dan perlengkapan karakter.',
  'world.audio': 'Profil suara langkah untuk setiap permukaan.',
  'world.animations': 'Gerak napas, kedipan dan kain karakter.',
  'world.textures': 'Tekstur medan dan kuas dengan mipmap standar.',
  'world.hd': 'Detail tekstur medan resolusi tinggi.',
};
const required = Object.keys(notes).filter((id) => id !== 'world.hd');
const catalog = Object.entries(notes).map(([id, notes]) => ({
  id, notes, major: 1, minor: 0, required: required.includes(id),
  dependencies: id === 'world' ? required.slice(1) : id === 'world.hd' ? ['world.textures'] : [],
}));
// Never clear staging for unrelated modules. Remove obsolete files only in the
// World-owned directories so a rebuild can't publish a retired resource.
for (const { id } of catalog) {
  const destination = resolve(stage, id);
  await rm(destination, { recursive: true, force: true });
  await mkdir(destination, { recursive: true });
}
const write = (path, bytes) => writeFile(resolve(stage, path), bytes);
const gzip = (bytes) => gzipSync(bytes, { level: 9 });
const terrain = await readFile('assets/textures/terrain.astc');
await Promise.all([
  write(paths.atlas, JSON.stringify({ schema: 1, regions, spawn, roofs })),
  write(paths.contacts, JSON.stringify(contacts)),
  write(paths.idle, JSON.stringify(idle)),
  write(paths.routes, JSON.stringify(routes)),
  write(paths.heights, gzip(packPlanes(new Uint8Array(heights.buffer), 4, true))),
  write(paths.roads, gzip(roads)),
  write(paths.brush, await readFile('assets/textures/brush.astc')),
  write(paths.detail, terrain.subarray(0, terrainSize ** 2)),
  write(paths.terrain, terrain.subarray(terrainSize ** 2)),
  ...Object.entries(models).map(async ([name, path]) => write(path, gzip(await readFile(`assets/models/${name}.glb`)))),
]);
await write('catalog.json', JSON.stringify(catalog, null, 2) + '\n');
if (process.argv.includes('--resources-only')) process.exit(0);

// Compile only the ABI (region IDs, grid dimensions) and the local readers.
// The generated IIFE contains the entire executable, including Three and Rapier.
const externalData = {
  name: 'nova-world-data',
  setup(builder) {
    builder.onLoad({ filter: /\/world\/heightmap\.ts$/ }, () => ({
      resolveDir: process.cwd(),
      contents: `
        import { resources, readMap } from './src/bridge/resources';
        export const tileSize = ${tileSize}, radius = ${radius}, side = ${side};
        export const { heights, roads, routes } = readMap(resources, side);
      `,
    }));
    builder.onLoad({ filter: /\/world\/data\.ts$/ }, () => ({
      resolveDir: process.cwd(),
      contents: `
        import { resources, profiles, readAtlas } from './src/bridge/resources';
        export const { contacts, idle } = profiles;
        export const { regions, spawn, roofs } = readAtlas(resources, ${JSON.stringify(Object.keys(regions))}, ${extent});
      `,
    }));
  },
};
await mkdir(out, { recursive: true });
await build({
  entryPoints: { game: 'src/index.ts', style: 'src/ui/style.css' },
  outdir: out,
  plugins: [externalData],
  define: { NOVA_PREVIEW: JSON.stringify(preview) },
  loader: { '.woff2': 'dataurl' },
  bundle: true,
  format: 'iife',
  minify: true,
  legalComments: 'inline',
  target: ['chrome105', 'safari16'],
  logLevel: 'info',
});
await copyFile('index.html', `${out}/index.html`);
const licenses = {
  'Three.js': 'node_modules/three/LICENSE',
  fflate: 'node_modules/fflate/LICENSE',
  'Rapier 3D / Dimforge': 'art/Apache-2.0.txt',
  Hugeicons: 'node_modules/@hugeicons/core-free-icons/LICENSE.md',
  Lora: 'node_modules/@fontsource/lora/LICENSE',
  Nunito: 'node_modules/@fontsource/nunito/LICENSE',
};
const notices = await Promise.all(
  Object.entries(licenses).map(async ([name, path]) => `${name}\n${await readFile(path, 'utf8')}`),
);
await writeFile(`${out}/licenses.txt`, notices.join('\n\n'));
if (preview) {
  const types = {
    'index.html': 'text/html',
    'game.js': 'text/javascript',
    'style.css': 'text/css',
    'licenses.txt': 'text/plain',
  };
  const previews = new Set(Object.values(paths).map((path) => `resources/${path}`));
  createServer(async (req, res) => {
    const file = new URL(req.url, 'http://localhost').pathname.slice(1) || 'index.html';
    res.setHeader('Cache-Control', 'no-store');
    if (previews.has(file)) {
      res.setHeader('Content-Type', 'application/octet-stream');
      return res.end(await readFile(resolve(stage, file.slice('resources/'.length))));
    }
    if (!Object.hasOwn(types, file)) return res.writeHead(404).end();
    res.setHeader('Content-Type', `${types[file]}; charset=utf-8`);
    const data = await readFile(`${out}/${file}`);
    res.end(file === 'index.html' ? data.toString().replace('connect-src data:', "connect-src 'self' data:") : data);
  }).listen(Number(process.env.PORT || 4173), '127.0.0.1', () => console.log('Nova World ready'));
}
