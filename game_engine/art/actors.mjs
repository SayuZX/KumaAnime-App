import { mkdirSync, writeFileSync } from 'node:fs';
import { GLTFExporter } from 'three/addons/exporters/GLTFExporter.js';
import { aira } from './actorAira.mjs';
import { BufferGeometry, Mesh, SkinnedMesh, Uint16BufferAttribute } from 'three';
import { MeshoptSimplifier } from 'meshoptimizer';
import { boss } from './actorSpirits.mjs';
import { Sculpt, ink, gold, sides } from './actorSculpt.mjs';
import { pet, mount } from './actorCompanions.mjs';

// GLTFExporter uses FileReader to assemble its binary chunks in browsers.
globalThis.FileReader ??= class {
  async readAsArrayBuffer(blob) {
    this.result = await blob.arrayBuffer();
    this.onloadend();
  }
};
// Static pieces share the character dye slots. Their local -Z axis follows
// Aira's sword socket; only the selected shape is attached to the hand.
function weapon(name) {
  const m = new Sculpt(name);
  const gem = 'gem:1:1.25',
    edge = 'blade:1:.32';
  m.bone('grip', null, 0, 0, 0);
  const shape = (paint, rows) => m.sweep('grip', paint, rows, 8);
  const rod = (z0, z1, radius, paint) =>
    shape(paint, [
      [0, 0, z0, radius],
      [0, 0, z1, radius],
    ]);
  if (name === 'bow') {
    shape(ink, [
      [0, -0.19, 0, 0.023],
      [0, 0.19, 0, 0.023],
    ]);
    for (const s of sides) {
      shape(gold, [
        [0, s * 0.12, 0, 0.027],
        [0, s * 0.22, -0.058, 0.039, 0.064],
        [0, s * 0.36, -0.081, 0.029, 0.049, 'coat'],
        [0, s * 0.56, 0.018, 0.021, 0.037, edge],
        [0, s * 0.73, 0.21, 0.015, 0.026],
        [0, s * 0.82, 0.186, 0.002],
      ]);
      m.line('grip', gem, 0.008, [
        [0, s * 0.16, -0.052],
        [0, s * 0.34, -0.137],
        [0, s * 0.52, -0.058],
      ]);
      m.jewel('grip', gem, 0, s * 0.24, -0.127, 0.024, 0.056, 0.026);
    }
    m.line('grip', 'blade:1:.64', 0.004, [
      [0, -0.73, 0.21],
      [0, 0.73, 0.21],
    ]);
  } else {
    const large = name === 'greatsword';
    const butt = large ? 0.32 : 0.73;
    rod(butt, large ? -0.19 : -1, 0.024, ink);
    for (const z of [butt, 0.13, -0.13, large ? -0.18 : -0.93]) rod(z, z - 0.042, 0.034, gold);
    m.jewel('grip', gem, 0, 0, butt, 0.034, 0.036, 0.054);
    if (large) {
      shape('blade', [
        [0, 0, -0.15, 0.092, 0.043, gold],
        [0, 0, -0.27, 0.166, 0.057, 'coat'],
        [0, 0, -0.44, 0.114, 0.048],
        [0, 0, -1.08, 0.129, 0.038, edge],
        [0, 0, -1.38, 0.002, 0.002],
      ]);
      for (const s of sides) {
        m.line('grip', gold, 0.031, [
          [0, 0, -0.16],
          [s * 0.17, 0, -0.15],
          [s * 0.245, 0, -0.255, 0.002],
        ]);
        m.line('grip', gem, 0.014, [
          [0, s * 0.058, -0.27],
          [0, s * 0.048, -0.44],
          [0, s * 0.037, -1.09, 0.004],
        ]);
      }
    } else if (name === 'spear') {
      shape(edge, [
        [0, 0, -0.97, 0.03],
        [0, 0, -1.09, 0.092, 0.037, gold],
        [0, 0, -1.21, 0.053, 0.024, gem],
        [0, 0, -1.54, 0.001, 0.001],
      ]);
      for (const s of sides)
        m.line('grip', 'silk', 0.017, [
          [0, 0, -0.93],
          [s * 0.092, -0.06, -0.84],
          [s * 0.13, -0.12, -0.62, 0.002],
        ]);
    } else {
      for (const s of sides) {
        m.line(
          'grip',
          gold,
          0.028,
          [
            [0, 0, -0.93],
            [s * 0.155, 0, -1.05],
            [s * 0.19, 0, -1.21],
            [s * 0.085, 0, -1.38, 0.003],
          ],
          6,
        );
        m.jewel('grip', edge, s * 0.174, 0, -1.12, 0.042, 0.044, 0.085);
      }
      m.jewel('grip', gem, 0, 0, -1.17, 0.104, 0.109, 0.186, 8);
      m.jewel('grip', gem, 0, 0, -1.42, 0.036, 0.04, 0.053);
    }
  }
  const source = m.finish().getObjectByName(`${name}_mesh`);
  const mesh = new Mesh(source.geometry, source.material);
  mesh.geometry.deleteAttribute('skinIndex');
  mesh.geometry.deleteAttribute('skinWeight');
  mesh.name = name;
  return mesh;
}

// Share bind vertices, weights and dye channels. Only the index buffer changes beyond 25 m.
const hero = aira();
const source = hero.getObjectByName('aira_mesh');
const original = source.geometry;
await MeshoptSimplifier.ready;
const [indices] = MeshoptSimplifier.simplify(
  new Uint32Array(original.index.array),
  original.attributes.position.array,
  3,
  3 * 2200,
  0.008,
);
const geometry = new BufferGeometry();
for (const [name, attribute] of Object.entries(original.attributes)) geometry.setAttribute(name, attribute);
geometry.setIndex(new Uint16BufferAttribute(indices, 1));
const distant = new SkinnedMesh(geometry, source.material);
distant.name = 'aira_far';
distant.bind(source.skeleton, source.bindMatrix);
const libraries = {
  actors: [hero, distant],
  companions: [pet(), mount()],
  boss: [boss()],
  equipment: ['greatsword', 'bow', 'spear', 'staff'].map(weapon),
};
const directory = new URL('../assets/models/', import.meta.url);
mkdirSync(directory, { recursive: true });
for (const [name, meshes] of Object.entries(libraries)) {
  const binary = await new GLTFExporter().parseAsync(meshes, { binary: true, trs: true });
  writeFileSync(new URL(`${name}.glb`, directory), new Uint8Array(binary));
}
