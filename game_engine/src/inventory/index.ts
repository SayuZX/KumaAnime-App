import type { Gear, Loot, Player, Rarity } from '../core/model';
import { itemName, recalculate, rewardText } from '../progression/catalog';
import { maxLevel, type Economy } from '../progression/economy';
import { distance, type Point } from '../world/atlas';
import {
  affix,
  definition,
  elementNames,
  enhanceCost,
  equippedId,
  gearDrop,
  gearLimit,
  isShared,
  maxUpgrade,
  owners,
  primaryValue,
  salvage,
  setText,
  slotNames,
  slots,
  statText,
  type Element,
  type Loadout,
  type WeaponType,
} from './equipment';
import { canUse, currency, isItem, itemIds, items, type Category, type Stack } from './items';
import { recipes } from './recipes';
import { caches } from './treasure';

export type BagState = {
  shared: Loadout;
  loadouts: Loadout[];
  locked: string[];
  favorites: string[];
  autoLock: boolean;
  recent: Record<string, number>;
  reserve: Record<string, number>;
  serial: number;
  attackTime: number;
  defenseTime: number;
  cache: number;
};
export type BagAction =
  | 'equip'
  | 'unequip'
  | 'use'
  | 'enhance'
  | 'favorite'
  | 'lock'
  | 'autoLock'
  | 'destroy'
  | 'dismantle'
  | 'craft';
export type BagEntry = {
  id: string;
  name: string;
  detail: string;
  icon: string;
  category: Category;
  primary: string;
  secondary: string;
  set: string;
  owner: string;
  rarity: Rarity;
  level: number;
  quantity: number;
  recent: number;
  locked: boolean;
  favorite: boolean;
  equipped: boolean;
  actions: readonly BagAction[];
  slot?: string;
  cost?: string;
};
export type BagResult = { ok: boolean; message: string; treasure?: Point };
const fail = (message: string): BagResult => ({ ok: false, message });
const done = (message: string): BagResult => ({ ok: true, message });
const unavailable = 'Barang tidak tersedia.';
const protectedItem = 'Barang terkunci, disukai, atau masih dipakai.';
const isGear = (entry: Gear | Stack): entry is Gear => 'upgrade' in entry;

export class Inventory {
  constructor(
    private readonly p: Player,
    private readonly economy: Economy,
    private readonly crafted: (id: string) => void,
    private readonly dug: () => void,
  ) {}

  get capacity() {
    return gearLimit;
  }
  get autoLock() {
    return this.p.bag.autoLock;
  }
  get weaponType(): WeaponType {
    return this.p.weapon ? definition(this.p.weapon).weapon! : 'sword';
  }
  get element(): Element {
    return this.p.weapon ? definition(this.p.weapon).element : 'physical';
  }
  get treasure(): Point | null {
    return caches[this.p.bag.cache] ?? null;
  }

  tick(seconds: number): void {
    const b = this.p.bag;
    if (b.attackTime === 0 && b.defenseTime === 0) return;
    const attack = b.attackTime;
    const defense = b.defenseTime;
    b.attackTime = attack - seconds > 1e-9 ? attack - seconds : 0;
    b.defenseTime = defense - seconds > 1e-9 ? defense - seconds : 0;
    if ((attack && !b.attackTime) || (defense && !b.defenseTime)) recalculate(this.p, this.economy.stats);
  }

  canAcquire(id: string, amount = 1): boolean {
    return this.economy.canAcquire(id, amount);
  }
  acquire(id: string, amount = 1): boolean {
    return this.economy.acquire(id, amount);
  }
  dig(at: Point): boolean {
    const treasure = this.treasure;
    if (!treasure || !(distance(treasure, at) <= 3) || !this.acquire('rareChest')) return false;
    this.p.bag.cache = -1;
    this.dug();
    return true;
  }
  markSeen(id: string): void {
    delete this.p.bag.recent[id];
  }

  private allowed(id: string, item: Gear | Stack, owner: string, equipped: boolean): BagAction[] {
    const b = this.p.bag;
    const actions: BagAction[] = ['favorite', 'lock'];
    const locked = b.locked.includes(id);
    const safe =
      !locked && !b.favorites.includes(id) && !owner && id !== 'blade0' && id !== 'mail0' && id !== 'saddle';
    if (isGear(item)) {
      if (equipped) actions.push('unequip');
      else if (!owner || isShared(item)) actions.push('equip');
      if ((!owner || equipped || isShared(item)) && item.upgrade < maxUpgrade) actions.push('enhance');
      if (safe) actions.push('dismantle');
    } else if (canUse(item) && !locked) actions.push('use');
    if (safe) actions.push('destroy');
    return actions;
  }

