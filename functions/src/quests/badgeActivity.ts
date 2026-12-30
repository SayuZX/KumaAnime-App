import {DocumentData, FieldValue, Firestore, Transaction} from "firebase-admin/firestore";
import {db} from "../core/firebase";
import {sha256} from "../core/hash";
import {asNonNegInt, DAY_MS, HOUR_MS} from "../core/values";
import {windowAt} from "./progress";

type Signal = {
  login?: boolean; friend?: boolean; community?: boolean; bunny?: boolean; gift?: boolean;
  missions?: number; completions?: number; callFrom?: number; host?: boolean;
  reading?: boolean; manga?: boolean; movieLibrary?: boolean; collection?: boolean;
  reaction?: boolean; premiere?: boolean; series?: boolean; kind?: "anime" | "movie";
};
type Bucket = {day: DocumentData; total: DocumentData};
const pending = new WeakMap<Transaction, Map<string, Promise<Bucket>>>();
const nothing = () => {};

// The local store (like Firestore) does not expose pending writes to later reads.
// Keep one draft per transaction so a batch cannot award two firsts for one day.
async function bucket(tx: Transaction, store: Firestore, uid: string, start: number) {
  const key = `${start}_${uid}`;
  let cache = pending.get(tx);
  if (!cache) pending.set(tx, cache = new Map());
  const daily = store.doc(`nova_rank/user/daily/${key}`);
  const total = store.doc(`nova_rank/user/total/${uid}`);
  let rows = cache.get(key);
  if (!rows) {
    rows = tx.getAll(daily, total).then(([day, lifetime]) => ({day: day.data() ?? {}, total: lifetime.data() ?? {}}));
    cache.set(key, rows);
  }
  return {daily, total, draft: await rows};
}

// Return the writes separately: production Firestore requires every read to
// precede the first mutation, including rate-limit and wallet writes.
export async function prepareBadgeActivity(tx: Transaction, uid: string, now: number, event: Signal, store = db) {
  const start = windowAt("daily", now).start;
  const hour = Math.floor(now / HOUR_MS + 7) % 24;
  const night = hour >= 20 || hour < 5;
  if (event.login && !night && Object.keys(event).length === 1) return nothing;
  const {daily, total, draft} = await bucket(tx, store, uid, start);
  const deltas: DocumentData = {};
  const records: DocumentData = {};
  function add(field: string, amount = 1) {
    draft.day[field] = asNonNegInt(draft.day[field]) + amount;
    deltas[field] = FieldValue.increment(amount);
  }
  function best(field: string, amount: number) {
    if (amount > asNonNegInt(draft.total[field])) draft.total[field] = records[field] = amount;
  }
  function first(field: string) {
    if (!draft.day[field]) add(field);
  }
  if (event.callFrom !== undefined) {
    const from = Math.max(event.callFrom, asNonNegInt(draft.total.callThrough));
    if (now > from && now - from <= 75000) {
      add("callMillis", now - from);
      best("callThrough", now);
    } else if (!event.host) return nothing;
  }
  if (event.host) add("hostedCalls");
  if (event.reaction) add("reactions");
  if (event.bunny) add("bunny");
  if (event.gift) add("gifts");
  if (event.friend) first("friendDays");
  if (event.community) first("communityDays");
  if (event.collection) add("collections");
  if (event.movieLibrary) add("movieLibrary");
  if (event.manga) add("mangaChapters");
  if (event.kind) {
    add(event.kind);
    best(event.kind === "movie" ? "maxDailyMovies" : "maxDailyAnime", draft.day[event.kind]);
    if (night && event.kind === "movie") add("nightMovies");
  }
  if (event.premiere) add("premiere");
  if (event.series) add("series");
  if (event.missions || event.completions) {
    if (event.missions) add("badgeMissions", event.missions);
    // Quest completion itself is tallied by recordProgress, not by the badge ledger.
    if (event.completions) draft.day.completion = asNonNegInt(draft.day.completion) + event.completions;
    best("maxDailyMissions", asNonNegInt(draft.day.completion) + asNonNegInt(draft.day.badgeMissions));
    if (hour >= 5 && hour < 10) {
      // The Jakarta morning starts at 22:00 UTC on the previous date.
      const morning = Math.floor((now + 7 * HOUR_MS) / DAY_MS);
      if (morning > asNonNegInt(draft.total.lastMorning)) {
        add("morningDays");
        best("lastMorning", morning);
      }
    }
  }
  // Receiving a reaction while offline is not activity by its author.
  if (night && !event.reaction) first("nightDays");
  if (!Object.keys(deltas).length && !Object.keys(records).length) return nothing;
  return () => {
    if (Object.keys(deltas).length) tx.set(daily, {entity: uid, at: start, ...deltas}, {merge: true});
    tx.set(total, {entity: uid, ...deltas, ...records}, {merge: true});
    tx.set(store.doc(`quest_states/${uid}`), {uid, progressionAt: FieldValue.serverTimestamp()}, {merge: true});
  };
}

