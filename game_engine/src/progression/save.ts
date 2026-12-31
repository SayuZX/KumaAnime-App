import type { Gear, Loot, Player, Session, Summary } from '../core/model';
import { regionIds, type Region, type Theme } from '../world/atlas';
import type { Entry, JournalSave } from '../quests/journal';
import { questGoals } from '../quests/stories';
import {
  definition,
  gearLimit,
  heroes,
  isShared,
  maxUpgrade,
  rollGear,
  slots,
  template,
  type Loadout,
} from '../inventory/equipment';
import { currency, isItem, itemIds, stackLimit } from '../inventory/items';
import { caches } from '../inventory/treasure';
import { nextXp, pets, roofs, skills } from './catalog';
import { maxLevel, maxTokens } from './economy';
import { cosmetics, themes } from './season';
import { isSessionType, newSession } from './sessions';

export type Save = JournalSave & {
  player: Player;
  seasonStart: number;
  lastTime: number;
  theme: Theme;
  dailyDone: boolean;
  chestOpened: boolean;
  sessionSeen: string[];
  serial: number;
  trace: { seq: number; at: number; kind: string; target: string; x: number; z: number }[];
};

function record(value: unknown): Record<string, unknown> {
  return value !== null && typeof value === 'object' && !Array.isArray(value)
    ? (value as Record<string, unknown>)
    : {};
}
function integer(value: unknown, fallback = 0, max = Number.MAX_SAFE_INTEGER): number {
  return typeof value === 'number' && Number.isSafeInteger(value) && value >= 0 && value <= max
    ? value
    : fallback;
}
function text(value: unknown): string {
  return typeof value === 'string' ? value : '';
}
function strings(value: unknown): string[] {
  return Array.isArray(value) ? [...new Set(value.filter((s): s is string => typeof s === 'string'))] : [];
}

