import {
  BoxGeometry,
  BufferGeometry,
  Color,
  CylinderGeometry,
  DoubleSide,
  DynamicDrawUsage,
  Float32BufferAttribute,
  InstancedMesh,
  Matrix4,
  Mesh,
  MeshBasicMaterial,
  Object3D,
  OctahedronGeometry,
  RingGeometry,
  Sphere,
  TorusGeometry,
  Vector3,
  type Frustum,
  type Scene,
  type Material,
} from 'three';
import { mergeGeometries } from 'three/examples/jsm/utils/BufferGeometryUtils.js';
import type { Progression, Notice, Feedback, Mission } from '../core/model';
import { missionTarget } from '../core/progress';
import { type Actor, type Actors } from '../entities/actors';
import type { Traveller } from '../physics/movement';
import { stylizedLambert } from '../shaders/landscape';
import {
  crystalSites,
  distance,
  locations,
  regions,
  services,
  villagers,
  regionIds,
  type Point,
  type Region,
} from './atlas';
import type { Battle } from '../combat/battle';
import { Gathering } from './gathering';
import { Routine } from './routines';
import type { Occluders } from '../environment/occluders';

export type FieldEvent = Point & { next: number; remaining: number };
export type Interaction =
  | 'material'
  | 'npc'
  | 'waypoint'
  | 'world'
  | 'door'
  | 'resource'
  | 'service'
  | 'treasure'
  | (typeof locations)[number]['id'];
export type ObjectPoint = Point & {
  type: Interaction;
  id: string;
  name: string;
  y: number;
  visible: boolean;
  root: Object3D;
  actor?: Actor;
  item?: string;
  kind?: string;
};
export type WorldPage =
  | (typeof services)[number]['page']
  | 'shop'
  | 'forge'
  | 'cook'
  | 'farm'
  | 'house'
  | 'talk'
  | 'map'
  | 'session'
  | 'inn'
  | 'riddle';
const prompts: Record<Interaction, string> = {
  material: 'Ambil serpih',
  waypoint: 'Buka peta',
  npc: 'Bicara',
  shop: 'Belanja',
  forge: 'Tempa',
  farm: 'Berkebun',
  stove: 'Masak',
  house: 'Dekorasi',
  fish: 'Lempar kail',
  chest: 'Buka peti',
  world: 'Pulihkan bintang',
  relic: 'Baca prasasti',
  gate: 'Masuki arena',
  door: 'Buka pintu penginapan',
  resource: 'Kumpulkan',
  service: 'Kunjungi',
  treasure: 'Gali harta terpendam',
};
const eventRegions: Region[] = [
  'meadow',
  'village',
  'forest',
  'mountain',
  'city',
  'beach',
  'lake',
  'fields',
  'bamboo',
  'steppe',
  'ruins',
];
const colors = {
  metal: 0x5d4360,
  gold: 0xffce70,
  stone: 0x748696,
  light: 0xfff3aa,
  teal: 0x5feada,
  wood: 0xb56641,
  red: 0xeb6c4b,
  green: 0x76bd53,
};

