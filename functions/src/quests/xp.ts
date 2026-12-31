import type {Firestore, Transaction} from "firebase-admin/firestore";
import {asList, asMap, asNonNegInt, DAY_MS, Json} from "../core/values";

export const maxDailyXp = 1_000_000;

// Daily counters use the same UTC partition as recordProgress / recordMilestones.
// Overlapping campaigns pay only the strongest active multiplier, never a product.
export function xpPolicy(config: Json = {}, now: number) {
  const limit = config.dailyXpLimit;
  const dailyXpLimit = typeof limit === "number" && Number.isSafeInteger(limit) && limit >= 1 && limit <= maxDailyXp ? limit : 250;
  let multiplier = 1;
  const windows = asList(config.multipliers);
  for (let i = 0; i < Math.min(windows.length, 100); i++) {
    const {start, end, multiplier: bonus} = asMap(windows[i]);
    if (typeof start === "number" && Number.isSafeInteger(start) && start >= 0 && start <= now &&
        typeof end === "number" && Number.isSafeInteger(end) && now < end &&
        typeof bonus === "number" && bonus > multiplier && bonus <= 10) multiplier = bonus;
  }
  return {dailyXpLimit, multiplier};
}

export function rewardXp(base: number, config: Json | undefined, now: number) {
  return Math.round(base * xpPolicy(config, now).multiplier);
}

// Read inside the source transaction: concurrent chat, watch and claim writers
// contend on the same daily document. A capped activity still counts as activity.
export async function activityXp(tx: Transaction, db: Firestore, uid: string, base: number, now: number) {
  const day = Math.floor(now / DAY_MS) * DAY_MS;
  const [config, bucket] = await tx.getAll(db.doc("app_config/nova_badges"), db.doc(`nova_rank/user/daily/${day}_${uid}`),
    {fieldMask: ["dailyXpLimit", "multipliers", "earned"]});
  const {dailyXpLimit, multiplier} = xpPolicy(config.data(), now);
  return Math.min(Math.round(base * multiplier), Math.max(0, dailyXpLimit - asNonNegInt(bucket.get("earned"))));
}
