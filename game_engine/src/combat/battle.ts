import type { Feedback, Motion, Progression } from '../core/model';
import type { Element } from '../inventory/equipment';
import { angleTo, type Traveller } from '../physics/movement';
import { extent, regions, waterLevel, type Point } from '../world/atlas';
import { isSafe } from '../world/zones';
import { clearance, Foe, populate } from './foe';
import { Projectiles, type Projectile } from './projectiles';
import { roster } from './roster';
import { dist2, SpatialIndex, visible } from './space';
import {
  kinds,
  profile,
  reachFor,
  shoots,
  type AttackStage,
  type Strike,
  type StrikeProfile,
  type Weapon,
} from './strikes';

export { Foe } from './foe';
export type { Strike } from './strikes';
export const arenaEntry: Point = { x: regions.dungeon.x, z: regions.dungeon.z - 4 };

type Wound = Point & {
  fraction: number;
  frozen: number;
  mode?: Foe['mode'];
  aim?: Point;
  timer?: number;
  duration?: number;
  wave?: number;
  shotSpeed?: number;
  radius?: number;
  dodgeYaw?: number;
};
export type Encounter = {
  cooldown: Partial<Record<Strike, number>>;
  wounded: Record<string, Wound>;
  swing?: { kind: Strike; time: number; yaw: number; aim?: string; weapon: Weapon; element: Element };
  combo?: number;
  comboTime?: number;
  projectiles?: Projectile[];
  poison?: number;
  poisonTime?: number;
  combatTime?: number;
};

export class Battle {
  readonly enemies: Foe[];
  readonly boss = new Foe('sentinel', { x: 40, z: 61 }, true);
  readonly cooldown = { attack: 0, charged: 0, aerial: 0, dash: 0, heavy: 0, skill: 0, ultimate: 0 };
  lock: Foe | null = null;
  hitStop = 0;
  private readonly shots = new Projectiles();
  private readonly space = new SpatialIndex<Foe>();
  private readonly active: Foe[] = [];
  private readonly dead: Foe[] = [];
  private readonly candidates: Foe[] = [];
  private readonly byId = new Map<string, Foe>();
  private combo = 0;
  private comboTime = 0;
  private swing: StrikeProfile | null = null;
  private kind: Strike = 'attack';
  private time = 0;
  private yaw = 0;
  private weapon: Weapon = 'sword';
  private affinity: Element = 'physical';
  private aim: Foe | null = null;
  private guarding = false;
  private enteredRaid = false;
  private companion = 0;
  private combatTime = 0;
  private level: number;
  private poison = 0;
  private poisonTime = 0;

