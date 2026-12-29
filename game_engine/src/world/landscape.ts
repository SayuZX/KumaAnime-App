import * as T from 'three';
import { models } from '../bridge/resources';
import { loadLibrary } from '../renderer/glb';
import { roofs } from './data';
import { atmosphereUniforms, painted, plantDepth, skyDome } from '../shaders/landscape';
import { ocean, waterfall, waterMaterial } from '../shaders/water_shader';
import { Lighting } from '../environment/lighting';
import { PaintTextures } from '../environment/textures';
import { horizons, TerrainStream, waterBed } from '../environment/tiles';
import type { Graphics } from '../graphics/presets/index';
import { ground, radius, terrain } from './landterrain';
import { layout, span, understory, type Placement, type Sector } from './landmap';
import type { Block, Point, Quality, Theme, Weather } from './atlas';

export { ground };
export interface Landscape {
  readonly blocks: Block[];
  readonly sectors: readonly Sector[];
  readonly backdrop: readonly Placement[];
  readonly thunder: number;
  readonly activeCount: number;
  setGuildStage(stage: number): void;
  setGardenStage(stage: number): void;
  update(
    p: Point,
    dt: number,
    hour: number,
    weather: Weather,
    quality: Quality,
    theme: Theme,
    decor: number,
    frustum: T.Frustum | undefined,
    graphics: Graphics,
    reduced: boolean,
  ): void;
  dispose(): void;
}

const treeRanges = [16, 21, 25, 31, 36];
const flowerRanges = [15, 20, 25, 31, 38];
const skyline: Record<string, true> = {
  sundial: true,
  belfry: true,
  royalWing: true,
  archway: true,
  watchtower: true,
  cathedral: true,
  mill: true,
  grotto: true,
  alpine: true,
};
const small: Record<string, true> = {
  lantern: true,
  pennant: true,
  bench: true,
  shrub: true,
  warFlag: true,
  roseBed: true,
  oreCart: true,
  brazier: true,
  festoon: true,
  ivy: true,
  furrow: true,
};
const blades: Record<string, true> = { tuft: true, iceGrass: true, straw: true };
const flowers: Record<string, true> = {
  stars: true,
  poppies: true,
  fern: true,
  litter: true,
  mushroom: true,
};
const families: Record<string, string> = {
  tree: 'broad',
  cedar: 'broad',
  birch: 'broad',
  willow: 'broad',
  palm: 'broad',
  pine: 'needle',
  fir: 'needle',
  bamboo: 'cane',
};
const noShadow: Record<string, true> = {
  sails: true,
  alpine: true,
  festoon: true,
  ivy: true,
  ...flowers,
  ...blades,
};
const moves: Record<string, true> = {
  pennant: true,
  warFlag: true,
  shrub: true,
  brazier: true,
  treeFar: true,
  needleLow: true,
  broadLow: true,
  caneLow: true,
};

interface Chunk {
  name: string;
  count: number;
  data: Float32Array;
}
interface Batch {
  name: string;
  casts: boolean;
  mesh?: T.InstancedMesh;
  capacity: number;
  count: number;
  visible: number;
  chunks: Chunk[];
  sizes: number[];
  length: number;
  changed: boolean;
  idle: number;
}
interface Cell {
  sector: Sector;
  bounds: T.Sphere;
  props: Chunk[] | null;
  detail: Chunk[][] | null;
  state: number;
}
const View = 1,
  Shadow = 2,
  Medium = 4,
  Low = 8,
  Card = 16,
  Grass = 32,
  Flowers = 64;
const flowerBits = Flowers | (Flowers << 2) | (Flowers << 4) | (Flowers << 6);
const halfDiagonal = span * Math.SQRT1_2;

