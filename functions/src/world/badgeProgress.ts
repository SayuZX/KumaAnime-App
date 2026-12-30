import {DocumentSnapshot, FieldValue, Transaction} from "firebase-admin/firestore";
import {db} from "../core/firebase";
import {asList, asMap, asString, DAY_MS, Json} from "../core/values";
import {periods, Period, windowAt} from "../quests/progress";
import {integer, WorldCalendar, WorldSnapshot} from "./worldLogic";

const fields = ["worldBattles", "worldCrafts", "worldBuildings", "worldChests", "worldBoss",
  "worldDungeon", "worldCombatQuests", "worldQuests"] as const;
type Metric = typeof fields[number];
type Facts = Partial<Record<Metric, number>> & {regions?: string[]};
type Window = Facts & {at: number};
type State = Partial<Record<Period, Window>>;
type Point = [number, number];
const regions: Record<string, Point> = {
  meadow: [0, 16], city: [0, -35], village: [-43, -10], forest: [44, -9], mountain: [46, -61],
  beach: [-55, 42], cave: [68, 19], dungeon: [40, 57], secret: [4, 68], home: [-37, -58],
  bamboo: [-111, -48], fields: [-107, -112], river: [8, -118], lake: [88, -129], camp: [125, 12],
  mine: [145, -73], snow: [144, -173], volcano: [197, 58], island: [-112, 136], ruins: [92, 126],
  steppe: [-168, -170], coast: [-193, -39], grove: [200, -110], highlands: [23, -196], delta: [166, 164],
};
const npcs: Record<string, Point> = {
  Sora: [-2, 13], Ren: [3, -36], Mio: [-43, -12], Nami: [-53, 43], Aruna: [-2.6, -20.5],
  Lila: [-5.8, -43], Haru: [5.8, -22], Elian: [0, -44.5], Vega: [6.5, -42], Tala: [-2.6, -37],
};
const oldSlots: Point[] = [[11, 11], [-11, 7], [9, -3], [-16, -6], [33, -6], [43, -15], [53, -11], [45, 2],
  [-34, 29], [-46, 32], [-58, 33], [39, -49], [50, -52], [68, 23], [68, 11], [24, 38], [27, 46], [55, 49], [-8, 57], [15, 65]];
const foes = new Map<string, Point>(oldSlots.map((p, i) => [`wisp-${i}`, p]));
foes.set("sentinel", [40, 61]);
for (const id of [
  "forest-wolf-36--13", "forest-spider-57-1", "cave-bat-66-28", "mountain-golem-34--74", "bamboo-spider--117--56",
  "bamboo-spider--100--43", "bamboo-wolf--128--38", "bamboo-wolf--121--35", "fields-slime--114--106",
  "fields-slime--99--114", "fields-archer--130--125", "river-slime-17--126", "river-archer--4--114",
  "lake-slime-80--123", "lake-archer-98--135", "camp-goblin-117-17", "camp-goblin-132-15", "camp-goblin-120-1",
  "camp-archer-139-4", "camp-goblin-102-27", "mine-golem-137--66", "mine-golem-155--81", "mine-bat-151--64",
  "mine-goblin-127--86", "snow-frost-135--167", "snow-frost-159--170", "snow-frost-150--186", "snow-golem-128--193",
  "volcano-lizard-187-55", "volcano-lizard-208-64", "volcano-lizard-198-42", "volcano-golem-176-71",
  "island-slime--120-133", "island-guardian--106-145", "island-bat--103-128", "ruins-knight-82-121",
  "ruins-knight-102-133", "ruins-knight-97-116", "ruins-guardian-87-140", "steppe-archer--156--162",
  "steppe-wolf--180--179", "steppe-wolf--176--183", "steppe-wolf--185--174", "coast-archer--185--32",
  "coast-slime--199--47", "grove-spider-194--119", "grove-spider-209--104", "grove-wolf-189--98",
  "grove-wolf-183--103", "highlands-golem-12--200", "highlands-archer-34--187", "delta-slime-156-164",
  "delta-goblin-172-175", "delta-archer-174-155",
]) {
  const [, x, z] = /^[a-z]+-[a-z]+-(-?\d+)-(-?\d+)$/.exec(id)!;
  foes.set(id, [Number(x), Number(z)]);
}
const caches = new Map<string, Point>();
for (const [i, id] of ["meadow", "", "mountain", "beach", "", "", "bamboo", "", "", "lake", "camp", "mine", "snow",
  "volcano", "island", "ruins", "steppe", "coast", "grove", "", "delta"].entries()) {
  if (id) caches.set(`node-${i * 5 + 4}`, [regions[id][0] - 2, regions[id][1] + 7]);
}
for (const [i, [x, z]] of [[-169, 99], [-182, -92], [206, -66], [60, 117]].entries()) caches.set(`node-${105 + i}`, [x, z + 1.5]);
const rareNodes = ["node-59", "node-69", "node-74", "node-94", "node-105", "node-106", "node-107", "node-108"];
const digs = ["island", "ruins", "highlands", "grove", "steppe", "delta"];
const products: Record<string, string[]> = {
  potion: ["material"], craftingMaterial: ["material", "gold"], seed: ["crop"], tonic: ["herb", "fruit"],
  elixir: ["herb", "jelly"], attackTonic: ["fang", "flower"], guardTonic: ["core", "mushroom"], notes: ["pollen", "material"],
  greatsword1: ["iron", "stone"], blade2: ["crest", "iron"], bow2: ["wood", "silk"], spear2: ["wood", "feather"],
  staff3: ["shard", "opal"], mail2: ["buckle", "iron"], helmet1: ["iron", "wood"], boots2: ["membrane", "silk"],
  gloves2: ["scales", "silk"], ring3: ["goldOre", "opal"], artifact4: ["rune", "goldOre", "craftingMaterial"],
  necklace5: ["heart", "opal", "craftingMaterial"], grill: ["fish"], soup: ["fish", "crop"], stirFry: ["mushroom", "salt"],
  pie: ["flour", "crop"], cake: ["fruit", "flour"], feast: ["salmon", "flower", "salt"],
};

