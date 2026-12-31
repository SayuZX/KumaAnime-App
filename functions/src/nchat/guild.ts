import {DocumentData, DocumentReference, FieldValue, Transaction} from "firebase-admin/firestore";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {db, REGION} from "../core/firebase";
import {asNonNegInt, asString, DAY_MS} from "../core/values";
import {calendarAt, integer, seasonDays} from "../world/worldLogic";
import {recordProgress, windowAt} from "../quests/progress";
import {prepareBadgeActivity} from "../quests/badgeActivity";
import {addActivity, assertAllowed, canChat, guardRate, requireSpaceCaller, validId} from "./policy";
import {standingBlocks} from "./standing";

const seasons = db.collection("world_seasons");
const clans = db.collection("clans");
const days = seasonDays(process.env.NOVA_SEASON_DAYS);
const stages = [10, 25, 50, 100, 200];
const dailyGoal = 5;
const weeklyGoal = 50;

export interface Guild {
  id: string;
  clan: DocumentData;
  member: DocumentData;
  hall: DocumentData;
  ref: DocumentReference;
  memberRef: DocumentReference;
  hallRef: DocumentReference;
  levelXpUnit: unknown;
}

export function guildLevel(xp: number, unit: unknown) {
  const divisor = typeof unit === "number" && Number.isSafeInteger(unit) && unit >= 0 ? Math.max(1, unit) : 1000;
  return 1 + Math.floor(Math.sqrt(xp / divisor));
}

export function hallTier(reputation: number) {
  return 1 + Math.floor(reputation / 150);
}

export async function guildFor(tx: Transaction, uid: string, id: string): Promise<Guild | null> {
  if (!id || id.includes("/")) return null;
  const ref = clans.doc(id);
  const [clan, member, hall, config] = await tx.getAll(ref, ref.collection("members").doc(uid),
    ref.collection("guild").doc("hall"), db.doc("app_config/clans"));
  if (!clan.exists || !member.exists || (member.get("uid") && member.get("uid") !== uid)) return null;
  return {clan: clan.data()!, member: member.data()!, hall: hall.data() ?? {}, id, ref, memberRef: member.ref,
    hallRef: hall.ref, levelXpUnit: config.get("levelXpUnit")};
}

// The World adapter batches a whole tick. Thresholds must also work for XP
// deltas spanning a goal rather than only an exact hit from a chat message.
export function guildMission(hall: DocumentData, amount: number, now: number) {
  const day = Math.floor(now / DAY_MS);
  const week = Math.floor((day + 3) / 7);
  const daily = hall.day === day ? asNonNegInt(hall.daily) : 0;
  const weekly = hall.week === week ? asNonNegInt(hall.weekly) : 0;
  const dailyDone = daily < dailyGoal && daily + amount >= dailyGoal;
  const weeklyDone = weekly < weeklyGoal && weekly + amount >= weeklyGoal;
  const bonus = (dailyDone ? 5 : 0) + (weeklyDone ? 25 : 0);
  const patch = {
    day, week, daily: daily + amount, weekly: weekly + amount, dailyGoal, weeklyGoal,
    ...(bonus ? {materials: FieldValue.increment(bonus)} : {}),
    ...(dailyDone ? {dailyWins: FieldValue.increment(1)} : {}),
    ...(weeklyDone ? {weeklyWins: FieldValue.increment(1)} : {}),
    nextCost: stages[asNonNegInt(hall.stage)] ?? 0,
  };
  return {bonus, patch};
}

function syncHallTier(tx: Transaction, guild: Guild, bonus: number) {
  if (!bonus || guild.clan.worldId !== `clan:${guild.id}`) return;
  const before = asNonNegInt(guild.clan.reputation);
  const level = hallTier(before + bonus);
  if (level !== hallTier(before)) tx.update(guild.ref.collection("world").doc("state"), {level});
}

export function contribute(tx: Transaction, guild: Guild, amount: number, now: number) {
  const {clan, id, ref, memberRef, hall, hallRef, levelXpUnit} = guild;
  const {seasonId} = calendarAt(now, days, false);
  const {bonus, patch} = guildMission(hall, amount, now);
  recordProgress(tx, memberRef.id, "clan", now, {clan: id, amount,
    victories: Number("dailyWins" in patch) + Number("weeklyWins" in patch)});
  const seasonXp = (clan.seasonId === seasonId ? asNonNegInt(clan.seasonXp) : 0) + amount;
  const unlock = !clan.achievements?.includes("clan_level_5") && guildLevel(asNonNegInt(clan.totalXp) + amount, levelXpUnit) >= 5;
  tx.update(ref, {totalXp: FieldValue.increment(amount), seasonId, seasonXp,
    ...(unlock ? {achievements: FieldValue.arrayUnion("clan_level_5")} : {}),
    ...(bonus ? {reputation: FieldValue.increment(bonus)} : {})});
  syncHallTier(tx, guild, bonus);
  tx.update(memberRef, {xp: FieldValue.increment(amount), supplies: FieldValue.increment(amount)});
  tx.set(hallRef, patch, {merge: true});
  if (clan.seasonId !== seasonId) tx.set(seasons.doc("active"), {seasonId});
  tx.set(seasons.doc(seasonId).collection("clans").doc(id), {name: clan.name, tag: clan.tag ?? "", score: seasonXp});
}