function prop(kind: Interaction) {
  const parts: BufferGeometry[] = [];
  const add = (g: BufferGeometry, color: number, x: number, y: number, z: number, rx = 0, rz = 0) => {
    const b = g.index ? g.toNonIndexed() : g;
    if (g !== b) g.dispose();
    b.rotateX(rx).rotateZ(rz).translate(x, y, z);
    const a = new Color(color),
      rgb = new Float32Array(b.getAttribute('position').count * 3);
    for (let i = 0; i < rgb.length; i += 3) a.toArray(rgb, i);
    b.setAttribute('color', new Float32BufferAttribute(rgb, 3));
    b.deleteAttribute('uv');
    parts.push(b);
  };
  const box = (w: number, h: number, d: number, c: number, x: number, y: number, z: number, rz = 0) =>
    add(new BoxGeometry(w, h, d), c, x, y, z, 0, rz);
  const jewel = (x: number, y: number, z: number, size: number, c: number, rz = 0) =>
    add(new OctahedronGeometry(size).scale(0.64, 1.75, 0.64), c, x, y, z, 0, rz);
  const disk = (r: number, h: number, y: number, c: number) =>
    add(new CylinderGeometry(r * 0.9, r, h, 8), c, 0, y, 0);
  switch (kind) {
    case 'material':
      for (const sign of [-1, 1]) {
        jewel(0.2 * sign, 0.28, 0, 0.18, colors.teal, -sign * 0.36);
        jewel(0.14 * sign, 0.19, 0.14, 0.11, 0xc0fdf0, sign * 0.17);
      }
      jewel(0, 0.46, -0.06, 0.29, 0x5ce9fd, 0.12);
      break;
    case 'waypoint':
    case 'world':
    case 'relic': {
      disk(0.65, 0.18, 0.09, colors.stone);
      disk(0.52, 0.09, 0.22, colors.gold);
      disk(0.45, 0.17, 0.32, colors.metal);
      const light = kind === 'world' ? 0xf784bc : kind === 'relic' ? 0xb784ff : colors.teal;
      add(new TorusGeometry(0.48, 0.047, 6, 30), colors.gold, 0, 1.2, 0);
      jewel(0, 1.19, 0, 0.34, light);
      jewel(0, 1.92, 0, 0.11, colors.light);
      for (const s of [-1, 1]) box(0.085, 0.55, 0.095, colors.gold, s * 0.42, 0.63, 0, -s * 0.34);
      break;
    }
    case 'treasure':
      disk(0.65, 0.13, 0.065, colors.metal);
      disk(0.51, 0.08, 0.17, colors.gold);
      jewel(0, 0.67, 0, 0.26, colors.light);
      break;
    case 'service':
      disk(0.25, 0.11, 0.06, colors.stone);
      box(0.08, 1.2, 0.08, colors.wood, 0, 0.62, 0);
      box(0.72, 0.5, 0.09, colors.metal, 0, 1.12, 0);
      for (const sign of [-1, 1]) box(0.76, 0.035, 0.12, colors.gold, 0, 1.12 + 0.24 * sign, 0);
      jewel(0, 1.12, 0.09, 0.108, colors.light);
      break;
    case 'chest':
      box(1.25, 0.62, 0.8, colors.wood, 0, 0.33, 0);
      box(1.31, 0.1, 0.86, colors.metal, 0, 0.15, 0);
      box(1.34, 0.09, 0.87, colors.gold, 0, 0.62, 0);
      box(0.23, 0.22, 0.09, colors.gold, 0, 0.55, 0.46);
      for (const s of [-1, 1]) box(0.12, 0.5, 0.86, colors.gold, 0.46 * s, 0.37, 0);
      break;
    case 'farm':
      box(2.2, 0.16, 2.2, 0x80502e, 0, 0.05, 0);
      for (let i = -1; i <= 1; i++)
        for (let j = -1; j <= 1; j++) {
          for (const s of [-1, 1])
            box(0.09, 0.29, 0.14, colors.green, i * 0.65 + s * 0.1, 0.25, j * 0.65, s * 0.89);
          jewel(i * 0.65, 0.23, j * 0.65, 0.1, 0xf7a52d);
        }
      break;
    case 'fish':
      for (let i = 0; i < 7; i++) box(2.4, 0.17, 0.48, colors.wood, 0, 0.06, i * 0.5);
      for (const s of [-1, 1]) for (const z of [0, 3]) box(0.17, 1.45, 0.17, colors.metal, s * 1.07, 0, z);
      box(0.065, 2, 0.065, colors.gold, 1.05, 1.26, 1.7, -0.11);
      box(0.63, 0.42, 0.08, colors.red, 1.42, 2.08, 1.7);
      break;
    case 'door':
      for (const s of [-1, 1]) box(0.08, 2.13, 0.12, colors.gold, s * 0.66, 1.06, 0);
      box(1.47, 0.11, 0.18, colors.metal, 0, 2.09, 0);
      jewel(0, 2.13, 0.15, 0.15, colors.teal);
      break;
    case 'gate':
      for (const s of [-1, 1]) {
        box(0.52, 2.97, 0.62, colors.stone, s * 2, 1.5, 0);
        box(0.74, 0.23, 0.75, colors.gold, s * 2, 2.78, 0);
        jewel(s * 2, 3.33, 0, 0.24, colors.red);
      }
      box(4.94, 0.29, 0.63, colors.metal, 0, 2.98, 0);
      jewel(0, 2.8, 0.36, 0.23, colors.gold);
      break;
    case 'shop':
    case 'house':
      box(1.4, 0.84, 0.84, colors.wood, 0, 0.4, 0);
      box(1.6, 0.09, 0.95, colors.gold, 0, 0.81, 0);
      for (let i = -2; i <= 2; i++) {
        box(0.33, 0.14, 1.32, i % 2 ? colors.light : colors.red, i * 0.33, 2, 0);
        jewel(i * 0.26, 0.97, 0, 0.1, i % 2 ? colors.red : colors.green);
      }
      for (const s of [-1, 1]) box(0.08, 1.24, 0.08, colors.wood, s * 0.68, 1.39, -0.31);
      break;
    case 'stove':
    case 'forge':
      disk(0.59, 0.45, 0.24, colors.stone);
      disk(0.53, 0.12, 0.52, colors.metal);
      for (let i = -1; i <= 1; i++) jewel(i * 0.21, 0.73, 0, 0.2, colors.red, i * 0.32);
      disk(0.39, 0.23, 0.99, colors.metal);
      disk(0.42, 0.08, 1.13, colors.gold);
      break;
  }
  const geo = mergeGeometries(parts);
  for (const g of parts) g.dispose();
  return geo;
}