export async function createLandscape(scene: T.Scene, astc: boolean, multiDraw: boolean): Promise<Landscape> {
  const library = await loadLibrary(models.landscape, models.buildings, models.regions);
  const geometry = new Map<string, T.BufferGeometry>();
  for (const child of library.children) {
    if (!(child instanceof T.Mesh)) continue;
    geometry.set(child.name, child.geometry);
    if (!child.geometry.boundingSphere) child.geometry.computeBoundingSphere();
  }
  const { blocks, backdrop, sectors } = layout();
  const root = new T.Group();
  root.name = 'Nova';
  const lamps: { x: number; z: number; reach: number }[] = [];
  for (const cell of sectors) {
    for (const p of cell.props) {
      if (p.name === 'lantern' || p.name === 'brazier') lamps.push({ x: p.x, z: p.z, reach: 4.8 });
      else if (p.name === 'inn' || p.name === 'chalet' || p.name === 'townhouse' || p.name === 'tavern') {
        lamps.push({
          x: p.x + Math.sin(p.yaw) * 2.5 * p.w,
          z: p.z + Math.cos(p.yaw) * 2.5 * p.d,
          reach: 3.6,
        });
      }
    }
  }
  const field = terrain(blocks, lamps),
    bed = waterBed(field);
  const textures = new PaintTextures(astc);
  const u = atmosphereUniforms(textures, bed),
    paint = painted(u),
    depth = plantDepth(u);
  const dome = skyDome(u),
    sea = waterMaterial(u),
    horizon = ocean(radius, sea),
    falls = waterfall(u);
  const groundMaterial = painted(u, 'fields'),
    grassMaterial = painted(u, 'grass');
  const blooms = painted(u, 'flowers'),
    cards = painted(u, 'impostor');
  const fields = new TerrainStream(root, field, groundMaterial, sea);
  const lighting = new Lighting(scene, root, u);
  root.add(dome, horizon, falls);
  scene.add(root);

  // Upgrades attach to the existing hall footprint. All pieces borrow the
  // resident landscape geometry/material; changing clans never copies a GLB.
  const hall = new T.Group();
  hall.position.set(-10.81, ground(-10.81, -24.82), -24.82);
  root.add(hall);
  function setGuildStage(stage: number) {
    if (stage === hall.children.length) return;
    hall.clear();
    const stages = [
      ['pennant', 2.15, -2.45, 1],
      ['pennant', 2.15, 2.45, 1],
      ['lantern', 2.05, -1.65, 0.8],
      ['lantern', 2.05, 1.65, 0.8],
      ['belfry', -1.15, 0, 0.83],
    ] as const;
    for (const [name, x, z, size] of stages.slice(0, stage)) {
      const mesh = new T.Mesh(geometry.get(name)!, paint);
      mesh.position.set(x, 0, z);
      mesh.rotation.y = Math.PI / 2;
      mesh.scale.setScalar(size);
      mesh.updateMatrix();
      mesh.matrixAutoUpdate = false;
      hall.add(mesh);
    }
  }

  const garden = new T.Group();
  root.add(garden);
  function setGardenStage(stage: number) {
    if (stage * 2 === garden.children.length) return;
    garden.clear();
    for (let i = 0; i < stage; i++) {
      for (const side of [-1, 1]) {
        const x = -37 + side * (i ? 3.8 : 2.75);
        const z = i ? -60.2 : -60.15;
        const mesh = new T.Mesh(geometry.get(i ? 'lantern' : 'roseBed')!, paint);
        mesh.position.set(x, ground(x, z), z);
        mesh.scale.setScalar(i ? 0.67 : 0.8);
        mesh.updateMatrix();
        mesh.matrixAutoUpdate = false;
        garden.add(mesh);
      }
    }
  }

  const matrix = new T.Matrix4(),
    scale = new T.Vector3();
  function setMatrix(p: Placement) {
    matrix
      .makeRotationY(p.yaw)
      .scale(scale.set(p.w, p.h, p.d))
      .setPosition(p.x, p.y, p.z);
  }
  function bake(entries: Placement[]) {
    const groups = new Map<string, Placement[]>();
    for (const p of entries) {
      if (multiDraw && p.architecture && !noShadow[p.name]) continue;
      const group = groups.get(p.name);
      if (group) group.push(p);
      else groups.set(p.name, [p]);
    }
    const chunks: Chunk[] = [];
    for (const [name, points] of groups) {
      const data = new Float32Array(points.length * 16);
      for (let i = 0; i < points.length; i++) {
        setMatrix(points[i]);
        matrix.toArray(data, i * 16);
      }
      chunks.push({ name, count: points.length, data });
    }
    return chunks;
  }

  // Reuse scratch storage when paging through meadows: don't allocate a JS
  // Placement and an extra reference per blade, nor retain unused capacity.
  const detailBuffers = Array.from({ length: 4 }, () => new Map<string, Chunk>());
  const detailSpan = span / 2;
  function blade(name: string, x: number, y: number, z: number, yaw: number, size: number, height: number) {
    const i = (Math.floor(x / detailSpan) & 1) + 2 * (Math.floor(z / detailSpan) & 1);
    const buffer = detailBuffers[i];
    let chunk = buffer.get(name);
    if (!chunk) {
      chunk = { name, count: 0, data: new Float32Array(16 * (blades[name] ? 256 : 16)) };
      buffer.set(name, chunk);
    }
    if (chunk.data.length === chunk.count * 16) {
      const larger = new Float32Array(chunk.data.length * 2);
      larger.set(chunk.data);
      chunk.data = larger;
    }
    matrix
      .makeRotationY(yaw)
      .scale(scale.set(size, height, size))
      .setPosition(x, y, z);
    matrix.toArray(chunk.data, chunk.count++ * 16);
  }
  function bakeDetail(cell: Sector) {
    understory(cell, blocks, blade);
    const result: Chunk[][] = [[], [], [], []];
    for (let i = 0; i < 4; i++) {
      for (const chunk of detailBuffers[i].values()) {
        if (!chunk.count) continue;
        result[i].push({ name: chunk.name, count: chunk.count, data: chunk.data.slice(0, chunk.count * 16) });
        chunk.count = 0;
      }
    }
    return result;
  }

  const cells: Cell[] = [];
  const sphere = new T.Sphere();
  const buildings: { cell: Cell; placement: Placement; omit: number }[] = [];
  const districtCells = new Set<Cell>();
  let district: T.BatchedMesh | undefined;
  function buildDistrict() {
    const ids = new Map<string, number>();
    let vertices = 0,
      indices = 0;
    for (const {
      placement: { name },
    } of buildings) {
      if (ids.has(name)) continue;
      const model = geometry.get(name)!;
      vertices += model.attributes.position.count;
      indices += model.index!.count;
      ids.set(name, ids.size);
    }
    const mesh = new T.BatchedMesh(buildings.length, vertices, indices, paint);
    mesh.name = 'Aurelia · Orin';
    mesh.customDepthMaterial = depth;
    mesh.receiveShadow = true;
    mesh.matrixAutoUpdate = false;
    mesh.sortObjects = false;
    for (const name of ids.keys()) mesh.addGeometry(geometry.get(name)!);
    for (const { placement } of buildings) {
      setMatrix(placement);
      mesh.setMatrixAt(mesh.addInstance(ids.get(placement.name)!), matrix);
    }
    mesh.computeBoundingSphere();
    root.add(mesh);
    return mesh;
  }
  function register(sector: Sector) {
    const bounds = new T.Sphere(
      new T.Vector3(sector.x, ground(sector.x, sector.z) + 2, sector.z),
      halfDiagonal + 1,
    );
    const cell: Cell = { sector, bounds, props: null, detail: null, state: 0 };
    // Include roofs, cliff tops and overhanging canopies rather than guessing
    // a common cell height, which clips spires when the camera tilts up.
    for (const p of sector.props) {
      const model = geometry.get(p.name);
      if (!model) throw new Error(`Model lanskap tidak ditemukan: ${p.name}`);
      setMatrix(p);
      sphere.copy(model.boundingSphere!).applyMatrix4(matrix);
      sphere.radius += 0.75;
      bounds.union(sphere);
      if (multiDraw && p.architecture && !noShadow[p.name]) {
        const omit = small[p.name] ? Low : skyline[p.name] ? 0 : Card;
        buildings.push({ cell, placement: p, omit });
        districtCells.add(cell);
      }
    }
    cells.push(cell);
  }
  for (const cell of sectors) register(cell);
  for (const p of backdrop) register({ x: p.x, z: p.z, seed: 0, props: [p] });

  const pool = new Map<string, Batch>();
  const shadowKeys: Record<string, string> = {};
  function makeMesh(batch: Batch) {
    const { name, casts, capacity } = batch;
    const model = geometry.get(name);
    if (!model) throw new Error(`Model lanskap tidak ditemukan: ${name}`);
    const material = blades[name]
      ? grassMaterial
      : flowers[name]
        ? blooms
        : name.endsWith('Card')
          ? cards
          : paint;
    const mesh = new T.InstancedMesh(model, material, capacity);
    mesh.name = name;
    mesh.frustumCulled = false;
    mesh.matrixAutoUpdate = false;
    mesh.castShadow = casts;
    if (casts) {
      if (moves[name] || families[name]) mesh.customDepthMaterial = depth;
      // Only the shadow pass submits the suffix of off-camera casters.
      mesh.onBeforeShadow = () => {
        mesh.count = batch.count;
      };
      mesh.onAfterShadow = () => {
        mesh.count = batch.visible;
      };
    }
    mesh.receiveShadow = name !== 'alpine' && material !== cards;
    mesh.instanceMatrix.setUsage(T.DynamicDrawUsage);
    root.add(mesh);
    return mesh;
  }
  function queue(name: string, chunk: Chunk, casts: boolean, count = chunk.count) {
    const key = casts ? (shadowKeys[name] ??= name + '#s') : name;
    let batch = pool.get(key);
    if (!batch) {
      batch = {
        name,
        casts,
        capacity: 0,
        count: 0,
        visible: 0,
        chunks: [],
        sizes: [],
        length: 0,
        changed: true,
        idle: 0,
      };
      pool.set(key, batch);
    }
    const j = batch.length++;
    if (chunk !== batch.chunks[j] || count !== batch.sizes[j]) {
      batch.chunks[j] = chunk;
      batch.sizes[j] = count;
      batch.changed = true;
    }
    batch.count += count;
  }
  let submitted = 0;
  function flush() {
    submitted = 0;
    for (const [key, batch] of pool) {
      const { count, length, chunks, sizes } = batch;
      if (!count && ++batch.idle > 24) {
        batch.mesh?.removeFromParent();
        batch.mesh?.dispose();
        pool.delete(key);
        continue;
      }
      if (count) batch.idle = 0;
      if (!batch.mesh || count > batch.capacity) {
        batch.mesh?.removeFromParent();
        batch.mesh?.dispose();
        batch.capacity = Math.max(8, Math.ceil(count * 1.3));
        batch.mesh = makeMesh(batch);
        batch.changed = true;
      }
      const mesh = batch.mesh;
      submitted += batch.visible;
      mesh.count = batch.visible;
      mesh.visible = count > 0;
      if (count && batch.changed) {
        const target = mesh.instanceMatrix.array as Float32Array;
        let offset = 0;
        for (let i = 0; i < length; i++) {
          const chunk = chunks[i],
            size = sizes[i];
          target.set(size === chunk.count ? chunk.data : chunk.data.subarray(0, size * 16), offset);
          offset += size * 16;
        }
        mesh.instanceMatrix.clearUpdateRanges();
        mesh.instanceMatrix.addUpdateRange(0, offset);
        mesh.instanceMatrix.needsUpdate = true;
      }
      // Shrinking a batch needs only a count change, not another buffer upload.
      chunks.length = sizes.length = length;
      batch.changed = false;
    }
  }

  const patchSphere = new T.Sphere(new T.Vector3(), Math.sqrt(detailSpan ** 2 / 2 + 4 ** 2));
  let previousGrass = -1,
    previousVegetation = -1;
  const lastFrustum = new T.Frustum();
  let lastX = NaN, lastZ = NaN, lastGraphics: Graphics | undefined;
  let warmed = false;
  function stream(p: Point, g: Graphics, frustum?: T.Frustum) {
    const { draw, vegetation, grass, grassDistance } = g;
    const range = horizons[draw],
      treeRange = treeRanges[vegetation];
    const flowerRange = flowerRanges[vegetation],
      detailRange = Math.max(grass > 0 ? grassDistance : 0, flowerRange);
    const casts = lighting.sun.castShadow,
      shadowBox = lighting.shadowBox;
    if (
      warmed && frustum && p.x === lastX && p.z === lastZ && g === lastGraphics &&
      frustum.planes.every((plane, i) => plane.equals(lastFrustum.planes[i]))
    ) return;
    lastX = p.x;
    lastZ = p.z;
    lastGraphics = g;
    if (frustum) lastFrustum.copy(frustum);
    let dirty = grass !== previousGrass || vegetation !== previousVegetation;
    let warm = 1;
    for (const cell of cells) {
      const { sector, bounds } = cell;
      const dx = Math.abs(sector.x - p.x),
        dz = Math.abs(sector.z - p.z),
        d2 = dx * dx + dz * dz;
      const rangePad = sector.seed ? halfDiagonal : bounds.radius;
      let state = 0;
      if (d2 < (range + rangePad) ** 2) {
        const view = !frustum || frustum.intersectsSphere(bounds);
        // Only the local shadow volume needs geometry outside the eye frustum.
        const shadow = casts && dx < shadowBox + span / 2 && dz < shadowBox + span / 2;
        if (view || shadow) {
          state = (view ? View : 0) | (shadow ? Shadow : 0);
          if (d2 > (treeRange + 5) ** 2) state |= Medium;
          if (d2 > (60 + 6) ** 2) state |= Low;
          if (d2 > 120 ** 2) state |= Card;
          if (view && sector.seed) {
            if (d2 < (detailRange + halfDiagonal) ** 2) {
              for (let i = 0; i < 4; i++) {
                const x = sector.x + (i & 1 ? -0.5 : 0.5) * detailSpan;
                const z = sector.z + (i & 2 ? -0.5 : 0.5) * detailSpan;
                const dist = (x - p.x) ** 2 + (z - p.z) ** 2;
                if (dist >= (detailRange + halfDiagonal / 2) ** 2) continue;
                patchSphere.center.set(x, ground(x, z) + 0.55, z);
                if (frustum && !frustum.intersectsSphere(patchSphere)) continue;
                if (grass > 0 && dist < (grassDistance + halfDiagonal / 2) ** 2) state |= Grass << (2 * i);
                if (dist < (flowerRange + halfDiagonal / 2) ** 2) state |= Flowers << (2 * i);
              }
            }
          }
          cell.props ??= bake(sector.props);
        } else if (sector.props.length && !cell.props && d2 < (range + 6) ** 2)
          cell.props = bake(sector.props);
        if (sector.seed && !cell.detail && d2 < (detailRange + halfDiagonal + 8) ** 2) {
          if (state >= Grass || warm > 0) {
            if (state < Grass) warm--;
            cell.detail = bakeDetail(sector);
          }
        }
      }
      if (cell.detail && d2 > (detailRange + halfDiagonal + 17) ** 2) cell.detail = null;
      if (cell.props && d2 > (range + rangePad + 12) ** 2) {
        cell.props = null;
        if (districtCells.has(cell)) dirty = true;
      }
      if (cell.state !== state) {
        cell.state = state;
        dirty = true;
      }
    }
    warmed = warm > 0 && !!frustum;
    if (!dirty) return;
    previousGrass = grass;
    previousVegetation = vegetation;
    for (const batch of pool.values()) batch.count = batch.visible = batch.length = 0;
    for (const cell of cells) {
      const st = cell.state;
      if (!(st & View)) continue;
      for (const chunk of cell.props!) {
        const { name } = chunk;
        const family = families[name];
        if ((!family && st & Card && !skyline[name]) || (st & Low && small[name])) continue;
        if (flowers[name] && !(st & flowerBits)) continue;
        const shadow = !!(st & Shadow) && !noShadow[name];
        let model = name;
        if (family) {
          if (st & Card) model = family + 'Card';
          else if (st & Low) model = family + 'Low';
          else if (st & Medium) model = name === 'tree' ? 'treeFar' : family + 'Low';
        }
        queue(model, chunk, shadow);
      }
      if (st >= Grass) {
        for (let i = 0; i < 4; i++) {
          const patch = st >> (2 * i);
          if (!(patch & (Grass | Flowers))) continue;
          for (const chunk of cell.detail![i]) {
            const isBlade = blades[chunk.name];
            if (!(patch & (isBlade ? Grass : Flowers))) continue;
            const amount = isBlade ? grass / 1.5 : 0.24 + vegetation * 0.19;
            queue(chunk.name, chunk, false, Math.ceil(chunk.count * amount));
          }
        }
      }
    }
    for (const batch of pool.values()) batch.visible = batch.count;
    if (casts) {
      for (const cell of cells) {
        const st = cell.state;
        if (!(st & Shadow) || st & View) continue;
        for (const chunk of cell.props!) {
          const name = chunk.name;
          if (noShadow[name] || (st & Low && small[name])) continue;
          const family = families[name];
          const model = family && st & Medium ? family + 'Low' : name;
          queue(model, chunk, true);
        }
      }
    }
    flush();
    if (!buildings.length) return;
    // Preserve off-screen shadow casters. BatchedMesh culls individual buildings
    // against the eye and shadow cameras separately, even within the same cell.
    let resident = false;
    for (const cell of districtCells) {
      if (cell.props) {
        resident = true;
        break;
      }
    }
    if (!resident) {
      district?.removeFromParent();
      district?.dispose();
      district = undefined;
      return;
    }
    district ??= buildDistrict();
    district.castShadow = casts;
    district.visible = false;
    for (let i = 0; i < buildings.length; i++) {
      const { cell, omit } = buildings[i];
      const draw = !!cell.state && !(cell.state & omit);
      district.setVisibleAt(i, draw);
      if (!draw) continue;
      district.visible = true;
      if (cell.state & View) submitted++;
    }
  }

  let lastRoof = -1;
  function update(
    p: Point,
    dt: number,
    hour: number,
    weather: Weather,
    _quality: Quality,
    theme: Theme,
    decor: number,
    frustum: T.Frustum | undefined,
    graphics: Graphics,
    reduced: boolean,
  ) {
    textures.configure(graphics);
    u.grassRange.value = graphics.grassDistance;
    u.flowerRange.value = flowerRanges[graphics.vegetation];
    u.waterQuality.value = graphics.water;
    u.reflection.value = graphics.reflection;
    u.season.value = theme === 'amber' ? 1 : theme === 'frost' ? 2 : 0;
    if (decor !== lastRoof) {
      u.enamel.value.setHex(roofs[decor] ?? roofs[0]);
      lastRoof = decor;
    }
    lighting.update(p, dt, hour, weather, graphics, reduced);
    const range = horizons[graphics.draw];
    hall.visible = hall.children.length > 0 && (p.x - hall.position.x) ** 2 + (p.z - hall.position.z) ** 2 < (range + 4) ** 2;
    garden.visible = garden.children.length > 0 && (p.x + 37) ** 2 + (p.z + 60) ** 2 < (range + 5) ** 2;
    u.viewRange.value = range;
    horizon.visible = Math.max(Math.abs(p.x), Math.abs(p.z)) + range >= radius;
    falls.visible = (p.x - 56) ** 2 + (p.z + 61) ** 2 < (range + 7) ** 2;
    fields.update(p, graphics.draw, frustum);
    stream(p, graphics, frustum);
  }
  function dispose() {
    root.removeFromParent();
    lighting.dispose();
    fields.dispose();
    district?.dispose();
    district = undefined;
    buildings.length = 0;
    districtCells.clear();
    for (const ps of pool.values()) ps.mesh?.dispose();
    pool.clear();
    for (const buffer of detailBuffers) buffer.clear();
    cells.length = 0;
    groundMaterial.dispose();
    grassMaterial.dispose();
    blooms.dispose();
    cards.dispose();
    dome.geometry.dispose();
    dome.material.dispose();
    falls.geometry.dispose();
    falls.material.dispose();
    horizon.geometry.dispose();
    sea.dispose();
    for (const g of geometry.values()) g.dispose();
    paint.dispose();
    depth.dispose();
    textures.dispose();
    bed.dispose();
    root.clear();
  }
  return {
    blocks,
    sectors,
    backdrop,
    setGuildStage,
    setGardenStage,
    get thunder() {
      return lighting.climate.thunder;
    },
    get activeCount() {
      return submitted;
    },
    update,
    dispose,
  };
}