export function worldClan(guild: Guild): DocumentData {
  const {clan, hall} = guild;
  const xp = asNonNegInt(clan.totalXp);
  const level = guildLevel(xp, guild.levelXpUnit);
  return {name: asString(clan.name), tag: asString(clan.tag), xp, level,
    reputation: asNonNegInt(clan.reputation), stage: asNonNegInt(hall.stage), materials: asNonNegInt(hall.materials)};
}

export const nchatGuild = onCall({region: REGION, enforceAppCheck: true}, async (request) => {
  const {uid, data} = await requireSpaceCaller(request);
  const id = validId(data.id);
  return db.runTransaction(async (tx) => {
    const profile = (await tx.get(db.collection("users").doc(uid))).data();
    assertAllowed(canChat(profile) && !standingBlocks(profile, "spaces") && !standingBlocks(profile, "community") && profile?.clanId === id);
    const guild = await guildFor(tx, uid, id);
    assertAllowed(guild);
    const {hall, member, clan, hallRef, memberRef} = guild;
    if (data.action === "calendar") {
      const now = Date.now();
      return {now, seasonId: calendarAt(now, days, false).seasonId, resetAt: windowAt("daily", now).end};
    }
    const stage = asNonNegInt(hall.stage);
    const stock = asNonNegInt(hall.materials);
    let amount: number;
    if (data.action === "donate") {
      if (!integer(data.amount, 1, 10000)) throw new HttpsError("invalid-argument", "invalid_quantity");
      amount = data.amount;
      // Refilling supplies can restore the exact balance. Bind each request to
      // the membership and monotonic donation total as well as its receipt.
      const requestId = data.requestId === undefined ? null : validId(data.requestId);
      if (requestId) {
        const joined = member.joinedAt;
        const epoch = joined ? `${joined.seconds}:${joined.nanoseconds}` : "";
        if (data.joinedAt !== epoch) throw new HttpsError("failed-precondition", "request_outdated");
        const receipt = member.lastDonation;
        if (receipt?.requestId === requestId) {
          if (data.donated !== receipt.donated || amount !== receipt.amount || data.balance !== receipt.balance) {
            throw new HttpsError("failed-precondition", "request_outdated");
          }
          return {ok: true, replayed: true};
        }
        if (data.donated !== asNonNegInt(member.donated)) throw new HttpsError("failed-precondition", "request_outdated");
      }
      if (stage >= stages.length) throw new HttpsError("failed-precondition", "hall_complete");
      if (data.balance !== asNonNegInt(member.supplies) || amount > data.balance) {
        throw new HttpsError("failed-precondition", "insufficient_supplies");
      }
      const gift = await prepareBadgeActivity(tx, uid, Date.now(), {gift: true});
      await guardRate(tx, uid, "guild", 12, 60000);
      gift();
      tx.update(memberRef, {supplies: FieldValue.increment(-amount), donated: FieldValue.increment(amount),
        ...(requestId ? {lastDonation: {requestId, amount, donated: data.donated, balance: data.balance}} : {})});
      recordProgress(tx, uid, "donation", Date.now(), {clan: id, amount});
      tx.set(hallRef, {materials: stock + amount, nextCost: stages[stage] ?? 0}, {merge: true});
    } else if (data.action === "build") {
      assertAllowed(["leader", "viceLeader", "officer"].includes(member.role));
      amount = stages[stage];
      if (!amount || stage !== data.stage || stock < amount) throw new HttpsError("failed-precondition", "cannot_build");
      await guardRate(tx, uid, "guild", 12, 60000);
      tx.update(hallRef, {stage: stage + 1, materials: stock - amount, nextCost: stages[stage + 1] ?? 0});
      const bonus = 10 * (stage + 1);
      tx.update(guild.ref, {reputation: FieldValue.increment(bonus)});
      syncHallTier(tx, guild, bonus);
    } else throw new HttpsError("invalid-argument", "invalid_guild_action");
    addActivity(tx, validId(clan.chatId), uid, `guild.${data.action}`, "", `${amount}`);
    return {ok: true};
  });
});