function restoreInventory(
  raw: Record<string, unknown>,
  fresh: boolean,
): Pick<Player, 'bag' | 'gear' | 'items'> {
  const data = record(raw.bag);
  const items: Record<string, number> = {};
  const savedItems = record(raw.items);
  const starter: Record<string, number> = {
    gold: 75,
    seed: 2,
    potion: 2,
    herb: 2,
    fruit: 1,
    wood: 2,
    stone: 1,
    flower: 1,
    flour: 1,
    salt: 2,
    tonic: 1,
    stirFry: 1,
    chest: 1,
    map: 1,
  };
  const keys = new Set<string>();
  const reserve: Record<string, number> = {};
  for (const [id, count] of Object.entries(record(data.reserve))) {
    if ((isItem(id) || template(id)) && integer(count)) reserve[id] = integer(count);
  }
  for (const id of itemIds) {
    const amount = integer(savedItems[id], fresh ? (starter[id] ?? 0) : 0);
    // Migrate older uncapped stacks without discarding the excess on a subsequent save.
    items[id] = Math.min(stackLimit(id), amount);
    if (amount > items[id] && !raw.bag) reserve[id] = amount - items[id];
    if (items[id] && !currency(id)) keys.add(id);
  }
  const gear: Gear[] = [];
  let serial = integer(data.serial, 0, Number.MAX_SAFE_INTEGER - gearLimit);
  const savedGear = Array.isArray(raw.gear) ? raw.gear : [];
  for (const base of ['blade0', 'mail0']) {
    const saved = record(savedGear.find((g) => record(g).id === base));
    gear.push({ ...template(base)!, upgrade: integer(saved.upgrade, 0, maxUpgrade) });
    keys.add(base);
  }
  if (fresh) {
    for (const id of ['helmet0', 'gloves0', 'boots0', 'ring0']) {
      gear.push(rollGear(template(id)!, ++serial));
    }
  }
  for (const entry of savedGear) {
    if (keys.size >= gearLimit) break;
    const saved = record(entry);
    const id = text(saved.id);
    if (keys.has(id)) continue;
    const match = /^([a-zA-Z]+\d*)(?:#([1-9]\d{0,14}))?$/.exec(id);
    if (!match) continue;
    const base = template(match[1]);
    if (!base || (!match[2] && !isShared(base))) continue;
    const g: Gear = { ...base, id, upgrade: integer(saved.upgrade, 0, maxUpgrade) };
    if (match[2]) {
      g.roll = integer(saved.roll, 1, 100) || 1;
      serial = Math.max(serial, Number(match[2]));
    }
    keys.add(id);
    gear.push(g);
  }
  const shared: Loadout = {};
  const old = raw.bag ? record(data.shared) : raw;
  for (const slot of ['weapon', 'armor'] as const) {
    const selected = gear.find((g) => g.id === old[slot] && isShared(g) && g.slot === slot);
    shared[slot] = selected?.id ?? (slot === 'weapon' ? 'blade0' : 'mail0');
  }
  const owned = new Set<string>();
  const loadouts = heroes.map((_, index): Loadout => {
    const loadout: Loadout = {};
    const saved = record(Array.isArray(data.loadouts) ? data.loadouts[index] : null);
    for (const slot of slots) {
      const id = saved[slot];
      if (id === '') loadout[slot] = '';
      if (typeof id !== 'string' || !id || owned.has(id)) continue;
      const g = gear.find((g) => g.id === id);
      if (!g || isShared(g) || definition(id).slot !== slot) continue;
      loadout[slot] = id;
      owned.add(id);
    }
    return loadout;
  });
  const recent: Record<string, number> = {};
  for (const [id, count] of Object.entries(record(data.recent))) {
    if (keys.has(id) && integer(count)) recent[id] = Math.min(integer(count), items[id] ?? 1);
  }
  const timer = (value: unknown) => (typeof value === 'number' && value > 0 && value <= 90 ? value : 0);
  return {
    gear,
    items,
    bag: {
      shared,
      loadouts,
      serial,
      recent,
      reserve,
      locked: strings(data.locked).filter((id) => keys.has(id)),
      favorites: strings(data.favorites).filter((id) => keys.has(id)),
      autoLock: data.autoLock === true,
      attackTime: timer(data.attackTime),
      defenseTime: timer(data.defenseTime),
      cache: integer(data.cache, -1, caches.length - 1),
    },
  };
}

function earned(value: unknown): Record<string, number> {
  const result: Record<string, number> = {};
  for (const [id, amount] of Object.entries(record(value))) {
    if (integer(amount) && /^[a-zA-Z]+\d*$/.test(id)) result[id] = Number(amount);
  }
  return result;
}
function restoreSession(value: unknown): Session | null {
  const s = record(value);
  if (!isSessionType(s.type)) return null;
  const session = newSession(s.type, integer(s.duration) / 60);
  session.elapsed =
    typeof s.elapsed === 'number' && s.elapsed > 0 ? Math.min(session.duration, s.elapsed) : 0;
  session.progress = integer(s.progress, 0, session.goal);
  session.earned = earned(s.earned);
  return session;
}
function restoreSummary(value: unknown): Summary | null {
  const s = record(value);
  if (!isSessionType(s.type)) return null;
  const rewards: Loot[] = [];
  if (Array.isArray(s.rewards)) {
    for (const entry of s.rewards) {
      const { id, amount } = record(entry);
      if (text(id) && integer(amount)) rewards.push({ id: text(id), amount: integer(amount) });
    }
  }
  const elapsed = typeof s.elapsed === 'number' && s.elapsed > 0 ? Math.min(s.elapsed, 900) : 0;
  return { type: s.type, success: s.success === true, elapsed, rewards, earned: earned(s.earned) };
}
function restorePlayer(value: unknown): Player {
  const raw = record(value);
  const level = integer(raw.level, 1, maxLevel) || 1;
  const learned = strings(raw.skills).filter((id) => skills.some((skill) => skill.id === id));
  const character = integer(raw.character, 0, heroes.length - 1);
  const { bag, items, gear } = restoreInventory(raw, !value);
  const appearance = record(raw.appearance);
  const unlocked = strings(raw.cosmetics).filter((id) => Object.hasOwn(cosmetics, id));
  const friends = strings(raw.pets).filter((id) => pets.some((pet) => pet.id === id));
  const season = record(raw.season);
  const collection = new Set(strings(raw.collection));
  for (const g of gear) collection.add(definition(g.id).gear.id);
  for (const id of itemIds) if (items[id] && !currency(id)) collection.add(id);
  const session = restoreSession(raw.session);
  return {
    character,
    level,
    xp: level === maxLevel ? 0 : integer(raw.xp, 0, nextXp(level) - 1),
    skillPoints: Math.max(0, level - 1 - learned.length),
    skills: learned,
    items,
    gear,
    bag,
    weapon: bag.loadouts[character].weapon ?? bag.shared.weapon!,
    armor: bag.loadouts[character].armor ?? bag.shared.armor!,
    appearance: {
      hair: integer(appearance.hair, 0, 3),
      coat: integer(appearance.coat, 0, 3),
      skin: integer(appearance.skin, 0, 3),
      weapon: 0,
      armor: 0,
      cosmetic: unlocked.find((id) => id === appearance.cosmetic) ?? '',
    },
    pets: friends,
    pet: friends.find((id) => id === raw.pet) ?? '',
    mounted: raw.mounted === true && items.saddle > 0,
    house: integer(raw.house, 0, roofs.length - 1),
    plantedAt: integer(raw.plantedAt),
    discovered: strings(raw.discovered).filter((id): id is Region => regionIds.includes(id as Region)),
    collection: [...collection],
    tracked: text(raw.tracked) || 'sora',
    season: {
      id: text(season.id),
      score: integer(season.score),
      currency: integer(season.currency, 0, maxTokens),
      claimed: strings(season.claimed),
    },
    cosmetics: unlocked,
    session,
    summary: session ? null : restoreSummary(raw.summary),
  };
}

export function restore(value: unknown, currentDay: number): Save {
  const raw = record(value);
  const player = restorePlayer(raw.player);
  const day = integer(raw.day, currentDay);
  const theme = themes.find((theme) => theme === raw.theme) ?? 'sakura';
  const saved = record(raw.quests);
  const quests: Record<string, Entry> = {};
  for (const [id, value] of Object.entries(saved)) {
    const goal = questGoals[id];
    if (!goal) continue;
    const entry = record(value);
    const claimed = entry.claimed === true;
    quests[id] = {
      claimed,
      count: claimed ? goal : integer(entry.count, 0, goal),
      seen: strings(entry.seen),
    };
  }
  return {
    player,
    day,
    theme,
    quests,
    seasonStart: integer(raw.seasonStart),
    lastTime: integer(raw.lastTime),
    dailyDone: raw.dailyDone === true,
    chestOpened: raw.chestOpened === true,
    sessionSeen: player.session ? strings(raw.sessionSeen) : [],
    serial: integer(raw.serial, 0, Number.MAX_SAFE_INTEGER - 100000),
    trace: [],
  };
}
