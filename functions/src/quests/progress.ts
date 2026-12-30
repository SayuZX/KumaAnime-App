import {DocumentData, FieldValue, Transaction} from "firebase-admin/firestore";
import {db} from "../core/firebase";
import {sha256} from "../core/hash";
import {DAY_MS} from "../core/values";
import {calendarAt, seasonDays} from "../world/worldLogic";

export const periods = ["daily", "weekly", "monthly", "seasonal", "all"] as const;
export type Period = typeof periods[number];
const days = seasonDays(process.env.NOVA_SEASON_DAYS);
const inc = FieldValue.increment.bind(FieldValue);

export function windowAt(period: Period, now: number) {
  const day = Math.floor(now / DAY_MS);
  switch (period) {
    case "daily": return {start: day * DAY_MS, end: (day + 1) * DAY_MS};
    case "weekly": {
      const start = (Math.floor((day + 3) / 7) * 7 - 3) * DAY_MS;
      return {start, end: start + 7 * DAY_MS};
    }
    case "monthly": {
      const date = new Date(now);
      const year = date.getUTCFullYear();
      const month = date.getUTCMonth();
      return {start: Date.UTC(year, month), end: Date.UTC(year, month + 1)};
    }
    case "seasonal": {
      const {start, end} = calendarAt(now, days, false);
      return {start, end};
    }
    case "all": return {start: 0, end: 0};
  }
}

export const objectives = ["message", "watch", "clan", "community", "event", "world", "checkin", "streak", "level", "referral"] as const;
export type Objective = typeof objectives[number];
type Signal = Exclude<Objective, "streak" | "level"> | "join" | "completion" | "donation";
type Context = {community?: string; clan?: string; amount?: number; xp?: number; victories?: number; achievement?: boolean;
  watchKind?: "anime" | "movie"};

// Each counter is written only in the source transaction, after the source's
// idempotency and validation gates. Daily partitions avoid rewriting a growing
// event log or a whole roster on every message.
function tally(tx: Transaction, kind: string, id: string, now: number, values: DocumentData, actor = "", store = db) {
  const day = windowAt("daily", now).start;
  const key = actor ? sha256(JSON.stringify([id, actor])) : id;
  const root = store.collection("nova_rank").doc(kind);
  const fields = {entity: id, ...values, ...(actor ? {actor} : {})};
  tx.set(root.collection("total").doc(key), fields, {merge: true});
  tx.set(root.collection("daily").doc(`${day}_${key}`), {...fields, at: day}, {merge: true});
}

// A reward must not satisfy its own quest, enqueue another mission, or count as a message.
export function recordMilestones(tx: Transaction, uid: string, now: number,
  counters: Partial<Record<"earned" | "achievements" | "login" | "reading" | "music" | "rewardXp", number>>, store = db) {
  const values: DocumentData = {};
  for (const [field, amount] of Object.entries(counters)) {
    if (amount && Number.isSafeInteger(amount) && amount > 0) values[field] = inc(amount);
  }
  if (Object.keys(values).length) tally(tx, "user", uid, now, values, "", store);
}

export function recordProgress(tx: Transaction, uid: string, signal: Signal, now: number, context: Context = {}) {
  const {community, clan, amount = 1, victories = 0, achievement} = context;
  if (community) {
    const values = signal === "join" ? {joined: true} : signal === "event" ? {events: inc(1)} : {engagement: inc(1)};
    tally(tx, "community", community, now, values, uid);
    if (signal === "join") return;
  }
  if (clan) {
    tally(tx, "clan", clan, now, signal === "donation" ? {donations: inc(amount)} : {
      earned: inc(amount), actions: inc(1), ...(victories ? {victories: inc(victories)} : {}),
    });
  }
  if (signal === "donation" || signal === "join") return;
  const values: DocumentData = {[signal]: inc(amount)};
  if (signal === "message" || signal === "watch") values.earned = inc(context.xp ?? 1);
  if (signal === "watch" && (context.watchKind === "anime" || context.watchKind === "movie")) values[context.watchKind] = inc(1);
  if (achievement) {
    values.achievements = inc(1);
    if (signal === "completion") values.questAchievements = inc(1);
  }
  if (community && signal === "message") values.community = inc(1);
  tally(tx, "user", uid, now, values);
  if (signal === "completion") return;
  // Event boundaries can fall in the middle of a day. Keep exact timestamps
  // separate from the leaderboard's rollups for those quest windows.
  const events = db.collection("quest_activity").doc(uid);
  tx.create(events.collection(signal).doc(), {at: now, amount});
  if (community && signal === "message") tx.create(events.collection("community").doc(), {at: now, amount: 1});
  const key = `${windowAt("daily", now).start}_${uid}`;
  tx.set(db.collection("quest_pending").doc(key), {uid, at: now});
}
