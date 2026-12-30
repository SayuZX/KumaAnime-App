import { Frustum, MathUtils, Matrix4, Scene } from 'three';
import { createProgress } from './progress';
import { gardenStage } from '../progression/catalog';
import { atmosphere, WorldClock } from './clock';
import type { Effect, Online, Progression, SessionType, Settings, Vital } from './model';
import { type Boot, type Input as HostMessage, type ProfileBadge, send } from '../bridge/host';
import { Display } from '../renderer/display';
import { lightingHour } from '../graphics/presets';
import { EffectManager } from '../effects/effect_manager';
import { AttackInput, attackFor } from '../player/controllers/combat';
import { isSafe, settlementAt, zoneAt } from '../world/zones';
import { Occluders } from '../environment/occluders';
import { Cast } from '../entities/cast';
import type { Actors } from '../entities/actors';
import { Orbit } from '../camera/orbit';
import { PhotoMode } from '../camera/photo';
import { GroundIndicator } from '../navigation/indicator';
import { Party, destination, type Pin } from '../player/party';
import { Simulation } from './simulation';
import { Input, type Action } from '../controls/input';
import { Soundscape } from '../audio/sound';
import { Collision, Traveller } from '../physics/movement';
import { distance, regions, regionAt, spawn, type Region, type Point, type Weather } from '../world/atlas';
import { ground, type Landscape } from '../world/landscape';
import { Objects } from '../world/objects';
import { arenaEntry, Battle } from '../combat/battle';
import { Hud, notify } from '../ui/hud';
import { Menu } from '../ui/menu';
import { $, local, text } from '../ui/design';
import { graphicsStatus } from '../ui/graphics';