  constructor(
    private readonly hero: Traveller,
    private readonly progress: Progression,
    private readonly effect: Feedback,
    readonly defeated: Record<string, number>,
    private readonly random = Math.random,
  ) {
    this.level = progress.player.level;
    this.enemies = populate(hero.physics);
    this.enemies.push(this.boss);
    this.enteredRaid = progress.player.session?.type === 'raid';
    for (const e of this.enemies) {
      this.byId.set(e.id, e);
      e.reset(progress.player.level, this.enteredRaid);
      const remaining = defeated[e.id];
      if (Number.isFinite(remaining) && remaining > 0) {
        e.hp = 0;
        e.mode = 'dead';
        e.timer = e.duration = remaining;
        this.dead.push(e);
      } else this.space.place(e);
    }
    this.space.within(hero, 60, this.active);
  }
  checkpoint(): Encounter {
    const wounded: Encounter['wounded'] = {};
    for (const e of this.enemies) {
      if (e.mode === 'dead') continue;
      if (
        e.mode === 'patrol' &&
        e.hp === e.max &&
        ((!this.swing && !this.projectiles.length) || dist2(e, this.hero) > 400)
      )
        continue;
      wounded[e.id] = {
        x: e.x,
        z: e.z,
        fraction: e.hp / e.max,
        frozen: e.frozen,
        mode: e.mode,
        aim: { ...e.aim },
        timer: e.timer,
        duration: e.duration,
        wave: e.wave,
        shotSpeed: e.shotSpeed,
        radius: e.radius,
        dodgeYaw: e.dodgeYaw,
      };
    }
    return {
      wounded,
      cooldown: { ...this.cooldown },
      combo: this.combo,
      comboTime: this.comboTime,
      swing: this.swing
        ? {
            kind: this.kind,
            time: this.time,
            yaw: this.yaw,
            aim: this.aim?.id,
            weapon: this.weapon,
            element: this.affinity,
          }
        : undefined,
      projectiles: this.shots.active.map((p) => ({ ...p })),
      poison: this.poison,
      poisonTime: this.poisonTime,
      combatTime: Math.max(0, this.combatTime),
    };
  }
  resume(saved: Encounter) {
    for (const kind of kinds) {
      const left = saved.cooldown?.[kind];
      if (left !== undefined && Number.isFinite(left)) this.cooldown[kind] = Math.max(0, Math.min(10, left));
    }
    for (const e of this.enemies) {
      const state = saved.wounded?.[e.id];
      if (
        !state ||
        e.mode === 'dead' ||
        !(state.fraction > 0 && state.fraction <= 1) ||
        !(dist2(state, e.home) < 900) ||
        Math.abs(state.x) > extent ||
        Math.abs(state.z) > extent ||
        isSafe(state, clearance) ||
        this.hero.physics.ground(state.x, state.z) < waterLevel ||
        !this.hero.physics.free(state)
      )
        continue;
      e.x = state.x;
      e.z = state.z;
      e.setHealth(Math.max(1, Math.round(e.max * state.fraction)));
      e.frozen = Math.max(0, Math.min(2.9, state.frozen));
      e.wave = state.wave ?? 0;
      e.mode = state.mode === 'retreat' || state.mode === 'patrol' ? state.mode : 'chase';
      if (
        (state.mode === 'windup' || state.mode === 'attack' || state.mode === 'dodge') &&
        state.aim &&
        dist2(e, state.aim) < 400 &&
        state.timer &&
        state.duration &&
        state.timer <= state.duration &&
        state.duration <= 2
      ) {
        e.mode = state.mode;
        e.timer = state.timer;
        e.duration = state.duration;
        e.shotSpeed = state.shotSpeed ?? 0;
        e.radius = state.radius ?? roster[e.species].radius;
        e.aim.x = state.aim.x;
        e.aim.z = state.aim.z;
        e.dodgeYaw = state.dodgeYaw ?? 0;
        e.facing = angleTo(e, e.mode === 'dodge' ? this.hero : e.aim);
        if (e.mode === 'windup') e.warn(this.effect);
      }
      this.space.place(e);
    }
    this.space.within(this.hero, 60, this.active);
    this.combo = saved.combo === 1 || saved.combo === 2 || saved.combo === 3 ? saved.combo : 0;
    this.comboTime = Math.min(1.12, saved.comboTime ?? 0);
    this.poison = Math.min(3, saved.poison ?? 0);
    this.poisonTime = saved.poisonTime ?? 0;
    this.combatTime = Math.min(4, saved.combatTime ?? 0);
    if (saved.projectiles) this.shots.restore(saved.projectiles);
    const swing = saved.swing;
    if (swing && kinds.includes(swing.kind) && Number.isFinite(swing.yaw)) {
      const move = profile(swing.kind, this.combo || 1);
      if (swing.time >= 0 && swing.time < move.duration) {
        // Vitals already include the cost. Elapsed time, not a second strike(), owns the pending contact.
        this.swing = move;
        this.time = swing.time;
        this.kind = swing.kind;
        this.yaw = swing.yaw;
        this.weapon = swing.weapon;
        this.affinity = swing.element;
        this.aim = swing.aim ? (this.byId.get(swing.aim) ?? null) : null;
      }
    }
  }
  get focus() {
    return this.lock ?? this.aim;
  }
  get action(): Motion | null {
    if (this.swing) return this.kind === 'skill' || this.kind === 'ultimate' ? 'skill' : 'attack';
    return this.guarding ? 'guard' : null;
  }
  get engaged() {
    return this.combatTime > 0;
  }
  get activeCount() {
    return this.active.length;
  }
  get projectiles(): readonly Projectile[] {
    return this.shots.active;
  }
  get comboIndex() {
    return this.comboTime > 0 ? this.combo : 0;
  }
  get attackTime() {
    return this.time;
  }
  get attackDuration() {
    return this.swing?.duration ?? 0;
  }
  get attackPhase() {
    return this.swing ? this.time / this.swing.duration : 0;
  }
  get contactPhase() {
    return this.swing ? this.swing.contact / this.swing.duration : 0;
  }
  get strikeKind() {
    return this.kind;
  }
  get attackYaw() {
    return this.swing ? this.yaw : this.hero.facing;
  }
  get weaponType() {
    return this.swing ? this.weapon : this.progress.inventory.weaponType;
  }
  get element() {
    return this.swing ? this.affinity : this.progress.inventory.element;
  }
  get attackStage(): AttackStage {
    if (!this.swing) return 'idle';
    if (this.time < this.swing.execution) return 'anticipation';
    if (this.time < this.swing.contact) return 'execution';
    if (this.time < this.swing.recovery) return 'contact';
    return 'recovery';
  }
  get canCancel() {
    return !this.swing || this.time >= this.swing.recovery;
  }
  cancel() {
    if (!this.canCancel) return false;
    this.finish();
    return true;
  }
  private finish() {
    this.aim = this.swing = null;
    this.time = 0;
    this.kind = 'attack';
  }
  nearest(range: number, origin: Point = this.hero, requireSight = true) {
    let best: Foe | null = null,
      limit = range * range;
    const list = range > 60 ? this.enemies : this.space.within(origin, range, this.candidates);
    for (const e of list) {
      if (e.mode === 'dead') continue;
      const d = dist2(origin, e);
      if ((d < limit || (!best && d === limit)) && (!requireSight || visible(this.hero.physics, origin, e))) {
        best = e;
        limit = d;
      }
    }
    return best;
  }
  private target(range: number) {
    const h = this.hero;
    if (this.lock) {
      if (this.lock.mode !== 'dead' && dist2(h, this.lock) <= 324 && visible(h.physics, h, this.lock))
        return this.lock;
      this.lock = null;
    }
    let best: Foe | null = null,
      score = Infinity;
    const dx = -Math.sin(h.facing),
      dz = -Math.cos(h.facing);
    for (const e of this.space.within(h, range, this.candidates)) {
      const distance = Math.sqrt(dist2(h, e));
      const cost = distance - ((e.x - h.x) * dx + (e.z - h.z) * dz) * 0.42;
      if (cost < score && visible(h.physics, h, e)) {
        best = e;
        score = cost;
      }
    }
    return best;
  }
  strike(kind: Strike) {
    const hero = this.hero,
      v = hero.vital;
    if (this.swing || this.cooldown[kind] > 0 || hero.motion === 'dodge' || v.hp <= 0 || isSafe(hero))
      return false;
    if ((hero.motion === 'dash') !== (kind === 'dash') || (kind === 'aerial' && hero.grounded)) return false;
    const combo = kind === 'attack' ? (this.comboTime > 0 ? (this.combo % 3) + 1 : 1) : 0;
    const move = profile(kind, combo);
    if ((kind === 'ultimate' && v.energy < 100) || v.stamina < move.stamina) return false;
    this.kind = kind;
    this.swing = move;
    this.combo = combo;
    this.comboTime = combo ? 1.12 : 0;
    this.cooldown[kind] = move.cooldown;
    this.guarding = false;
    if (kind === 'ultimate') v.energy = 0;
    v.stamina -= move.stamina;
    if (kind === 'aerial') hero.plunge();
    this.weapon = this.progress.inventory.weaponType;
    this.affinity =
      kind === 'skill' ? 'frost' : kind === 'ultimate' ? 'fire' : this.progress.inventory.element;
    const reach = reachFor(move, kind, this.weapon);
    this.aim = this.target(reach + 1.4);
    this.yaw = this.aim ? angleTo(hero, this.aim) : hero.facing;
    if (this.aim && kind !== 'ultimate' && kind !== 'skill' && dist2(hero, this.aim) <= reach * reach)
      this.aim.evade(hero, this.random);
    return true;
  }
  private contact(move: StrikeProfile) {
    const hero = this.hero,
      kind = this.kind,
      stats = this.progress.stats;
    if (isSafe(hero) || hero.vital.hp <= 0) return;
    const reach = reachFor(move, kind, this.weapon);
    if (shoots(kind, this.weapon)) {
      const target = this.aim;
      const y = hero.y + 1;
      const slope = target
        ? (hero.physics.ground(target.x, target.z) + target.altitude + 0.85 - y) /
          Math.max(1, Math.sqrt(dist2(hero, target)))
        : 0;
      const p = this.shots.launch(
        hero,
        y,
        this.yaw,
        reach,
        y + slope * reach,
        this.weapon === 'bow' ? 29 : 21,
        this.affinity,
        '',
      );
      if (p) {
        p.crit = this.random() < stats.crit;
        p.damage = stats.attack * move.power * (p.crit ? 1.8 : 1);
        p.push = move.push;
        p.stop = move.stop;
        p.energy = 13;
        this.effect('spark', hero, undefined, 0.6);
      }
      return;
    }
    this.effect(kind === 'ultimate' ? 'fire' : kind === 'skill' ? 'frost' : 'slash', hero, undefined, reach);
    const dx = -Math.sin(this.yaw),
      dz = -Math.cos(this.yaw);
    const weaponPower = this.weapon === 'greatsword' && kind === 'heavy' ? 1.18 : 1;
    const power = stats.attack * move.power * weaponPower;
    for (const e of this.space.within(hero, reach + 1, this.candidates)) {
      const d2 = dist2(hero, e);
      if (e.mode === 'dodge' || d2 > (reach + (e.boss ? 1 : 0)) ** 2) continue;
      if (move.minDot > -1 && (e.x - hero.x) * dx + (e.z - hero.z) * dz < move.minDot * Math.sqrt(d2))
        continue;
      if (
        Math.abs(hero.y - hero.physics.ground(e.x, e.z) - e.altitude) > (e.boss ? 5 : 3.2) ||
        !visible(hero.physics, hero, e)
      )
        continue;
      const crit = this.random() < stats.crit;
      if (kind === 'skill') e.frozen = e.boss ? 1.25 : e.element === 'frost' ? 0.7 : 2.9;
      const energy = kind === 'ultimate' ? 0 : kind === 'skill' ? 7 : 13;
      this.hit(e, power * (crit ? 1.8 : 1), crit, this.affinity, move.push, move.stop, energy);
    }
  }
  private hit(
    e: Foe,
    power: number,
    crit: boolean,
    element: Element,
    push: number,
    stop: number,
    energy: number,
  ) {
    const stats = roster[e.species];
    const affinity = element === stats.weak ? 1.38 : element === stats.resists ? 0.67 : 1;
    const shatter = e.frozen > 0 && element !== 'frost' ? 1.25 : 1;
    this.damage(e, Math.max(1, Math.round(power * affinity * shatter)), crit);
    this.hero.vital.energy = Math.min(100, this.hero.vital.energy + energy);
    this.hitStop = Math.max(this.hitStop, stop + (crit ? 0.018 : 0));
    if (e.mode !== 'dead') {
      e.push(this.hero, push);
      this.space.place(e);
    }
  }
  assist(origin: Point) {
    if (isSafe(origin) || isSafe(this.hero)) return false;
    const e = this.nearest(5, origin);
    if (!e || e.mode === 'dodge' || dist2(this.hero, e) > 100) return false;
    this.damage(e, Math.round(this.progress.stats.attack * 0.55), false);
    return true;
  }
  private damage(e: Foe, amount: number, crit: boolean) {
    this.combatTime = 4;
    e.flash = 0.16;
    e.setHealth(Math.max(0, e.hp - amount));
    this.effect('hit', e, `${amount}${crit ? '!' : ''}`, crit ? 2 : 1);
    if (e.hp > 0) {
      if (e.mode === 'patrol') e.provoke(this.hero.physics);
      return;
    }
    e.mode = 'dead';
    e.timer = e.duration = e.boss ? 75 : e.rare ? 65 : e.elite ? 50 : 30;
    this.defeated[e.id] = e.timer;
    this.space.remove(e);
    this.dead.push(e);
    if (e === this.lock) this.lock = null;
    if (e === this.aim) this.aim = null;
    this.progress.loot(e.boss, e.species, e.elite || e.rare);
    this.progress.event({ type: 'kill', target: e.id });
    if (e.boss) {
      this.progress.event({ type: 'boss' });
      this.progress.event({ type: this.enteredRaid ? 'raid' : 'dungeon' });
      this.enteredRaid = false;
    }
    this.effect('loot', e, e.boss ? 'Penjaga tumbang' : `${e.name} tumbang`);
  }
  private attack(e: Foe) {
    const stats = roster[e.species];
    const damage = stats.damage + e.phase * 6 + e.level * 2 + (e.elite ? 3 : 0);
    const h = this.hero;
    if (e.shotSpeed > 0) {
      const y = h.physics.ground(e.x, e.z) + (e.boss ? 1.9 : 0.96);
      const endY = h.physics.ground(e.aim.x, e.aim.z) + 0.85;
      const shot = this.shots.launch(
        e,
        y,
        e.facing,
        Math.sqrt(dist2(e, e.aim)),
        endY,
        e.shotSpeed,
        stats.element,
        e.id,
      );
      if (shot) {
        shot.damage = damage;
        shot.blast = e.radius;
      }
      return;
    }
    const fx =
      e.element === 'fire'
        ? 'fire'
        : e.element === 'frost'
          ? 'frost'
          : e.element === 'shock'
            ? 'spark'
            : 'slash';
    this.effect(fx, e.aim, undefined, e.radius);
    if (dist2(e.aim, h) <= e.radius * e.radius && visible(h.physics, e, h)) this.hurt(e, damage);
  }
  private hurt(e: Foe, attack: number) {
    const h = this.hero,
      v = h.vital;
    if (h.invulnerable > 0 || isSafe(h) || h.y - h.physics.ground(h.x, h.z) > (e.boss ? 4 : 2.5)) return;
    let damage = Math.max(2, attack - this.progress.stats.defense);
    const guarded = this.guarding && v.stamina >= 8;
    if (guarded) {
      v.stamina -= 8;
      damage = Math.ceil(damage * 0.15);
      v.energy = Math.min(100, v.energy + 9);
    } else if (e.species === 'spider') {
      this.poison = 3;
      this.poisonTime = 0.85;
    } else if (e.element === 'frost' || e.element === 'shock') {
      v.stamina = Math.max(0, v.stamina - (e.element === 'frost' ? 16 : 6));
    }
    v.hp = Math.max(0, v.hp - damage);
    h.invulnerable = 0.33;
    this.combatTime = 3;
    this.effect('shock', h, `−${damage}`, guarded ? 0.45 : 1);
  }
  private advanceShots(dt: number) {
    const h = this.hero,
      world = h.physics;
    for (let i = this.shots.active.length - 1; i >= 0; i--) {
      const p = this.shots.active[i];
      if (!this.shots.trace(p, dt, world)) {
        this.shots.remove(i);
        continue;
      }
      if (p.source) {
        const source = this.byId.get(p.source);
        const contact = this.shots.contact(p, h, h.y + 0.86, 0.42);
        this.shots.move(p, Math.min(1, contact));
        if (p.life > 0 && contact === Infinity) continue;
        if (source) {
          this.effect(p.element === 'fire' ? 'fire' : 'spark', p, undefined, p.blast);
          if ((contact < Infinity || dist2(p, h) <= p.blast ** 2) && visible(world, p, h))
            this.hurt(source, p.damage);
        }
      } else {
        let first = Infinity,
          target: Foe | null = null;
        for (const e of this.space.within(p, 2 + dt * 30, this.candidates)) {
          if (e.mode === 'dodge') continue;
          const t = this.shots.contact(p, e, world.ground(e.x, e.z) + e.altitude + 0.85, e.boss ? 1.4 : 0.57);
          if (t < first) {
            first = t;
            target = e;
          }
        }
        this.shots.move(p, Math.min(1, first));
        if (target) this.hit(target, p.damage, p.crit, p.element, p.push, p.stop, p.energy);
        else if (p.life > 0) continue;
      }
      this.shots.remove(i);
    }
  }
  resetArena() {
    this.enteredRaid = this.progress.player.session?.type === 'raid';
    this.shots.clear();
    if (this.boss.mode === 'dead') this.dead.splice(this.dead.indexOf(this.boss), 1);
    this.boss.reset(this.progress.player.level, this.enteredRaid);
    this.space.place(this.boss);
    delete this.defeated[this.boss.id];
  }
  disengage() {
    this.lock = null;
    this.guarding = false;
    this.combatTime = this.comboTime = this.hitStop = this.poison = 0;
    this.finish();
    this.shots.clear();
    for (const e of this.enemies) {
      if (e.mode !== 'dead' && e.mode !== 'patrol') {
        e.reset(this.progress.player.level, this.enteredRaid);
        this.space.place(e);
      }
    }
  }
  private respawn(dt: number) {
    for (let i = this.dead.length - 1; i >= 0; i--) {
      const e = this.dead[i];
      e.timer -= dt;
      if (e.timer > 0) {
        this.defeated[e.id] = e.timer;
        continue;
      }
      delete this.defeated[e.id];
      this.dead.splice(i, 1);
      e.reset(this.progress.player.level, this.enteredRaid);
      this.space.place(e);
    }
  }
  update(dt: number, seconds: number, guard: boolean) {
    const h = this.hero,
      session = this.progress.player.session,
      sheltered = isSafe(h);
    if (this.level !== this.progress.player.level) {
      this.level = this.progress.player.level;
      for (const e of this.enemies) {
        if (e.mode === 'patrol' && e.hp === e.max) e.scale(this.level, this.enteredRaid);
      }
    }
    this.respawn(dt);
    if (this.combatTime > 0) this.combatTime -= dt;
    if (this.comboTime > 0) this.comboTime -= dt;
    if (this.companion > 0) this.companion -= dt;
    for (const kind of kinds) {
      if (this.cooldown[kind] > 0) this.cooldown[kind] = Math.max(0, this.cooldown[kind] - dt);
    }
    if (sheltered) {
      this.combatTime = this.poison = 0;
      this.lock = null;
      if (this.swing) this.finish();
      this.comboTime = 0;
      this.shots.clear();
    } else if (this.lock && (this.lock.mode === 'dead' || dist2(this.lock, h) > 324)) this.lock = null;
    this.guarding = !sheltered && guard && h.vital.stamina >= 8 && !this.swing;
    this.advanceShots(dt);
    if (this.swing) {
      const move = this.swing,
        previous = this.time;
      this.time += dt;
      // A plunge from a cliff holds the descending pose, then releases the contact frame at ground level.
      if (
        this.kind === 'aerial' &&
        previous < move.contact &&
        this.time >= move.contact &&
        !h.grounded &&
        h.y - h.physics.ground(h.x, h.z) > 0.42
      )
        this.time = move.contact - 0.001;
      if (previous < move.execution && this.aim && this.aim.mode !== 'dodge') this.yaw = angleTo(h, this.aim);
      if (previous < move.contact && this.time >= move.contact) this.contact(move);
      if (this.time >= move.duration) this.finish();
    }
    if (this.progress.player.pet && this.companion <= 0 && this.engaged) {
      const target = this.nearest(7);
      if (target && target.mode !== 'dodge') {
        this.companion = 3.2;
        this.damage(target, Math.round(this.progress.stats.attack * 0.44), false);
      }
    }
    if (this.poison > 0) {
      this.poisonTime -= dt;
      while (this.poison > 0 && this.poisonTime <= 0) {
        this.poison--;
        this.poisonTime += 0.85;
        h.vital.hp = Math.max(0, h.vital.hp - 2);
        this.effect('shock', h, 'Bisa −2', 0.25);
      }
    }
    if (
      !this.engaged &&
      h.vital.hp > 0 &&
      h.vital.hp < this.progress.stats.maxHp &&
      session?.type !== 'survival'
    )
      h.vital.hp = Math.min(this.progress.stats.maxHp, h.vital.hp + dt * 2.5);
    for (const e of this.active) {
      if (e.mode !== 'dead' && e.mode !== 'patrol' && dist2(h, e) > 3600) {
        e.reset(this.progress.player.level, this.enteredRaid);
        this.space.place(e);
      }
    }
    this.space.within(h, 60, this.active);
    for (const e of this.active) {
      const elapsed = e.simulationStep(dt, dist2(h, e) <= 625);
      if (!elapsed) continue;
      if (e.advance(elapsed, seconds, h, session?.type, sheltered, this.effect)) this.attack(e);
      if (e.returned(h)) e.reset(this.progress.player.level, this.enteredRaid);
      if (e.engaged) this.combatTime = 3;
      this.space.place(e);
    }
  }
}