  get entries(): readonly BagEntry[] {
    const p = this.p;
    const b = p.bag;
    const entries: BagEntry[] = [];
    const counts = [0, 0, 0, 0, 0, 0];
    for (const slot of slots) {
      const id = equippedId(p, slot);
      if (id) counts[definition(id).set]++;
    }
    for (const gear of p.gear) {
      const { id, name, rarity, upgrade } = gear;
      const d = definition(id);
      const owner = owners(p, gear);
      const equipped = equippedId(p, d.slot) === id;
      const category = d.weapon
        ? 'Senjata'
        : ['ring', 'necklace', 'artifact'].includes(d.slot)
          ? 'Aksesori'
          : 'Pelindung';
      const bonus = gear.roll ? affix(gear) : null;
      const element = d.weapon ? elementNames[d.element] : '';
      entries.push({
        id,
        name,
        rarity,
        category,
        equipped,
        owner,
        slot: slotNames[d.slot],
        icon: d.weapon ?? d.slot,
        quantity: 1,
        level: upgrade,
        recent: b.recent[id] ?? 0,
        locked: b.locked.includes(id),
        favorite: b.favorites.includes(id),
        detail: d.detail,
        primary: statText(d.stat, primaryValue(gear)),
        secondary: bonus ? `${element ? element + ' · ' : ''}${statText(bonus.stat, bonus.amount)}` : element,
        set: setText(d.set, counts[d.set]),
        cost: upgrade < maxUpgrade ? rewardText(enhanceCost(gear)) : undefined,
        actions: this.allowed(id, gear, owner, equipped),
      });
    }
    for (const id of itemIds) {
      if (!p.items[id] || currency(id)) continue;
      const item: Stack = items[id];
      const seconds = item.effect === 'attack' ? b.attackTime : item.effect === 'defense' ? b.defenseTime : 0;
      entries.push({
        id,
        name: item.name,
        rarity: item.rarity,
        detail: item.detail,
        icon: item.icon,
        category: item.category,
        quantity: p.items[id],
        recent: b.recent[id] ?? 0,
        level: 0,
        locked: b.locked.includes(id),
        favorite: b.favorites.includes(id),
        equipped: false,
        owner: '',
        set: '',
        primary: `Tersimpan ×${p.items[id]}`,
        secondary: seconds ? `Aktif · ${Math.ceil(seconds)} dtk` : '',
        actions: this.allowed(id, item, '', false),
      });
    }
    return entries;
  }

  nextWeapon(): boolean {
    const { gear, weapon } = this.p;
    const start = gear.findIndex((g) => g.id === weapon);
    for (let i = 1; i <= gear.length; i++) {
      const next = gear[(start + i) % gear.length];
      if (next.id === weapon || next.slot !== 'weapon' || (!isShared(next) && owners(this.p, next))) continue;
      return this.perform('equip', [next.id]).ok;
    }
    return false;
  }