function window(state: State, period: Period, now: number): Window {
  const at = windowAt(period, now).start;
  if (state[period]?.at !== at) state[period] = {at};
  return state[period]!;
}

export function worldMetrics(state: State, now: number) {
  const result: Record<string, Record<string, number>> = {};
  for (const period of periods) {
    const row = window(state, period, now);
    const out: Record<string, number> = {worldRegions: row.regions?.length ?? 0};
    for (const field of fields) out[field] = row[field] ?? 0;
    result[period] = out;
  }
  return result;
}

// Only the dedicated adapter or the reconciliation below may supply facts.
export function projectWorld(tx: Transaction, doc: DocumentSnapshot, uid: string, facts: Facts, now: number) {
  const state: State = doc.data() ?? {};
  let changed = false;
  for (const period of periods) {
    const row = window(state, period, now);
    for (const field of fields) {
      const amount = facts[field];
      if (!integer(amount, 1, 10000)) continue;
      row[field] = (row[field] ?? 0) + amount;
      changed = true;
    }
    for (const id of facts.regions ?? []) {
      if (!Object.hasOwn(regions, id) || row.regions?.includes(id)) continue;
      (row.regions ??= []).push(id);
      changed = true;
    }
  }
  if (!changed) return;
  tx.set(doc.ref, state);
  tx.set(db.doc(`quest_states/${uid}`), {uid, progressionAt: FieldValue.serverTimestamp()}, {merge: true});
}