export class Game {
  readonly progress: Progression;
  readonly hero: Traveller;
  readonly physics: Collision;
  readonly clock: WorldClock;
  readonly online: Online;
  readonly orbit: Orbit;
  readonly objects: Objects;
  readonly cast: Cast;
  readonly battle: Battle;
  readonly sound: Soundscape;
  readonly input: Input;
  readonly hud: Hud;
  readonly menu: Menu;
  readonly party: Party;
  readonly guest: boolean;
  badges: ProfileBadge[] = [];
  readonly photography: PhotoMode;
  private indicator: GroundIndicator;
  private simulation: Simulation;
  readonly combatInput = new AttackInput();
  private lastSafe = false;
  private tracking = '';
  private trackedFoe?: Battle['enemies'][number];
  private profileTime = 0;
  private thunder = 0;
  private thunderAt = Infinity;
  private saveDue = Infinity;
  private saveFailed = false;
  private disposed = false;
  private effects: EffectManager;
  private seconds = 0;
  private lastFrame = 0;
  private lastSave = 0;
  private lastPresence = 0;
  private actionId = 0;
  private lastLevel = 0;
  private hostPaused = false;
  private sleeping = false;
  private started = false;
  private raf = 0;
  private ending = false;
  private climateAt = 0;
  private summary = false;
  private renderMenu = false;
  private lastSession: SessionType | undefined;
  private owner = new AbortController();
  private frustum = new Frustum();
  private projScreen = new Matrix4();
  region: Region = 'meadow';
  route: Region | null = null;
  pin: Pin | null = null;
  get photo() {
    return this.photography?.active ?? false;
  }
  get photoGuides() {
    return this.photography.showIndicator;
  }
  get cinematic() {
    return this.orbit.cinematic && !this.battle.engaged;
  }
  hour = 10;
  weather: Weather = 'clear';
  constructor(
    boot: Boot,
    readonly settings: Settings,
    readonly display: Display,
    private scene: Scene,
    private land: Landscape,
    actors: Actors,
  ) {
    const save = boot.save;
    this.guest = boot.guest;
    const target = destination(save?.navigation);
    this.route = target.route;
    this.pin = target.pin;
    this.online = boot.online;
    this.land.setGuildStage(this.online.clan?.stage ?? 0);
    this.clock = new WorldClock(boot.guest, boot.online.calendar, save?.clock);
    if (boot.guest || save?.clock) this.online.calendar = this.clock.snapshot();
    this.sound = new Soundscape(settings);
    const vital: Vital = save?.vital ?? { hp: 120, stamina: 100, energy: 0 };
    this.progress = createProgress(
      save?.progress,
      this.online,
      (title, detail, kind) => {
        notify(title, detail, kind);
        if (kind === 'summary') this.summary = true;
        if (kind === 'reward' || kind === 'level') {
          this.party?.receive(title, detail);
          this.saveSoon();
          this.sound.play('spark', 0, 0.8);
          this.haptic(kind === 'level');
        }
      },
      (hp, stamina) => {
        const stats = this.progress.stats;
        vital.hp = Math.min(stats.maxHp, vital.hp + hp);
        vital.stamina = Math.min(stats.maxStamina, vital.stamina + stamina);
        this.feedback('heal', this.hero, undefined, 1.5);
      },
      this.clock.now,
      () => this.hero,
    );
    this.party = new Party(this.progress.player, save?.identity);
    this.land.setGardenStage(gardenStage(this.progress.player.collection));
    this.seconds = save?.worldSeconds ?? 0;
    this.lastLevel = this.progress.player.level;
    vital.hp = MathUtils.clamp(vital.hp, 1, this.progress.stats.maxHp);
    vital.stamina = MathUtils.clamp(vital.stamina, 0, this.progress.stats.maxStamina);
    this.physics = new Collision(land.blocks, ground);
    this.hero = new Traveller(this.physics, vital, save?.pos ?? spawn);
    if (!this.physics.free(this.hero, this.hero.y)) this.hero.warp(spawn);
    this.hero.facing = save?.pos?.facing ?? 0;
    this.simulation = new Simulation(this.hero);
    this.indicator = new GroundIndicator(scene);
    this.orbit = new Orbit(this.hero, settings.reduced || !!save);
    this.effects = new EffectManager(scene, display.viewport);
    this.battle = new Battle(this.hero, this.progress, this.feedback, save?.enemies ?? {});
    if (save?.combat) this.battle.resume(save.combat);
    this.cast = new Cast(scene, actors, this.hero, this.progress, this.battle);
    this.objects = new Objects(
      scene,
      actors,
      this.hero,
      this.progress,
      save?.cooldowns ?? {},
      notify,
      this.feedback,
      (page) => this.menu.open(page),
      new Occluders(land.sectors),
      this.orbit.camera.position,
    );
    if (save?.event) this.objects.resume(save.event);
    this.input = new Input(
      this.orbit,
      (action) => this.act(action),
      (page) => this.menu.open(page),
      () => this.sound.enable(),
      settings.controls,
      (index) => this.switchCharacter(index),
      () => this.switchWeapon(),
      (action) => this.combatInput.cancel(action),
    );
    const town = settlementAt(this.hero);
    this.region = town ?? regionAt(this.hero);
    this.lastSafe = !!town;
    this.progress.event({ type: 'explore', target: this.region });
    this.menu = new Menu(this);
    this.photography = new PhotoMode(this);
    this.hud = new Hud(this, (page) => this.menu.open(page));
    this.lastSession = this.progress.player.session?.type;
    this.cast.sync(this.online);
    this.applySettings();
    this.climate();
    this.objects.update(0, this.hour, this.seconds);
    const signal = this.owner.signal;
    document.addEventListener('visibilitychange', () => this.lifecycle(), { signal });
    window.addEventListener('resize', display.invalidateViewport, { signal });
    window.visualViewport?.addEventListener('resize', display.invalidateViewport, { signal });
    const observer = new ResizeObserver(display.invalidateViewport);
    observer.observe(display.renderer.domElement);
    signal.addEventListener('abort', () => observer.disconnect(), { once: true });
    window.addEventListener(
      'pagehide',
      (e) => {
        this.checkpoint();
        if (!e.persisted) this.dispose();
      },
      { signal },
    );
    window.addEventListener('pageshow', () => this.lifecycle(), { signal });
  }
  async start(firstFrame: () => void) {
    const d = this.display,
      cam = this.orbit.camera;
    while (!this.ending && !d.viewport.width && !d.resize(cam)) {
      await new Promise<number>((resolve) => requestAnimationFrame(resolve));
    }
    if (this.ending) return false;
    this.prepareFrame(0, false);
    // Draw the atlas while the driver links the scene. Never start the HUD
    // or accept a route until its navigation grid has been constructed.
    const linking = d.warmup(this.scene, cam);
    this.hud.mini.illustrate(this.land.sectors, this.objects.points, this.land.blocks);
    await linking;
    if (this.ending || d.renderer.getContext().isContextLost()) return false;
    firstFrame();
    if (d.resize(cam)) this.prepareFrame(0);
    else if (!this.menu.visible) this.hud.update(0);
    this.drawFrame(0);
    if (this.ending || d.renderer.getContext().isContextLost()) return false;
    this.started = true;
    if (!this.sleeping) this.raf = requestAnimationFrame(this.loop);
    send({ type: 'loaded' });
    this.checkpoint();
    if (this.progress.player.session) notify('Sesi dilanjutkan', this.progress.player.session.objective);
    return true;
  }
  private climate() {
    const now = atmosphere(this.seconds);
    this.hour = now.hour;
    this.weather = now.weather;
    if (this.clock.advanceLocal()) this.progress.sync(this.clock.calendar);
    this.climateAt = this.seconds + 0.5;
  }
  applySettings() {
    this.renderMenu = true;
    this.display.configure();
    this.orbit.sensitivity = this.settings.controls.camera;
    this.input.configure(this.settings.controls);
    this.sound.volume();
    document.body.classList.toggle('reduced', this.settings.reduced);
  }
  setProfile(active: boolean) {
    if (this.orbit.profile === active) return;
    this.orbit.profile = active;
    this.profileTime = this.settings.reduced ? 0 : 0.95;
    this.renderMenu = true;
  }
  suspendControls() {
    this.input.enable(false);
    this.simulation.snap();
  }
  resumeControls() {
    this.lastFrame = 0;
    this.input.enable(!this.sleeping);
  }
  switchCharacter(index: number) {
    if (
      this.sleeping ||
      this.photo ||
      this.ending ||
      this.battle.action ||
      this.hero.motion === 'dodge' ||
      this.hero.motion === 'dash'
    ) {
      notify('Tunggu aksi selesai');
      return;
    }
    if (!this.party.switchTo(index, this.progress)) return;
    this.feedback('warp', this.hero, this.party.active.name);
    this.refreshStyle();
    this.checkpoint();
  }
  switchWeapon() {
    if (this.sleeping || this.photo || this.ending || this.battle.action) return;
    if (!this.progress.inventory.nextWeapon()) {
      notify('Belum ada senjata lain', 'Cari senjata di peti atau kalahkan roh bara.');
      return;
    }
    this.refreshStyle();
    this.checkpoint();
  }
  rest(hour: number) {
    if (this.battle.engaged || this.progress.player.session || this.objects.nearest?.type !== 'door') {
      notify('Akhiri sesi atau pertempuran sebelum beristirahat.');
      return false;
    }
    const now = atmosphere(this.seconds).hour;
    this.seconds += ((hour - now + 24) % 24 || 24) * 60;
    this.climate();
    this.hero.vital.hp = this.progress.stats.maxHp;
    this.hero.vital.stamina = this.progress.stats.maxStamina;
    this.feedback('heal', this.hero, 'Istirahat selesai');
    return true;
  }
  refreshStyle() {
    this.renderMenu = true;
    this.land.setGardenStage(gardenStage(this.progress.player.collection));
    const v = this.hero.vital,
      s = this.progress.stats;
    v.hp = Math.min(v.hp, s.maxHp);
    v.stamina = Math.min(v.stamina, s.maxStamina);
    this.hud.refresh();
  }
  private haptic(heavy: boolean) {
    if (this.settings.haptics) send({ type: 'haptic', heavy });
  }
  private feedback = (kind: Effect, at: Point, label?: string, strength = 1) => {
    const range = distance(this.hero, at),
      yaw = this.orbit.yaw;
    const pan =
      ((at.x - this.hero.x) * Math.cos(yaw) - (at.z - this.hero.z) * Math.sin(yaw)) / Math.max(4, range);
    if (range > 45 && kind !== 'warning') return;
    this.sound.play(kind, MathUtils.clamp(pan, -1, 1), Math.max(0.15, 1 - range / 22));
    if ((kind === 'spark' || kind === 'loot') && label?.startsWith('+')) this.hud.pickup(label);
    if (kind === 'shock' || kind === 'hit' || kind === 'loot') {
      this.orbit.impact((kind === 'shock' ? 0.16 : 0.053) * strength);
      this.haptic(kind === 'shock' || strength > 1);
      if (kind === 'shock' && !this.settings.reduced) {
        const veil = $('vignette');
        veil.classList.remove('hurt');
        requestAnimationFrame(() => veil.classList.add('hurt'));
      }
    }
    this.effects.spawn(
      kind,
      at,
      at === this.hero ? this.hero.y : ground(at.x, at.z),
      label,
      strength,
      this.settings.reduced,
    );
  };
  act(key: Action) {
    if (this.menu.visible || this.sleeping || this.photo || this.ending) return;
    const h = this.hero,
      b = this.battle;
    switch (key) {
      case 'attack':
      case 'heavy':
      case 'skill':
      case 'ultimate': {
        if (isSafe(h)) return this.input.clearCombat();
        const kind = key === 'attack' ? attackFor(h.motion) : key;
        if (kind === 'ultimate' && h.vital.energy < 100)
          return notify('Surya belum penuh', 'Serang atau tangkis untuk mengisi energi.');
        if ((kind === 'skill' && h.vital.stamina < 16) || (kind === 'heavy' && h.vital.stamina < 18))
          return notify('Stamina kurang');
        if (this.combatInput.press(kind, b)) this.actionId++;
        break;
      }
      case 'guard':
        if (isSafe(h)) this.input.clearCombat();
        break;
      case 'emote':
        h.emote();
        this.actionId++;
        break;
      case 'jump':
        h.jump();
        break;
      case 'dash':
      case 'dodge': {
        const yaw = this.input.force > 0.09 ? this.input.yaw : h.facing + (key === 'dash' ? 0 : Math.PI);
        if (b.canCancel && h.dodge(key === 'dash', yaw)) {
          b.cancel();
          this.combatInput.reset();
          this.feedback('ring', h);
        }
        break;
      }
      case 'lock':
        if (isSafe(h)) return;
        if (b.lock) b.lock = null;
        else {
          b.lock = b.nearest(17);
          if (!b.lock) notify('Tidak ada target dalam jangkauan');
        }
        break;
      case 'use':
        if (!this.objects.nearest) {
          notify('Dekati benda atau warga untuk berinteraksi.');
          break;
        }
        this.objects.use();
        this.hud.refresh();
        this.checkpoint();
        break;
    }
  }
  private warp(at: Point) {
    this.battle.disengage();
    this.hero.warp(at);
    this.hero.facing = 0;
    this.orbit.snap(0);
    this.simulation.snap();
    this.combatInput.reset();
    this.route = this.pin = null;
    this.feedback('warp', at, undefined, 2.4);
    this.objects.update(0, this.hour, this.seconds);
  }
  travel(region: Region) {
    if (!this.progress.player.discovered.includes(region)) return false;
    if (this.battle.engaged || this.progress.player.session?.type === 'survival') {
      notify('Teleportasi terkunci', 'Keluar dari pertempuran atau selesaikan sesi bertahan hidup.', 'error');
      return false;
    }
    this.warp(regions[region]);
    return true;
  }
  startSession(type: SessionType, minutes: number) {
    if (this.progress.player.session) return false;
    if (this.battle.engaged) {
      notify('Selesaikan pertempuran dahulu');
      return false;
    }
    this.progress.start(type, minutes);
    if (!this.progress.player.session) return false;
    this.lastSession = type;
    if (type === 'dungeon' || type === 'raid') {
      this.warp(arenaEntry);
      this.battle.resetArena();
      this.orbit.snap(Math.PI);
      this.hero.facing = Math.PI;
      this.simulation.snap();
    } else if (type === 'survival') this.warp(regions.forest);
    return true;
  }
  receive(message: Exclude<HostMessage, Boot>) {
    switch (message.type) {
      case 'viewport': {
        const style = document.documentElement.style;
        for (const edge of ['top', 'right', 'bottom', 'left'] as const) {
          const name = `--host-${edge}`;
          const value = `${message.insets[edge]}px`;
          if (style.getPropertyValue(name) !== value) style.setProperty(name, value);
        }
        this.display.invalidateViewport();
        break;
      }
      case 'badges':
        if (this.guest) break;
        this.badges = message.badges;
        if (this.menu.visible && (this.menu.current === 'profile' || this.menu.current === 'more')) this.menu.redraw();
        break;
      case 'online':
        Object.assign(this.online, message.online);
        if ((!this.online.connected || !this.online.guild) && this.online.peers.length) this.online.peers = [];
        if ('clan' in message.online) this.land.setGuildStage(this.online.clan?.stage ?? 0);
        if (message.online.calendar) {
          this.clock.update(message.online.calendar);
          this.progress.sync(message.online.calendar);
        } else if (message.online.connected === false && this.online.calendar) {
          this.clock.disconnect();
          this.progress.sync(this.clock.calendar);
        }
        if (message.online.peers || !this.online.connected || !this.online.guild) this.cast.sync(this.online);
        this.menu.serverChange(!!message.online.peers && !('connected' in message.online));
        break;
      case 'status':
        notify(message.message);
        break;
      case 'pause':
      case 'resume':
        this.hostPaused = message.type === 'pause';
        this.lifecycle();
        break;
      case 'back':
        if (this.photo) this.photography.back();
        else this.menu.back();
        break;
    }
  }
  private lifecycle() {
    const asleep = document.hidden || this.hostPaused;
    if (asleep === this.sleeping || this.ending) return;
    this.sleeping = asleep;
    for (const id of ['menu', 'hud', 'view', 'photography']) $(id).inert = asleep;
    this.input.enable(!asleep && !this.menu.visible && !this.photo);
    if (asleep) {
      window.dispatchEvent(new Event('nova-suspend'));
      this.checkpoint();
      this.sound.pause();
      cancelAnimationFrame(this.raf);
    } else {
      if (!this.menu.pausedByUser) this.sound.resume();
      this.display.invalidateViewport();
      this.renderMenu = true;
      this.lastFrame = 0;
      if (this.started) this.raf = requestAnimationFrame(this.loop);
    }
  }
  private saveSoon() {
    this.saveDue = Math.min(this.saveDue, performance.now() + 1200);
  }
  checkpoint(exit = false, logout = false) {
    if (this.ending) return false;
    const p = this.hero;
    const accepted = send({
      type: exit ? 'exit' : 'save',
      logout: exit && logout && !this.guest,
      save: {
        version: 1,
        pos: { x: p.x, z: p.z, facing: p.facing },
        vital: p.vital,
        progress: this.progress.save(),
        settings: this.settings,
        identity: this.party.identity,
        navigation: { pin: this.pin, route: this.route },
        clock: this.clock.snapshot(),
        worldSeconds: this.seconds,
        cooldowns: this.objects.cooldowns,
        enemies: this.battle.defeated,
        combat: this.battle.checkpoint(),
        event: this.objects.checkpoint(),
      },
    });
    if (!accepted) {
      if (!this.saveFailed || this.menu.visible) {
        notify(local('Progres belum tersimpan', 'Progress not saved'),
          local('Periksa ruang dan izin penyimpanan browser, lalu coba lagi.', 'Check browser storage and permissions, then retry.'), 'error');
      }
      this.saveFailed = true;
      this.saveDue = performance.now() + 30000;
      return false;
    }
    if (this.saveFailed) notify(local('Progres tersimpan di browser.', 'Progress saved in this browser.'));
    this.saveFailed = false;
    this.lastSave = performance.now();
    this.saveDue = Infinity;
    if (exit) {
      this.suspendControls();
      this.ending = true;
      cancelAnimationFrame(this.raf);
      this.sound.pause();
    }
    return true;
  }
  private step = (dt: number) => {
    const h = this.hero,
      b = this.battle,
      p = this.progress.player;
    if (b.hitStop > 0) {
      b.hitStop = Math.max(0, b.hitStop - dt);
      return;
    }
    this.seconds += dt;
    if (this.seconds >= this.climateAt) this.climate();
    if (!this.lastSafe && this.combatInput.update(dt, this.input.attack, b, h.vital)) this.actionId++;
    b.update(dt, this.seconds, !this.lastSafe && this.input.guard);
    const force = this.input.force,
      footfall = h.footfall;
    h.move(
      dt,
      force > 0 ? this.input.yaw : h.facing,
      force,
      this.input.sprint,
      this.progress.stats,
      p.mounted,
      b.action,
      b.focus,
    );
    if (h.footfall !== footfall) {
      this.sound.footstep(h.surface, h.landed);
      if (!this.settings.reduced && this.display.graphics.particles > 0)
        this.effects.step(h, h.y, h.surface === 'water');
    }
    if (h.fallDamage > 0) this.feedback('shock', h, `−${h.fallDamage}`);
    if (this.seconds >= this.thunderAt) {
      if (this.weather === 'storm') this.sound.thunder();
      this.thunderAt = Infinity;
    }
    if (h.vital.hp <= 0) {
      if (p.session) this.progress.end();
      h.vital.hp = this.progress.stats.maxHp;
      h.vital.stamina = this.progress.stats.maxStamina;
      this.warp(spawn);
      notify('Kembali ke Padang Luma', 'Perlengkapan dan hasil perjalanan tetap aman.');
    }
    const town = settlementAt(h),
      next = town ?? regionAt(h),
      safe = !!town;
    if (next !== this.region || safe !== this.lastSafe) this.hud.announce(next, zoneAt(h));
    if (safe && !this.lastSafe) {
      this.input.clearCombat();
      b.lock = null;
    }
    this.lastSafe = safe;
    if (next !== this.region) {
      this.region = next;
      if (!p.discovered.includes(next)) {
        if (!b.engaged && !this.settings.reduced) this.orbit.enterRegion();
        this.saveSoon();
      }
      this.progress.event({ type: 'explore', target: next });
    }
    if (this.tracking !== (this.pin?.follow ?? '')) {
      this.tracking = this.pin?.follow ?? '';
      this.trackedFoe = this.tracking ? b.enemies.find((e) => e.id === this.tracking) : undefined;
    }
    if (this.pin?.follow) {
      const foe = this.trackedFoe;
      if (!foe || foe.mode === 'dead') {
        notify('Pelacakan selesai', this.pin.name);
        this.pin = null;
        this.hud.refresh();
        this.saveSoon();
      } else {
        this.pin.x = foe.x;
        this.pin.z = foe.z;
      }
    }
    const target = this.pin ?? (this.route ? this.objects.waypoint(this.route) : null);
    if (target && !this.pin?.follow && distance(h, target) < 1.75) {
      notify('Tiba di tujuan', target.name);
      this.route = this.pin = null;
      this.hud.refresh();
      this.saveSoon();
    }
    this.progress.tick(dt);
    if (this.lastSession === 'raid' && p.session?.type !== 'raid' && b.boss.mode !== 'dead')
      this.battle.resetArena();
    this.lastSession = p.session?.type;
    if (p.level !== this.lastLevel) {
      this.lastLevel = p.level;
      this.feedback('warp', h, 'Level ' + p.level, 2.8);
    }
  };
  get lightHour() {
    return lightingHour(this.display.graphics.daylight, this.hour);
  }
  private prepareFrame(dt: number, updateHud = true) {
    const p = this.hero,
      player = this.progress.player,
      d = this.display,
      cam = this.orbit.camera,
      shadows = d.renderer.shadowMap.enabled;
    const paused = this.menu.visible || this.photo;
    const pose = paused ? p : this.simulation.rendered;
    const worldDt = paused ? 0 : dt;
    this.orbit.update(dt, this.battle.lock, this.settings.reduced, pose);
    this.projScreen.multiplyMatrices(cam.projectionMatrix, cam.matrixWorldInverse);
    this.frustum.setFromProjectionMatrix(this.projScreen);
    this.land.update(
      pose,
      worldDt,
      this.lightHour,
      this.weather,
      d.quality,
      this.clock.calendar.theme,
      player.house,
      this.frustum,
      d.graphics,
      this.settings.reduced,
    );
    if (this.thunder !== this.land.thunder) {
      this.thunder = this.land.thunder;
      this.thunderAt = this.seconds + 0.68;
    }
    const pickups = this.objects.pickups;
    this.objects.update(
      worldDt,
      this.hour,
      this.seconds,
      this.frustum,
      shadows,
      !paused && this.settings.autoPickup,
    );
    if (this.objects.pickups !== pickups) {
      this.hud.refresh();
      this.saveSoon();
    }
    const animationDt = this.battle.hitStop > 0 ? 0 : this.menu.visible ? dt : worldDt;
    this.cast.update(animationDt, this.frustum, shadows, d.graphics.character, pose);
    this.effects.update(
      worldDt,
      this.weather,
      d.quality,
      cam,
      cam.position,
      this.settings.reduced,
      this.lightHour,
      d.graphics.particles,
      p,
      this.battle,
      this.cast.weaponTip,
      this.frustum,
    );
    if (updateHud && !this.menu.visible) this.hud.update(dt);
    this.indicator.update(this, dt, this.hud.target);
  }
  private drawFrame(dt: number) {
    const d = this.display,
      cam = this.orbit.camera;
    d.render(this.scene, cam, dt, this.lightHour, this.settings.reduced);
    if (d.graphics.monitor)
      d.track(
        this.cast.activeCount + this.objects.activeCount,
        this.battle.activeCount,
        this.land.activeCount,
      );
    if (this.photo) this.photography.present(d.renderer.domElement);
  }
  private loop = (ms: number) => {
    if (this.ending || this.sleeping) return;
    this.raf = requestAnimationFrame(this.loop);
    const menu = this.menu.visible;
    const transition = this.profileTime > 0;
    const due = this.display.frame(ms, (menu && !transition) || this.photography.reviewing);
    // A buffer resize clears WebGL. Repaint it in this frame, even below the idle menu FPS cap.
    const resized = this.display.resize(this.orbit.camera);
    if ((!due && !resized) || !this.display.viewport.width) return;
    if (resized && menu && this.menu.current === 'graphics') text($('graphics-status'), graphicsStatus(this));
    const elapsed = this.lastFrame === 0 ? 1 / 60 : Math.min(0.1, (ms - this.lastFrame) / 1000);
    this.profileTime = Math.max(0, this.profileTime - elapsed);
    this.lastFrame = ms;
    if (menu) {
      if (this.clock.advanceLocal()) this.progress.sync(this.clock.calendar);
      this.progress.tick(0);
      this.menu.tick(ms);
    } else if (!this.photo) {
      this.simulation.advance(elapsed, this.step);
      this.sound.tick(this.region, this.hour < 6 || this.hour > 18, this.battle.engaged);
    }
    if (this.summary) {
      this.summary = false;
      if (!this.menu.visible) this.menu.open('session');
      this.checkpoint();
    }
    if (ms >= this.saveDue || (!this.saveFailed && ms - this.lastSave >= 30000 && !menu && !this.photo)) this.checkpoint();
    if (this.online.connected && this.online.guild && ms - this.lastPresence >= 1500) {
      this.lastPresence = ms;
      const { x, y, z, facing, motion } = this.hero;
      send({
        type: 'presence',
        pose: { x, y, z, facing, motion, coat: this.progress.player.appearance.coat, action: this.actionId },
      });
    }
    if (resized || (!menu && !this.photography.reviewing) || transition || this.renderMenu) {
      this.prepareFrame(elapsed);
      this.drawFrame(elapsed);
      this.renderMenu = false;
    }
  };
  dispose() {
    if (this.disposed) return;
    this.disposed = this.ending = true;
    this.owner.abort();
    cancelAnimationFrame(this.raf);
    this.menu.dispose();
    this.hud.dispose();
    this.photography.dispose();
    this.indicator.dispose();
    this.input.dispose();
    this.sound.dispose();
    this.effects.dispose();
    this.objects.dispose();
    this.cast.dispose();
    this.land.dispose();
    this.physics.dispose();
    this.display.dispose();
  }
}
