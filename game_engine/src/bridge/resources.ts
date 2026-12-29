import { gunzipSync } from 'fflate';
import { restorePlanes } from '../renderer/planes';
import { brushSize, terrainSize } from '../shaders/brush';
import type * as Authoring from '../world/data';

declare const NOVA_PREVIEW: boolean;

export const paths = {
  atlas: 'world/atlas.json',
  routes: 'world.maps/routes.json',
  heights: 'world.maps/heights.gz',
  roads: 'world.maps/roads.gz',
  actors: 'world.characters/actors.glb.gz',
  companions: 'world.assets/companions.glb.gz',
  landscape: 'world.environment/landscape.glb.gz',
  buildings: 'world.buildings/buildings.glb.gz',
  regions: 'world.regions/regions.glb.gz',
  boss: 'world.monsters/boss.glb.gz',
  equipment: 'world.equipment/equipment.glb.gz',
  contacts: 'world.audio/footsteps.json',
  idle: 'world.animations/idle.json',
  brush: 'world.textures/brush.astc',
  terrain: 'world.textures/terrain.astc',
  detail: 'world.hd/detail.astc',
};
export type ResourceMessage = { type: 'resource'; path: string; size: number; offset: number; data: string };
const files = new Set(Object.values(paths));
const invalid = () => new Error('Berkas Nova World tidak sesuai. Periksa pembaruan.');

export class WorldFiles {
  private readonly complete = new Map<string, Uint8Array>();
  private pending?: { path: string; bytes: Uint8Array; offset: number };

  receive({ path, size, offset, data }: ResourceMessage) {
    if (!files.has(path) || !Number.isInteger(size) || size <= 0 || size > 4 << 20 ||
        this.complete.has(path) || !data || data.length > 128 * 1024) throw invalid();
    const current = this.pending ??= { path, bytes: new Uint8Array(size), offset: 0 };
    if (current.path !== path || current.bytes.length !== size || current.offset !== offset) throw invalid();
    const raw = atob(data);
    if (raw.length + offset > size) throw invalid();
    for (let i = 0; i < raw.length; i++) current.bytes[current.offset++] = raw.charCodeAt(i);
    if (current.offset === size) {
      this.complete.set(path, current.bytes);
      this.pending = undefined;
    }
  }

  async localPreview() {
    if (!NOVA_PREVIEW || location.protocol !== 'http:' || !['127.0.0.1', 'localhost'].includes(location.hostname)) {
      throw invalid();
    }
    await Promise.all([...files].map(async (path) => {
      const response = await fetch(`/resources/${path}`, { redirect: 'error' });
      if (!response.ok) throw invalid();
      this.complete.set(path, new Uint8Array(await response.arrayBuffer()));
    }));
  }

  take(path: string) {
    const bytes = this.complete.get(path);
    if (!bytes || this.pending) throw invalid();
    this.complete.delete(path);
    return bytes;
  }

  has(path: string) { return this.complete.has(path); }

  json(path: string) {
    const bytes = this.take(path);
    if (bytes.length > 64 * 1024) throw invalid();
    return JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(bytes));
  }
}

export function gunzip(data: Uint8Array, limit: number) {
  if (data.length < 18) throw invalid();
  const size = new DataView(data.buffer, data.byteOffset, data.length).getUint32(data.length - 4, true);
  if (size === 0 || size > limit) throw invalid();
  const bytes = gunzipSync(data);
  if (bytes.length !== size) throw invalid();
  return bytes;
}

function field(data: Uint8Array, side: number, relief: boolean) {
  const bytes = gunzip(data, side * side * 4);
  if (bytes.length !== side * side * 4) throw invalid();
  const values = new Float32Array((relief ? restorePlanes(bytes, 4, true) : bytes).buffer);
  for (const value of values) if (!Number.isFinite(value) || Math.abs(value) > 1024) throw invalid();
  return values;
}

function mipChain(data: Uint8Array, width: number) {
  let size = 0;
  for (let n = width; n >= 1; n >>= 1) size += Math.ceil(n / 4) ** 2 * 16;
  if (data.length !== size) throw invalid();
  return data;
}

const within = (n: number, min: number, max: number) => Number.isFinite(n) && n >= min && n <= max;
export function readAtlas(input: WorldFiles, ids: string[], extent: number) {
  const { schema, regions, spawn, roofs } = input.json(paths.atlas);
  const point = (p: { x: number; z: number }) =>
    p && within(p.x, -extent, extent) && within(p.z, -extent, extent);
  if (schema !== 1 || !point(spawn) || !Array.isArray(roofs) || roofs.length !== 5 ||
      roofs.some((c: number) => !Number.isInteger(c) || c < 0 || c > 0xffffff)) throw invalid();
  // IDs and order participate in the save format. Only labels and coordinates
  // are authored; no arbitrary pack strings may enter the HTML menus.
  const ordered = Object.create(null);
  for (const id of ids) {
    const region = regions[id];
    if (!point(region) || typeof region.name !== 'string' || !/^[\p{L}\p{M}0-9 .-]{1,64}$/u.test(region.name)) {
      throw invalid();
    }
    ordered[id] = { name: region.name, x: region.x, z: region.z };
  }
  if (Object.keys(regions).length !== ids.length) throw invalid();
  return { regions: ordered as typeof Authoring.regions, spawn: { x: spawn.x, z: spawn.z }, roofs };
}

export function readMap(input: WorldFiles, side: number) {
  const routes: number[][] = input.json(paths.routes);
  if (!Array.isArray(routes) || routes.length < 1 || routes.length > 128 || routes.some((route) =>
    !Array.isArray(route) || route.length < 5 || route.length > 513 || route.length % 2 === 0 ||
    !within(route[0], 0.01, 16) || route.some((n) => !within(n, -side / 2, side / 2)))) throw invalid();
  return {
    routes,
    heights: field(input.take(paths.heights), side, true),
    roads: field(input.take(paths.roads), side, false),
  };
}

function motion(input: WorldFiles) {
  const contacts: typeof Authoring.contacts = input.json(paths.contacts);
  for (const key of ['water', 'stone', 'sand', 'grass'] as const) {
    const c = contacts[key];
    if (!c || !within(c.duration, 0.01, 1) || !within(c.cutoff, 30, 20000) ||
        !within(c.pitch, 20, 4000) || !within(c.noise, 0, 1)) throw invalid();
  }
  const idle: typeof Authoring.idle = input.json(paths.idle);
  for (const key of ['delay', 'fade', 'breath', 'pulse', 'look', 'settle', 'wind', 'blink', 'close'] as const) {
    if (!within(idle[key], 0.01, 30)) throw invalid();
  }
  return { contacts, idle };
}

export function readTextures(input: WorldFiles, high: boolean) {
  const brush = mipChain(input.take(paths.brush), brushSize);
  const terrain = mipChain(input.take(paths.terrain), terrainSize / 2);
  const detail = high && input.has(paths.detail) ? input.take(paths.detail) : undefined;
  if (detail && detail.length !== terrainSize ** 2) throw invalid();
  return { brush, terrain, high, detail };
}

export const resources = new WorldFiles();
export let textures: { brush: Uint8Array; terrain: Uint8Array; high: boolean; detail?: Uint8Array };
export let profiles: Pick<typeof Authoring, 'contacts' | 'idle'>;
export const models = {
  actors: paths.actors, companions: paths.companions, boss: paths.boss, equipment: paths.equipment,
  landscape: paths.landscape, buildings: paths.buildings, regions: paths.regions,
};
export function prepareResources(high: boolean) {
  textures = readTextures(resources, high);
  profiles = motion(resources);
}