// Quest evidence is replayed against the server's own objectives, never against
// the number of claims, XP or the score from a client-supplied save.
type Goal = [kind: string, count: number, period?: Period, target?: string, prerequisite?: string];
const goals: Record<string, Goal> = {
  sora: ["npc", 1, "all", "Sora"], lantern: ["material", 5, "all", "material", "sora"],
  ren: ["npc", 1, "all", "Ren", "lantern"], stone: ["relic", 1, "all", "", "ren"],
  keep: ["dungeon", 1, "all", "", "stone"], beacon: ["npc", 1, "all", "Sora", "keep"],
  mio: ["npc", 1, "all", "Mio"], pumpkin: ["harvest", 2, "all", "", "mio"],
  nami: ["npc", 1, "all", "Nami"], supper: ["craft", 2, "all", "grill", "nami"],
  login: ["login", 1, "daily"], hunt: ["kill", 10, "daily"], gather: ["material", 5, "daily"],
  ruins: ["dungeon", 1, "daily"], greet: ["npc", 3, "daily"], wander: ["explore", 1, "daily"],
  angler: ["fish", 5, "daily"], slayer: ["kill", 40, "weekly"], artisan: ["craft", 8, "weekly"],
  warden: ["boss", 3, "weekly"], omen: ["explore", 1, "seasonal"], rune: ["relic", 1, "seasonal", "", "omen"],
  dragon: ["raid", 1, "seasonal", "", "rune"], signal: ["world", 3], garden: ["treasure", 1],
  atlas: ["explore", 25], veteran: ["kill", 100], neighbors: ["npc", 10],
  bambooTrail: ["explore", 1, "all", "bamboo"], farShore: ["explore", 1, "all", "island"],
  opal: ["explore", 1, "all", "mine"], northStar: ["explore", 1, "all", "snow"],
  login2: ["login", 2, "weekly"], login3: ["login", 3, "weekly"], login5: ["login", 5, "weekly"], login7: ["login", 7, "weekly"],
  guild: ["coop", 5, "weekly"], together: ["coop", 1, "weekly"],
};
const destinations = ["forest", "mountain", "beach", "cave", "village", "city", "secret", "home", "dungeon",
  "bamboo", "fields", "river", "lake", "camp", "mine", "snow", "volcano", "island", "ruins", "steppe", "coast", "grove", "highlands", "delta"];
const distinct = ["atlas", "neighbors", "greet", "login2", "login3", "login5", "login7"];
const combat = ["kill", "boss", "raid", "dungeon"];
const count = (n: unknown) => integer(n, 0, Number.MAX_SAFE_INTEGER) ? n : 0;
const distance = (pos: Point, site: Point) => Math.hypot(pos[0] - site[0], pos[1] - site[1]);
const xp = (p: Json) => 40 * (count(p.level) - 1) * (count(p.level) + 2) + count(p.xp);
type Quest = {at: number; count: number; claimed?: boolean; seen?: string[]};
type Cursor = {seq?: number; at?: number; last?: number; point?: Point; cooldowns?: Record<string, number>; quests?: Record<string, Quest>};

// Record a partner's advancing action once, and only while both authenticated
// peers are near each other in the same live room. A room code is not a clan.
export function coOpEvidence(before: Json, next: Json | null, peers: Json[], now: number): Json {
  const week = windowAt("weekly", now).start;
  const prior = asMap(before.coop);
  const evidence: Json = {week, count: prior.week === week ? count(prior.count) : 0};
  if (!next?.pose) return evidence;
  const seen: Record<string, number> = {};
  const previous = before.ticket === next.ticket ? asMap(prior.seen) : {};
  const pos = asMap(next.pose);
  for (const peer of peers) {
    const id = asString(peer.id);
    const action = count(peer.action);
    seen[id] = action;
    if (!Object.hasOwn(previous, id) || action <= count(previous[id]) || count(evidence.count) >= 5) continue;
    if (Math.hypot(Number(peer.x) - Number(pos.x), Number(peer.z) - Number(pos.z)) <= 10) {
      evidence.count = count(evidence.count) + 1;
    }
  }
  return {...evidence, seen};
}

