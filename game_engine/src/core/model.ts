import type { Point, Quality, Region, Theme } from '../world/atlas';
import type { Controls } from '../player/controllers/settings';
import type { Graphics } from '../graphics/presets';
import type { BagState, Inventory } from '../inventory';

export type Rarity = 'Common' | 'Uncommon' | 'Rare' | 'Epic' | 'Legendary' | 'Mythic';
export type Loot = { id: string; amount: number };
export type Gear = {
  id: string;
  name: string;
  slot: 'weapon' | 'armor';
  roll?: number;
  rarity: Rarity;
  power: number;
  upgrade: number;
};
export type SessionType = 'daily' | 'quick' | 'dungeon' | 'survival' | 'exploration' | 'raid';
export type Motion =
  | 'idle'
  | 'walk'
  | 'jog'
  | 'dash'
  | 'glide'
  | 'land'
  | 'run'
  | 'sprint'
  | 'jump'
  | 'swim'
  | 'climb'
  | 'dodge'
  | 'attack'
  | 'skill'
  | 'guard'
  | 'wave'
  | 'ride';
export type Appearance = {
  hair: number;
  coat: number;
  skin: number;
  weapon: number;
  armor: number;
  cosmetic: string;
};
export type Pose = Point & { y: number; facing: number; motion: Motion };
export type Peer = Pose & { id: string; name: string; coat: number; action: number };
export type Calendar = {
  now: number;
  seasonId: string;
  start: number;
  end: number;
  theme: Theme;
  premium: boolean;
};
export type Online = {
  name: string;
  connected: boolean;
  calendar: Calendar | null;
  board: { name: string; score: number }[];
  peers: Peer[];
  guild: string;
  clan?: { name: string; tag: string; xp: number; level: number; stage: number; materials: number; reputation: number } | null;
};
export type Settings = {
  quality: Quality | 'auto' | 'custom';
  graphics: Graphics;
  controls: Controls;
  autoPickup: boolean;
  rotateMap: boolean;
  saver: boolean;
  music: boolean;
  sound: boolean;
  haptics: boolean;
  reduced: boolean;
};
export type EventType =
  | 'login'
  | 'kill'
  | 'material'
  | 'dungeon'
  | 'npc'
  | 'explore'
  | 'fish'
  | 'boss'
  | 'treasure'
  | 'cache'
  | 'relic'
  | 'craft'
  | 'world'
  | 'coop'
  | 'harvest'
  | 'raid';
export type PlayEvent = { type: EventType; target?: string; count?: number };
export type Notice = (
  title: string,
  detail?: string,
  kind?: 'reward' | 'level' | 'info' | 'error' | 'summary',
) => void;
export type Mission = {
  id: string;
  type: EventType;
  seen?: readonly string[];
  title: string;
  category: string;
  description: string;
  difficulty: string;
  waypoint: Region;
  progress: number;
  goal: number;
  rewards: Loot[];
  claimed: boolean;
  ready: boolean;
};
export type Stats = {
  maxHp: number;
  maxStamina: number;
  attack: number;
  defense: number;
  crit: number;
  regen: number;
};
export type Session = {
  type: SessionType;
  elapsed: number;
  duration: number;
  objective: string;
  progress: number;
  goal: number;
  earned: Record<string, number>;
};
export type Summary = {
  type: SessionType;
  elapsed: number;
  success: boolean;
  rewards: Loot[];
  earned: Record<string, number>;
};
export type Player = {
  bag: BagState;
  character: number;
  level: number;
  xp: number;
  skillPoints: number;
  skills: string[];
  items: Record<string, number>;
  gear: Gear[];
  weapon: string;
  armor: string;
  appearance: Appearance;
  pets: string[];
  pet: string;
  mounted: boolean;
  house: number;
  plantedAt: number;
  discovered: Region[];
  collection: string[];
  tracked: string;
  season: { id: string; score: number; currency: number; claimed: string[] };
  cosmetics: string[];
  session: Session | null;
  summary: Summary | null;
};
export type Choice = {
  id: string;
  name: string;
  detail: string;
  cost?: string;
  disabled?: string;
  active?: boolean;
  rarity?: Rarity;
};
export type Activity =
  | 'inventory'
  | 'gear'
  | 'skills'
  | 'forge'
  | 'craft'
  | 'cook'
  | 'shop'
  | 'farm'
  | 'house'
  | 'pets'
  | 'style'
  | 'season'
  | 'collection';
export interface Progression {
  readonly inventory: Inventory;
  readonly player: Player;
  readonly stats: Stats;
  readonly chestOpened: boolean;
  readonly nextXp: number;
  readonly story: string;
  readonly bossName: string;
  readonly seasonName: string;
  readonly recommendation: string;
  missions(): Mission[];
  claim(id: string): void;
  track(id: string): void;
  options(activity: Activity): Choice[];
  choose(activity: Activity, id: string): void;
  event(e: PlayEvent): void;
  loot(boss: boolean, species?: string, elite?: boolean): void;
  start(type: SessionType, minutes?: number): void;
  end(): void;
  tick(seconds: number): void;
  sync(calendar: Calendar): void;
  save(): unknown;
}
export type Vital = { hp: number; stamina: number; energy: number };
export type Effect =
  | 'slash'
  | 'spark'
  | 'fire'
  | 'frost'
  | 'ring'
  | 'warp'
  | 'hit'
  | 'heal'
  | 'loot'
  | 'shock'
  | 'warning';
export type Feedback = (kind: Effect, at: Point, label?: string, strength?: number) => void;
