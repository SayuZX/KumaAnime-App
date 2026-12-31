import type { Calendar, Notice, Online, PlayEvent, Progression } from './model';
import { regionIds, villagers, type Point, type Region } from '../world/atlas';
import { Journal } from '../quests/journal';
import { Inventory } from '../inventory/index';
import { isItem, items } from '../inventory/items';
import { Activities } from '../progression/activities';
import { drop, nextXp, rewardText } from '../progression/catalog';
import { Economy, remember } from '../progression/economy';
import { restore } from '../progression/save';
import { blankSeason, currentSeason, dayMs, seasons, themes } from '../progression/season';
import { isSessionType, Sessions } from '../progression/sessions';

export { itemName, rewardText } from '../progression/catalog';
export { passLevel } from '../progression/season';
export { missionTarget } from '../quests/stories';

export function createProgress(
  saved: unknown,
  online: Online,
  notify: Notice,
  heal: (hp: number, stamina: number) => void,
  now: () => number,
  position?: () => Point,
): Progression {
  let time = Math.floor(now());
  const state = restore(saved, Math.floor(time / dayMs));
  time = Math.max(time, state.lastTime);
  const { player } = state;
  let calendar: Calendar | null = null;
  let activeSeason = false;
  const economy = new Economy(player, notify, heal);
  const inventory = new Inventory(player, economy,
    (target) => event({ type: 'craft', target }), () => observe('dig'));

  // Keep a short, ordered trace for the server to reconcile against the previous
  // revision, the player's inventory and the current server quest calendar.
  function observe(kind: string, target = ''): void {
    if (!position || !online.connected) return;
    const { x, z } = position();
    if (state.trace.length >= 128) state.trace.shift();
    state.trace.push({ seq: ++state.serial, at: Math.floor(now()), kind, target,
      x: Math.round(x * 10) / 10, z: Math.round(z * 10) / 10 });
  }
  const sessions = new Sessions(
    player,
    notify,
    (rewards) => economy.award(rewards),
    state.sessionSeen,
    state.dailyDone,
  );
  const journal = new Journal(player, state, notify, (rewards) => economy.award(rewards), state.theme);
  const activities = new Activities(
    player,
    economy,
    inventory,
    event,
    notify,
    () => journal.missions(),
    (id) => journal.track(id),
  );

  function refresh(force = false, newSeason = false): void {
    time = Math.max(time, Math.floor(now()));
    const day = Math.max(state.day, Math.floor(time / dayMs));
    const active = currentSeason(calendar, time);
    if (!force && day === state.day && active === activeSeason) return;
    if (day !== state.day) {
      sessions.resetDay();
      state.chestOpened = false;
    }
    activeSeason = active;
    journal.reset(day, state.theme, newSeason, active);
  }

  function sync(next: Calendar): void {
    if (!next.seasonId || !themes.includes(next.theme) || !(next.start <= next.now && next.now < next.end))
      return;
    const changed = next.seasonId !== player.season.id;
    const fromGuest = player.season.id.startsWith('local-') && !next.seasonId.startsWith('local-');
    if (!fromGuest && (next.start < state.seasonStart || (calendar && next.now < calendar.now))) return;
    if (changed && player.season.id && next.start === state.seasonStart && !fromGuest) return;
    if (changed) {
      if (player.session?.type === 'raid') sessions.end();
      player.season = blankSeason(next.seasonId);
    }
    calendar = next;
    state.seasonStart = next.start;
    state.theme = next.theme;
    time = Math.max(time, Math.floor(next.now));
    refresh(true, changed);
  }

  function event(e: PlayEvent): void {
    refresh();
    const count = e.count ?? 1;
    if (!Number.isSafeInteger(count) || count < 1) return;
    switch (e.type) {
      case 'explore': {
        const region = e.target as Region;
        if (!regionIds.includes(region)) return;
        if (!player.discovered.includes(region)) {
          player.discovered.push(region);
          economy.award([drop('xp', 20)]);
        }
        break;
      }
      case 'npc':
        if (!villagers.some((v) => v.id === e.target)) return;
        break;
      case 'coop':
        if (!online.connected || !online.guild || !online.peers.some((peer) => peer.id === e.target)) return;
        break;
      case 'material': {
        const id = e.target ?? 'material';
        if (!isItem(id) || items[id].category !== 'Material') return;
        if (!inventory.acquire(id, count)) return notify('Tas penuh', 'Kosongkan ruang dahulu.', 'error');
        if (!e.target) e = { ...e, target: id };
        break;
      }
      case 'fish':
        if (!inventory.acquire(e.type, count)) return notify('Tas penuh', 'Kosongkan ruang dahulu.', 'error');
        if (Math.random() < 0.18) economy.award([drop('salmon')]);
        break;
      case 'treasure':
        if (state.chestOpened) return notify('Peti sudah dibuka', 'Kembali besok untuk harta baru.');
        if (!inventory.acquire('rareChest')) return notify('Tas penuh', 'Kosongkan ruang dahulu.', 'error');
        state.chestOpened = true;
        notify('Peti kuno', 'Peti langka masuk ke tas.', 'reward');
        break;
      case 'relic':
        if (!player.collection.includes('relic')) {
          remember(player, 'relic');
          economy.award([drop('xp', 75)]);
          notify('Prasasti Lazuardi', 'Catatan baru · 75 EXP', 'reward');
        }
        break;
      case 'world': {
        const rewards = [drop('gold', 60), drop('xp', 45), drop('material', 2)];
        economy.award(rewards);
        notify('Peristiwa selesai', rewardText(rewards), 'reward');
        break;
      }
    }
    if (e.type !== 'coop' && e.type !== 'login' && e.type !== 'boss') observe(e.type, e.target);
    journal.event(e, !!online.guild);
    sessions.event(e, activeSeason);
  }

  if (online.calendar) sync(online.calendar);
  if (!calendar) refresh(true);
  return {
    player,
    inventory,
    stats: economy.stats,
    get chestOpened() {
      return state.chestOpened;
    },
    get nextXp() {
      return nextXp(player.level);
    },
    get story() {
      return journal.story;
    },
    get bossName() {
      return seasons[state.theme].boss;
    },
    get seasonName() {
      return seasons[state.theme].name;
    },
    get recommendation() {
      refresh();
      return journal.recommendation;
    },
    missions() {
      refresh();
      return journal.missions();
    },
    claim(id) {
      refresh();
      const mission = journal.missions().find((q) => q.id === id && q.ready);
      const reason = mission && economy.problem([], mission.rewards);
      if (reason) return notify('Hadiah belum diambil', reason, 'error');
      journal.claim(id);
      if (mission && state.quests[id]?.claimed) observe('claim', id);
    },
    track(id) {
      refresh();
      journal.track(id);
    },
    options(activity) {
      refresh();
      return activities.options(activity, time, calendar);
    },
    choose(activity, id) {
      refresh();
      const project = activity === 'house' && id.startsWith('garden:') && !player.collection.includes(id);
      activities.choose(activity, id, time, calendar);
      if (project && player.collection.includes(id)) observe('build', id);
    },
    event,
    loot(boss, species, elite) {
      refresh();
      economy.loot(boss, species, elite);
    },
    start(type, minutes) {
      refresh();
      if (!isSessionType(type)) return notify('Sesi tidak tersedia', undefined, 'error');
      if (type === 'raid' && !activeSeason)
        return notify('Raid belum tersedia', 'Tunggu musim aktif.', 'error');
      sessions.start(type, minutes);
    },
    end() {
      sessions.end();
    },
    tick(seconds) {
      refresh();
      if (seconds > 0 && Number.isFinite(seconds)) {
        inventory.tick(seconds);
        sessions.tick(seconds);
      }
    },
    sync,
    save() {
      refresh();
      state.dailyDone = sessions.dailyDone;
      state.lastTime = time;
      return state;
    },
  };
}