export class Objects {
  readonly points: ObjectPoint[] = [];
  readonly labeled: ObjectPoint[] = [];
  private props = new Map<Interaction, BufferGeometry>();
  private materials: Material[] = [];
  private lid: Mesh;
  private ring: Mesh;
  private oreBatch: InstancedMesh;
  private waypointBatch: InstancedMesh;
  private ores: ObjectPoint[] = [];
  private waypoints: ObjectPoint[] = [];
  private instMatrix = new Matrix4();
  private probe = new Sphere(new Vector3(), 2.3);
  private probeCenter = new Vector3();
  private open = 0;
  private event: ObjectPoint;
  nextEvent = 50;
  remaining = 0;
  private fishing = 0;
  private nibble = 0;
  nearest: ObjectPoint | null = null;
  speaking: (typeof villagers)[number] | null = null;
  private npcs: ObjectPoint[] = [];
  private routines = villagers.map((_, i) => new Routine(i));
  private gathering: Gathering;
  private staticCount: number;
  private treasure: ObjectPoint;
  private autoPickup = false;
  private closest = 0;
  private lastFull = -Infinity;
  private npcTime = new Float32Array(villagers.length);
  private frame = 0;
  activeCount = 0;
  pickups = 0;
  private count = 0;
  constructor(
    private scene: Scene,
    actors: Actors,
    private hero: Traveller,
    private progress: Progression,
    readonly cooldowns: Record<string, number>,
    private notify: Notice,
    private fx: Feedback,
    private page: (page: WorldPage) => void,
    private occluders: Occluders,
    private eye: Vector3,
  ) {
    const material = stylizedLambert({ vertexColors: true }, 'nova-prop-vertex');
    const gold = stylizedLambert({ color: colors.gold }, 'nova-prop-gold');
    const glow = new MeshBasicMaterial({
      color: colors.teal,
      transparent: true,
      opacity: 0.83,
      side: DoubleSide,
    });
    this.materials.push(material, gold, glow);
    const dummy = new Object3D();
    const make = (
      type: Interaction,
      id: string,
      name: string,
      p: Point,
      actor?: Actor,
      instanced = false,
    ) => {
      let root: Object3D;
      if (actor) root = actor.root;
      else if (instanced) root = dummy;
      else {
        if (!this.props.has(type)) this.props.set(type, prop(type));
        root = new Mesh(this.props.get(type), material);
        root.castShadow = root.receiveShadow = true;
      }
      const result: ObjectPoint = {
        type,
        id,
        name,
        x: p.x,
        z: p.z,
        y: this.hero.physics.ground(p.x, p.z),
        root,
        actor,
        visible: true,
      };
      if (!instanced) {
        root.position.set(p.x, result.y, p.z);
        this.scene.add(root);
      }
      this.points.push(result);
      return result;
    };
    for (const [index, p] of villagers.entries()) {
      const actor = actors.hero({
        hair: (index + 2) % 4,
        coat: (index + 3) % 4,
        skin: index % 3,
        armor: index % 4,
        weapon: 0,
        cosmetic: `npc:${p.id}`,
      });
      const entry = make('npc', p.id, p.id, p, actor);
      this.npcs.push(entry);
      this.labeled.push(entry);
    }
    const oreGeo = prop('material');
    this.props.set('material', oreGeo);
    this.oreBatch = new InstancedMesh(oreGeo, material, crystalSites.length);
    this.oreBatch.frustumCulled = false;
    this.oreBatch.matrixAutoUpdate = false;
    this.oreBatch.receiveShadow = true;
    this.oreBatch.instanceMatrix.setUsage(DynamicDrawUsage);
    this.scene.add(this.oreBatch);
    for (const [i, [x, z]] of crystalSites.entries())
      this.ores.push(make('material', `ore-${i}`, 'Serpih luma', { x, z }, undefined, true));

    const wpGeo = prop('waypoint');
    this.props.set('waypoint', wpGeo);
    this.waypointBatch = new InstancedMesh(wpGeo, material, regionIds.length);
    this.waypointBatch.frustumCulled = false;
    this.waypointBatch.matrixAutoUpdate = false;
    this.waypointBatch.castShadow = this.waypointBatch.receiveShadow = true;
    this.waypointBatch.instanceMatrix.setUsage(DynamicDrawUsage);
    this.scene.add(this.waypointBatch);
    for (const region of regionIds) {
      const p = regions[region];
      this.waypoints.push(make('waypoint', region, p.name, { x: p.x + 2.5, z: p.z }, undefined, true));
    }

    const chest = locations.find((l) => l.id === 'chest')!;
    this.lid = new Mesh(
      new CylinderGeometry(0.43, 0.43, 1.28, 10, 1, false, 0, Math.PI)
        .rotateZ(Math.PI / 2)
        .rotateX(-Math.PI / 2)
        .translate(0, 0, 0.4),
      gold,
    );
    this.lid.position.set(chest.x, hero.physics.ground(chest.x, chest.z) + 0.66, chest.z - 0.4);
    this.scene.add(this.lid);
    for (const p of locations) make(p.id, p.id, p.name, p);
    for (const [id, x, z] of [
      ['Aurelia', 8.25, -27],
      ['Orin', -42, -17.35],
      ['Mutiara', -55, 38.05],
    ] as const) {
      const entry = make('door', `inn-${id}`, `Penginapan ${id}`, { x, z });
      if (id === 'Aurelia') entry.root.rotation.y = -Math.PI / 2;
    }
    this.ring = new Mesh(new RingGeometry(0.73, 0.8, 34).rotateX(-Math.PI / 2), glow);
    this.scene.add(this.ring);
    this.event = make('world', 'world', 'Bintang jatuh', regions.meadow);
    this.event.visible = false;
    this.labeled.push(this.event);
    for (const service of services) {
      const sign = make('service', service.id, service.name, service);
      sign.root.rotation.y = service.x < -5 ? Math.PI / 2 : service.x > 5 ? -Math.PI / 2 : 0;
      this.labeled.push(sign);
    }
    this.treasure = make('treasure', 'treasure', 'Harta terpendam', regions.secret);
    this.treasure.visible = false;
    this.staticCount = this.points.length;
    this.gathering = new Gathering(scene, hero.physics, cooldowns, material, this.points);
  }
  checkpoint() {
    return { x: this.event.x, z: this.event.z, next: this.nextEvent, remaining: this.remaining };
  }
  resume(event: FieldEvent) {
    this.nextEvent = event.next;
    this.remaining = event.remaining;
    this.event.x = event.x;
    this.event.z = event.z;
    this.event.y = this.hero.physics.ground(event.x, event.z);
    this.event.root.position.set(event.x, this.event.y, event.z);
  }
  waypoint(region: Region) {
    return this.waypoints[regionIds.indexOf(region)];
  }
  get prompt() {
    if (this.fishing > 0) return this.fishing <= this.nibble ? 'Tarik sekarang!' : 'Tunggu gigitan…';
    const p = this.nearest;
    if (!p) return '';
    if (p.type === 'npc') return `Bicara · ${p.name}`;
    if (p.type === 'resource' || p.type === 'service') return p.name;
    return prompts[p.type];
  }
  get eventName() {
    return this.remaining > 0
      ? `${this.event.name} · ${Math.round(distance(this.hero, this.event))} m · ${Math.ceil(this.remaining)} dtk`
      : '';
  }
  destination(mission: Mission | undefined, battle: Battle): Point | null {
    if (!mission || mission.ready) return this.remaining > 0 ? this.event : null;
    const id = missionTarget(mission.id);
    if (mission.type === 'coop' || mission.type === 'login') return null;
    if (mission.type === 'npc' && !id) {
      let nearest: ObjectPoint | null = null;
      for (const p of this.npcs) {
        if (mission.seen?.includes(p.id)) continue;
        if (!nearest || distance(this.hero, p) < distance(this.hero, nearest)) nearest = p;
      }
      return nearest;
    }
    if (mission.type === 'explore' && mission.id === 'atlas') {
      let nearest: ObjectPoint | null = null;
      for (const p of this.waypoints) {
        if (mission.seen?.includes(p.id)) continue;
        if (!nearest || distance(this.hero, p) < distance(this.hero, nearest)) nearest = p;
      }
      return nearest;
    }
    if (id === 'kill') return battle.nearest(Infinity, this.hero, false) ?? regions[mission.waypoint];
    if (id === 'material') {
      let dest: ObjectPoint | null = null,
        d = Infinity;
      for (const p of this.ores)
        if (p.visible && distance(p, this.hero) < d) {
          dest = p;
          d = distance(p, this.hero);
        }
      return dest;
    }
    if (id === 'world') return this.remaining > 0 ? this.event : null;
    if (id === 'raid') return battle.boss;
    return this.points.find((p) => p.id === id) ?? regions[mission.waypoint];
  }
  update(dt: number, hour: number, seconds: number, frustum?: Frustum, shadows = true, autoPickup = false) {
    this.nextEvent -= dt;
    if (this.nextEvent <= 0) {
      const zone = eventRegions[Math.floor(Math.random() * eventRegions.length)];
      this.event.x = regions[zone].x - 3;
      this.event.z = regions[zone].z + 3;
      this.event.y = this.hero.physics.ground(this.event.x, this.event.z);
      this.event.root.position.set(this.event.x, this.event.y, this.event.z);
      this.remaining = 100;
      this.nextEvent = 170 + Math.random() * 85;
      this.notify('Bintang jatuh', `Pulihkan cahayanya di ${regions[zone].name}.`);
    }
    this.remaining = Math.max(0, this.remaining - dt);
    if (this.fishing > 0) {
      const prev = this.fishing;
      this.fishing -= dt;
      if (this.fishing <= 0) this.notify('Ikan lepas', 'Tarik saat pelampung berkilau.');
      else if (prev > this.nibble && this.fishing <= this.nibble) this.fx('spark', this.hero, 'Tarik!');
    }
    this.activeCount = 0;
    this.frame++;
    const buried = this.progress.inventory.treasure;
    if (buried && (!this.treasure.visible || buried.x !== this.treasure.x || buried.z !== this.treasure.z)) {
      const t = this.treasure;
      t.x = buried.x;
      t.z = buried.z;
      t.y = this.hero.physics.ground(t.x, t.z);
      t.root.position.set(t.x, t.y, t.z);
    }
    for (let i = 0; i < this.npcs.length; i++) {
      const p = this.npcs[i];
      const heroDist = distance(this.hero, p),
        near = heroDist < 2.6;
      const walking = this.routines[i].update(p, hour, dt, this.hero.physics, near, heroDist > 70);
      if (near && dt > 0) {
        const delta = Math.atan2(p.x - this.hero.x, p.z - this.hero.z) - p.root.rotation.y;
        p.root.rotation.y += Math.atan2(Math.sin(delta), Math.cos(delta)) * (1 - Math.exp(-dt * 8));
      }
      p.y = this.hero.physics.ground(p.x, p.z);
      p.root.position.set(p.x, p.y, p.z);
      const casts = shadows && heroDist < 25;
      const distant = heroDist > 25;
      const onScreen =
        heroDist < 60 &&
        (!frustum ||
          (frustum.intersectsSphere(this.probe.set(this.probeCenter.set(p.x, p.y + 1.1, p.z), 2.3)) &&
            (!distant || !this.occluders.hides(this.eye, p))));
      const appeared = !p.root.visible;
      p.root.visible = casts || onScreen;
      if (!p.root.visible) continue;
      p.actor!.setLod(casts, distant);
      this.npcTime[i] += dt;
      if (!appeared && (distant || !onScreen) && (this.frame + i) % 3 !== 0) continue;
      p.actor!.update(walking ? 'walk' : 'idle', this.npcTime[i], distant ? 0 : 2);
      this.npcTime[i] = 0;
    }
    this.closest = 3.1;
    this.autoPickup = autoPickup;
    this.nearest = null;
    const mode = this.progress.player.session?.type;
    const fightingBoss = mode === 'dungeon' || mode === 'raid';
    for (let i = 0; i < this.staticCount; i++) {
      const p = this.points[i];
      const d = distance(p, this.hero);
      if (this.cooldowns[p.id] > 0) {
        this.cooldowns[p.id] -= dt;
        if (this.cooldowns[p.id] <= 0) delete this.cooldowns[p.id];
      }
      const arenaProp = p.type === 'gate' || p.id === 'dungeon';
      p.visible =
        p === this.event
          ? this.remaining > 0
          : p === this.treasure
            ? !!buried
            : p.type === 'chest'
              ? !this.progress.chestOpened
              : !this.cooldowns[p.id] && !(fightingBoss && arenaProp);
      if (p.type === 'npc') {
        if (p.root.visible) this.activeCount++;
      } else if (p.type !== 'material' && p.type !== 'waypoint') {
        const casts = shadows && d < 24;
        p.root.visible =
          (p.visible || p.type === 'chest') &&
          d < 46 &&
          (casts ||
            !frustum ||
            frustum.intersectsSphere(this.probe.set(this.probeCenter.set(p.x, p.y + 1, p.z), 3)));
        if (p.type === 'chest') this.lid.visible = p.root.visible;
        if (p.root.visible) {
          p.root.castShadow = casts;
          this.activeCount++;
        }
      }
      if (!p.visible || d >= 46) continue;
      if (p.type === 'world' || p.type === 'treasure') p.root.rotation.y = seconds * 0.86 + p.x;
      if (d < 3.1) this.interact(p, d);
    }
    this.gathering.update(this.hero, dt, frustum, this.interact);
    // TypeScript cannot see assignments performed inside the spatial query callback.
    const nearest = this.nearest as ObjectPoint | null;
    let oreCount = 0;
    const oreArr = this.oreBatch.instanceMatrix.array as Float32Array;
    for (const p of this.ores) {
      if (!p.visible || distance(p, this.hero) >= 46) continue;
      if (
        frustum &&
        !frustum.intersectsSphere(this.probe.set(this.probeCenter.set(p.x, p.y + 0.5, p.z), 1.4))
      )
        continue;
      this.instMatrix.makeRotationY(seconds * 0.86 + p.x).setPosition(p.x, p.y, p.z);
      this.instMatrix.toArray(oreArr, oreCount * 16);
      oreCount++;
    }
    this.oreBatch.count = oreCount;
    this.oreBatch.visible = oreCount > 0;
    if (oreCount > 0) {
      this.oreBatch.instanceMatrix.clearUpdateRanges();
      this.oreBatch.instanceMatrix.addUpdateRange(0, oreCount * 16);
      this.oreBatch.instanceMatrix.needsUpdate = true;
    }
    let wpCount = 0;
    const wpArr = this.waypointBatch.instanceMatrix.array as Float32Array;
    for (const p of this.waypoints) {
      if (!p.visible) continue;
      const d = distance(p, this.hero);
      if (d >= 46) continue;
      if (
        frustum &&
        d >= 24 &&
        !frustum.intersectsSphere(this.probe.set(this.probeCenter.set(p.x, p.y + 1, p.z), 2.4))
      )
        continue;
      this.instMatrix.makeTranslation(p.x, p.y, p.z);
      this.instMatrix.toArray(wpArr, wpCount * 16);
      wpCount++;
    }
    this.activeCount += wpCount + oreCount + this.gathering.activeCount;
    this.waypointBatch.count = wpCount;
    this.waypointBatch.visible = wpCount > 0;
    this.waypointBatch.castShadow = shadows && wpCount > 0;
    if (wpCount > 0) {
      this.waypointBatch.instanceMatrix.clearUpdateRanges();
      this.waypointBatch.instanceMatrix.addUpdateRange(0, wpCount * 16);
      this.waypointBatch.instanceMatrix.needsUpdate = true;
    }
    this.open += ((this.progress.chestOpened ? 1 : 0) - this.open) * Math.min(1, dt * 6);
    this.lid.rotation.x = -1.73 * this.open;
    this.ring.visible = !!nearest && dt > 0;
    if (nearest) {
      const p = nearest;
      this.ring.position.set(p.x, p.y + 0.07, p.z);
      this.ring.scale.setScalar(1 + Math.sin(seconds * 5) * 0.06);
    }
    if (this.fishing > 0 && nearest?.type !== 'fish') {
      this.fishing = 0;
      this.notify('Pancing digulung');
    }
  }
  private interact = (p: ObjectPoint, d: number) => {
    const height = Math.abs(p.y - this.hero.y);
    if (height >= 2.9) return;
    const collect = p.type === 'material' || p.type === 'resource';
    if (
      collect &&
      this.autoPickup &&
      p.kind !== 'rareChest' &&
      p.kind !== 'chest' &&
      d <= 1.65 &&
      height < 1.25 &&
      this.hero.physics.line(this.hero, p)
    ) {
      if (this.gather(p)) return;
    }
    const score = d + (p.type === 'waypoint' ? 0.75 : p.type === 'treasure' ? -0.65 : 0);
    if (score < this.closest && (p.type !== 'treasure' || d <= 3) && this.hero.physics.line(this.hero, p)) {
      this.nearest = p;
      this.closest = score;
    }
  };
  private full() {
    const now = performance.now();
    if (now - this.lastFull > 2800) {
      this.notify('Tas penuh', 'Bongkar peralatan atau gunakan persediaan sebelum mengambil lagi.', 'error');
      this.lastFull = now;
    }
    return false;
  }
  private gather(p: ObjectPoint) {
    if (!p.visible) return false;
    if (p.type === 'resource') {
      if (p.kind === 'chest' || p.kind === 'rareChest') {
        if (!this.progress.inventory.acquire(p.item!)) return this.full();
        this.progress.event({ type: 'cache', target: p.id });
      } else {
        if (!this.progress.inventory.canAcquire(p.item!)) return this.full();
        this.progress.event({ type: 'material', target: p.item });
      }
      this.gathering.harvest(p);
    } else {
      if (!this.progress.inventory.canAcquire('material')) return this.full();
      this.cooldowns[p.id] = 40;
      p.visible = false;
      this.progress.event({ type: 'material' });
    }
    this.pickups++;
    this.fx(p.kind === 'chest' || p.kind === 'rareChest' ? 'loot' : 'spark', p, `+1 ${p.name}`);
    return true;
  }
  use() {
    const p = this.nearest;
    if (!p) return;
    switch (p.type) {
      case 'npc':
        this.speaking = villagers.find((v) => v.id === p.id)!;
        this.progress.event({ type: 'npc', target: p.id });
        this.page('talk');
        break;
      case 'door':
        this.page('inn');
        break;
      case 'service':
        this.page(services.find((s) => s.id === p.id)!.page);
        break;
      case 'treasure':
        if (this.progress.inventory.dig(this.hero)) {
          p.visible = false;
          this.nearest = null;
          this.fx('loot', p, 'Peti langka');
          this.notify('Harta ditemukan', 'Peti langka masuk ke tas.', 'reward');
        } else this.full();
        break;
      case 'resource':
      case 'material':
        if (this.gather(p)) this.nearest = null;
        break;
      case 'fish':
        if (this.fishing <= 0) {
          this.fishing = 3.4 + Math.random() * 2.9;
          this.nibble = 1.65;
          this.notify('Kail terpasang', 'Tunggu sampai tombol Tarik menyala.');
        } else if (this.fishing <= this.nibble) {
          if (!this.progress.inventory.canAcquire('fish')) {
            this.full();
            break;
          }
          this.fishing = 0;
          this.progress.event({ type: 'fish' });
          this.fx('spark', p, '+1 Ikan');
        } else {
          this.fishing = 0;
          this.notify('Terlalu cepat', 'Lempar lagi dan tunggu sampai berkilau.');
        }
        break;
      case 'relic':
        this.progress.event({ type: 'relic' });
        this.fx('spark', p);
        this.page('riddle');
        break;
      case 'chest':
        if (!this.progress.inventory.canAcquire('rareChest')) {
          this.full();
          break;
        }
        p.visible = false;
        this.progress.event({ type: 'treasure' });
        this.fx('loot', p);
        this.nearest = null;
        break;
      case 'world':
        if (!this.progress.inventory.canAcquire('material', 2)) {
          this.full();
          break;
        }
        this.progress.event({ type: 'world', target: String(++this.count) });
        this.fx('loot', p);
        this.remaining = 0;
        this.nearest = null;
        break;
      case 'waypoint':
        this.page('map');
        break;
      case 'gate':
        this.page('session');
        break;
      case 'stove':
        this.page('cook');
        break;
      default:
        this.page(p.type);
    }
  }
  dispose() {
    for (const p of this.points) {
      if (p.type !== 'material' && p.type !== 'waypoint') this.scene.remove(p.root);
      p.actor?.dispose();
    }
    this.gathering.dispose();
    this.oreBatch.dispose();
    this.waypointBatch.dispose();
    this.lid.geometry.dispose();
    this.ring.geometry.dispose();
    this.scene.remove(this.oreBatch, this.waypointBatch, this.lid, this.ring);
    for (const geo of this.props.values()) geo.dispose();
    for (const mat of this.materials) mat.dispose();
  }
}