  perform(action: BagAction, ids: string[]): BagResult {
    const p = this.p;
    const b = p.bag;
    if (action === 'autoLock') {
      b.autoLock = !b.autoLock;
      return done(b.autoLock ? 'Kunci otomatis Epic ke atas aktif.' : 'Kunci otomatis nonaktif.');
    }
    if (!ids.length || ids.length > gearLimit || new Set(ids).size !== ids.length)
      return fail('Pilihan tidak sah.');
    if (ids.length > 1 && !['favorite', 'lock', 'destroy', 'dismantle'].includes(action))
      return fail('Pilih satu barang.');
    const id = ids[0];
    if (action === 'craft') {
      const recipe = recipes.craft.find((r) => r.id === id);
      if (!recipe) return fail('Resep tidak tersedia.');
      const reason = this.economy.problem(recipe.cost, [recipe.produces]);
      if (reason) return fail(reason);
      this.economy.spend(recipe.cost);
      this.economy.award([recipe.produces]);
      this.crafted(recipe.produces.id);
      this.economy.collectReserve();
      return done(`${itemName(recipe.produces.id)} dibuat.`);
    }
    const selected: Gear[] = [];
    const price: Loot[] = [];
    for (const key of ids) {
      const item = isItem(key)
        ? !currency(key) && p.items[key]
          ? items[key]
          : undefined
        : p.gear.find((g) => g.id === key);
      if (!item) return fail(unavailable);
      let owner = '';
      let equipped = false;
      if (isGear(item)) {
        selected.push(item);
        owner = owners(p, item);
        equipped = equippedId(p, definition(key).slot) === key;
      } else price.push({ id: key, amount: p.items[key] });
      if (!this.allowed(key, item, owner, equipped).includes(action)) {
        return fail(
          action === 'destroy' || action === 'dismantle' ? protectedItem : 'Tindakan tidak tersedia.',
        );
      }
    }
    const gear = selected[0];
    switch (action) {
      case 'lock':
      case 'favorite': {
        const list = action === 'lock' ? b.locked : b.favorites;
        const remove = ids.every((key) => list.includes(key));
        for (const key of ids) {
          const i = list.indexOf(key);
          if (remove) list.splice(i, 1);
          else if (i < 0) list.push(key);
        }
        return done(
          action === 'lock'
            ? remove
              ? 'Kunci dibuka.'
              : 'Barang dikunci.'
            : remove
              ? 'Dihapus dari favorit.'
              : 'Ditambahkan ke favorit.',
        );
      }
      case 'use':
        return this.use(id);
      case 'destroy':
      case 'dismantle': {
        const rewards: Loot[] = [];
        if (action === 'dismantle') {
          for (const g of selected) {
            const parts = salvage(g);
            const stack = rewards.find((r) => r.id === parts.id);
            if (stack) stack.amount += parts.amount;
            else rewards.push(parts);
          }
        }
        const reason = this.economy.problem(price, rewards, selected.length);
        if (reason) return fail(reason);
        this.economy.spend(price);
        for (const g of selected) {
          p.gear.splice(p.gear.indexOf(g), 1);
          this.economy.forget(g.id);
          const slot = definition(g.id).slot;
          if (b.shared[slot] === g.id) delete b.shared[slot];
        }
        this.economy.award(rewards);
        this.economy.collectReserve();
        return done(
          rewards.length ? `Dibongkar · ${rewardText(rewards)}` : `${ids.length} slot dikosongkan.`,
        );
      }
      case 'enhance': {
        const cost = enhanceCost(gear);
        const reason = this.economy.problem(cost);
        if (reason) return fail(reason);
        this.economy.spend(cost);
        gear.upgrade++;
        recalculate(p, this.economy.stats);
        this.economy.collectReserve();
        return done(`${gear.name} +${gear.upgrade}`);
      }
      case 'equip':
      case 'unequip': {
        const slot = definition(id).slot;
        const active = b.loadouts[p.character];
        if (action === 'unequip') active[slot] = '';
        else if (isShared(gear)) {
          b.shared[slot] = id;
          delete active[slot];
        } else active[slot] = id;
        recalculate(p, this.economy.stats);
        return done(`${gear.name} ${action === 'equip' ? 'dipakai' : 'dilepas'}.`);
      }
    }
  }

  private use(id: string): BagResult {
    if (!isItem(id)) return fail(unavailable);
    const item: Stack = items[id];
    const b = this.p.bag;
    const price = [{ id, amount: 1 }];
    const rewards: Loot[] = [];
    switch (item.effect) {
      case 'map':
        if (this.treasure) return fail('Temukan harta yang ditandai dahulu.');
        break;
      case 'attack':
        if (b.attackTime > 0) return fail('Tonik serangan masih aktif.');
        break;
      case 'defense':
        if (b.defenseTime > 0) return fail('Tonik pertahanan masih aktif.');
        break;
      case 'xp':
        if (this.p.level >= maxLevel) return fail('Level sudah maksimum.');
        rewards.push({ id: 'xp', amount: 140 });
        break;
      case 'chest':
      case 'rareChest': {
        const gear = gearDrop(item.effect === 'rareChest', Math.random(), Math.random());
        rewards.push({ id: gear.id, amount: 1 });
        break;
      }
    }
    const reason = this.economy.problem(price, rewards);
    if (reason) return fail(reason);
    this.economy.spend(price);
    this.economy.award(rewards);
    if (item.hp || item.stamina) this.economy.heal(item.hp ?? 0, item.stamina ?? 0);
    if (item.effect === 'attack' || item.effect === 'defense') {
      if (item.effect === 'attack') b.attackTime = 90;
      else b.defenseTime = 90;
      recalculate(this.p, this.economy.stats);
    }
    this.economy.collectReserve();
    if (item.effect === 'map') {
      b.cache = Math.floor(Math.random() * caches.length);
      return { ok: true, message: 'Harta ditandai di peta.', treasure: caches[b.cache] };
    }
    return done(rewards.length ? `Diperoleh · ${rewardText(rewards)}` : item.detail);
  }
}