export function reconcileWorld(cursor: Cursor, previousRaw: unknown, upload: WorldSnapshot, clock: WorldCalendar, coop?: Json): Facts {
  const facts: Facts = {};
  const start = cursor.at;
  cursor.at = clock.now;
  const progress = upload.progress;
  const day = Math.floor(clock.now / DAY_MS);
  if (!integer(progress.serial, 1, Number.MAX_SAFE_INTEGER) || progress.serial <= (cursor.seq ?? 0)) return facts;
  const acknowledged = cursor.seq ?? 0;
  cursor.seq = progress.serial;
  if (upload.seasonId !== clock.seasonId || progress.day !== day || !integer(start, clock.now - 120000, clock.now) ||
      !Array.isArray(progress.trace) || progress.trace.length > 128) return facts;
  const prior = typeof previousRaw === "string" ? asMap(JSON.parse(previousRaw)) : {};
  const before = asMap(asMap(prior.progress).player);
  const player = asMap(progress.player);
  const oldItems: Json = before.items ? asMap(before.items) : {wood: 2, stone: 1, flower: 1, map: 1};
  const items = asMap(player.items);
  const gain = (id: string) => count(items[id]) - count(oldItems[id]);
  const owned = (id: string) => asList(player.collection).includes(id);
  const current = asMap(JSON.parse(upload.raw));
  const quests: Record<string, Quest> = cursor.quests ??= {};
  const cooldowns: Record<string, number> = cursor.cooldowns ??= {};
  const span = clock.now - start;
  const scores = asMap(progress.quests);
  const update = (kind: string, target: string) => {
    for (const [id, [type, goal, period = "all", required, prerequisite]] of Object.entries(goals)) {
      if (kind !== type || required && target !== required) continue;
      if (prerequisite && asMap(scores[prerequisite]).claimed !== true) continue;
      if (id === "wander" && target !== destinations[day % destinations.length]) continue;
      if (id === "omen" && target !== (clock.theme === "sakura" ? "forest" : clock.theme === "amber" ? "beach" : "mountain")) continue;
      const at = windowAt(period, clock.now).start;
      if (quests[id]?.at !== at) quests[id] = {at, count: 0};
      const q = quests[id];
      if (q.count >= goal || q.claimed) continue;
      if (distinct.includes(id)) {
        if (q.seen?.includes(target)) continue;
        (q.seen ??= []).push(target);
      }
      q.count++;
    }
  };
  if (span >= 3000) update("login", String(day));
  if (coop && coop.week === windowAt("weekly", clock.now).start) {
    for (const id of ["guild", "together"]) {
      if (quests[id]?.at !== coop.week) quests[id] = {at: Number(coop.week), count: 0};
      quests[id].count = Math.min(count(coop.count), goals[id][1]);
    }
  }
  const used: Record<string, number> = {};
  let bossAt = 0;
  const rows = progress.trace.map(asMap);
  const fresh = rows.filter(row => count(row.seq) > acknowledged);
  if (!fresh.length || fresh.at(-1)?.seq !== progress.serial) return facts;
  let seq = acknowledged;
  let last = cursor.last ?? start;
  let point = cursor.point;
  const budget = Math.min(128, Math.floor(span / 200));
  if (fresh.length > budget || span < 1000) return facts;
  for (const row of fresh) {
    const {x, z, at, kind} = row;
    const target = asString(row.target);
    if (!integer(row.seq, seq + 1, seq + 1) || !integer(at, Math.max(last, start - 60000), clock.now + 2000) ||
        typeof x !== "number" || typeof z !== "number" || Math.abs(x) > 264 || Math.abs(z) > 264 || target.length > 80) break;
    seq = row.seq;
    const pos: Point = [x, z];
    const travel = point ? distance(pos, point) : 0;
    const warped = Object.values(regions).some(site => distance(pos, site) <= 6);
    if (point && travel > 8 + (at - last) * 0.025 && (!warped || at - last < 1200)) continue;
    point = pos;
    last = at;
    switch (kind) {
      case "claim": {
        if (!Object.hasOwn(goals, target)) continue;
        const [type, goal, period = "all"] = goals[target];
        const q = quests[target];
        const proof = asMap(scores[target]);
        if (!q || q.at !== windowAt(period, clock.now).start || q.claimed || q.count !== goal ||
            proof.claimed !== true || proof.count !== goal) continue;
        if (period !== "all" && type !== "coop" && type !== "login" && upload.score < 20) continue;
        if (type === "login" && (span < 3000 || target === "login" && upload.score < 20)) continue;
        q.claimed = true;
        facts.worldQuests = (facts.worldQuests ?? 0) + 1;
        if (combat.includes(type)) facts.worldCombatQuests = (facts.worldCombatQuests ?? 0) + 1;
        continue;
      }
      case "explore": {
        if (!Object.hasOwn(regions, target) || !asList(player.discovered).includes(target)) continue;
        const nearest = Math.min(...Object.values(regions).map(site => distance(pos, site)));
        if (distance(pos, regions[target]) > nearest + 1 && distance(pos, regions[target]) > 24) continue;
        (facts.regions ??= []).push(target);
        break;
      }
      case "kill": {
        const home = foes.get(target);
        if (!home || distance(pos, home) > 45 || at < (cooldowns[target] ?? 0)) continue;
        const boss = target === "sentinel";
        const defeated = asMap(current.enemies)[target];
        const minimumXp = (used.xp ?? 0) + (boss ? 115 : 21);
        if ((!integer(player.level, 100, 100) && xp(player) - xp(before.level ? before : {level: 1}) < minimumXp) ||
            (clock.now - at < 29000 && !(typeof defeated === "number" && defeated > 0 && defeated <= 75))) continue;
        if (boss && !owned("dragonLance") && !owned("dragonCrown") && !count(asMap(asMap(player.bag).reserve).dragonCrown) &&
            !count(asMap(asMap(player.bag).reserve).dragonLance)) continue;
        used.xp = minimumXp;
        cooldowns[target] = at + (boss ? 75000 : 30000);
        facts.worldBattles = (facts.worldBattles ?? 0) + 1;
        if (boss) {
          bossAt = at;
          facts.worldBoss = 1;
          update("boss", "");
        }
        break;
      }
      case "dungeon": case "raid":
        if (!bossAt || at - bossAt > 1000) continue;
        bossAt = 0;
        if (kind === "dungeon") facts.worldDungeon = 1;
        break;
      case "craft": {
        if (!Object.hasOwn(products, target) || !owned(target)) continue;
        const made = (used[target] ?? 0) + 1;
        const output = gain(target) + asList(player.gear).filter(g => asString(asMap(g).id).split("#")[0] === target).length -
          asList(before.gear).filter(g => asString(asMap(g).id).split("#")[0] === target).length;
        if (output < made || !products[target].some(id => -gain(id) + (used[`found:${id}`] ?? 0) >= made)) continue;
        used[target] = made;
        facts.worldCrafts = (facts.worldCrafts ?? 0) + 1;
        break;
      }
      case "build":
        if (!["garden:1", "garden:2"].includes(target) || !owned(target) || asList(before.collection).includes(target) ||
            cooldowns[target] || -gain("wood") + (used["found:wood"] ?? 0) < (target === "garden:1" ? 2 : 3)) continue;
        cooldowns[target] = Number.MAX_SAFE_INTEGER;
        facts.worldBuildings = (facts.worldBuildings ?? 0) + 1;
        continue;
      case "treasure":
        if (progress.chestOpened !== true || !owned("rareChest") || distance(pos, [3, 65]) > 6 || cooldowns.chest === day) continue;
        cooldowns.chest = day;
        facts.worldChests = (facts.worldChests ?? 0) + 1;
        break;
      case "cache": {
        const site = caches.get(target);
        const seconds = rareNodes.includes(target) ? 1200 : 480;
        const remaining = asMap(current.cooldowns)[target];
        if (!site || distance(pos, site) > 18 || at < (cooldowns[target] ?? 0) || typeof remaining !== "number" ||
            remaining <= 0 || remaining > seconds || !owned(seconds === 1200 ? "rareChest" : "chest")) continue;
        cooldowns[target] = at + seconds * 1000;
        facts.worldChests = (facts.worldChests ?? 0) + 1;
        continue;
      }
      case "dig": {
        if (at < (cooldowns.dig ?? 0) || !owned("rareChest") ||
            !(gain("map") < 0 || count(asMap(before.bag).cache) > 0 || asMap(before.bag).cache === 0) ||
            !digs.some(id => distance(pos, [regions[id][0] + 2.5, regions[id][1]]) <= 3.2)) continue;
        cooldowns.dig = at + 4000;
        facts.worldChests = (facts.worldChests ?? 0) + 1;
        continue;
      }
      case "npc": if (!Object.hasOwn(npcs, target) || distance(pos, npcs[target]) > 24) continue; break;
      case "material":
        if (!owned(target) || !/^[a-zA-Z]+$/.test(target)) continue;
        used[`found:${target}`] = (used[`found:${target}`] ?? 0) + 1;
        break;
      case "relic": if (!owned("relic") || distance(pos, [68, 16]) > 6) continue; break;
      case "fish": if (!owned("fish") || distance(pos, [-55, 45]) > 6 || at < (cooldowns.fish ?? 0)) continue;
        cooldowns.fish = at + 1500; break;
      case "harvest": if (!owned("crop") || at < (cooldowns.harvest ?? 0)) continue;
        cooldowns.harvest = at + 90000; break;
      case "world": if (!owned("material") || at < (cooldowns.world ?? 0)) continue;
        cooldowns.world = at + 60000; break;
      default: continue;
    }
    update(kind, target);
  }
  cursor.last = last;
  if (point) cursor.point = point;
  return facts;
}