export async function badgeActivity(tx: Transaction, uid: string, now: number, event: Signal, store = db) {
  const write = await prepareBadgeActivity(tx, uid, now, event, store);
  write();
}

export async function prepareReaction(tx: Transaction, actor: string, author: string, path: string, now: number, store = db) {
  if (author === actor || author === "orbs-verified-bot" || !author || !/^[\w-]{1,128}$/.test(author)) return nothing;
  const root = store.collection(`nova_progression/${author}/activity`);
  const receipt = root.doc(`reaction_${sha256(JSON.stringify([path, actor]))}`);
  const rate = root.doc(`reactor_${sha256(actor)}`);
  const [seen, limit] = await tx.getAll(receipt, rate);
  const day = windowAt("daily", now).start;
  const count = limit.get("day") === day ? asNonNegInt(limit.get("count")) : 0;
  if (seen.exists || count >= 10) return nothing;
  const award = await prepareBadgeActivity(tx, author, now, {reaction: true}, store);
  return () => {
    tx.create(receipt, {at: now});
    tx.set(rate, {day, count: count + 1});
    award();
  };
}

// A receipt is already unique by owner, content and episode. Only server-
// observed catalog metadata can establish a series length or premiere date.
export async function prepareWatchActivity(tx: Transaction, uid: string, now: number, kind: "movie" | "anime" | undefined,
  catalogId: string | undefined, index: number, store = db) {
  const source = catalogId && /^[a-f0-9]{64}$/.test(catalogId) ?
    (await tx.get(store.doc(`nova_cinema/${catalogId}`))).data() : undefined;
  if (!source && (catalogId || !kind)) return undefined;
  let finishSeries: (() => void) | undefined;
  let series = false;
  if (source) {
    const movie = source.kind === "movie";
    const episodes = asNonNegInt(source.episodes);
    if (!Number.isSafeInteger(index) || index < 0 || (movie ? index !== 0 : episodes && index >= episodes)) return undefined;
    if (movie ? kind !== "movie" : source.kind === "series" ? kind === "anime" : kind !== "anime") return undefined;
    if (source.kind === "series") kind = undefined;
    if (!movie && episodes > 1) {
      const progress = store.doc(`nova_progression/${uid}/activity/series_${catalogId}`);
      const before = await tx.get(progress);
      if (!before.get("completed")) {
        const finished = asNonNegInt(before.get("finished")) + 1;
        series = source.ended === true && finished >= episodes;
        finishSeries = () => tx.set(progress, {finished, completed: series, at: now});
      }
    }
  }
  const release = asNonNegInt(source?.release);
  const premiere = release > 0 && release <= now && now - release < 7 * DAY_MS;
  const award = await prepareBadgeActivity(tx, uid, now, {kind, premiere, series}, store);
  return () => { finishSeries?.(); award(); };
}
