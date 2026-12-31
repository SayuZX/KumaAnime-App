import {randomUUID} from "node:crypto";
import {CallableRequest, HttpsError, onCall} from "firebase-functions/v2/https";
import {db, REGION} from "../core/firebase";
import {requireSignedIn} from "../core/guards";
import {asMap, asString, DAY_MS} from "../core/values";
import {guildFor, worldClan} from "../nchat/guild";
import {recordProgress, windowAt} from "../quests/progress";
import {currentMembership, membershipRef} from "../payments/membership";
import {changePresence, lifetimeMs, peerLimit, peerView, pulseKey, roomCode} from "./presence";
import {coOpEvidence, projectWorld, reconcileWorld} from "./badgeProgress";
import {
  boardLimit, calendarAt, eligibleScore, integer, readSnapshot,
  seasonDays, syncDecision, syncQuota, worldIdentity,
} from "./worldLogic";

const guarded = {region: REGION, enforceAppCheck: true, maxInstances: 12};

function player(request: CallableRequest<unknown>) {
  const {uid} = requireSignedIn(request);
  const data = asMap(request.data);
  // The SDK can refresh auth between a queued local save and transmission.
  // Reject that race; only the verified caller selects the document path.
  if (data.owner !== uid) throw new HttpsError("permission-denied", "world_account_changed");
  return {uid, data, ...worldIdentity(uid)};
}

export const worldSync = onCall(guarded, async (request) => {
  const {uid, data, id, name} = player(request);
  const days = seasonDays(process.env.NOVA_SEASON_DAYS);
  const upload = data.snapshot === undefined ? null : readSnapshot(data.snapshot);
  const ref = db.collection("world_saves").doc(uid);
  const quota = db.collection("world_limits").doc(uid);
  const seasons = db.collection("world_seasons");
  const result = await db.runTransaction(async (tx) => {
    const [document, limit, membership, profile, summary] = await tx.getAll(ref, quota, membershipRef(uid),
      db.collection("users").doc(uid), db.doc(`nova_progression/${uid}/world/summary`));
    const guild = await guildFor(tx, uid, asString(profile.get("clanId")));
    const clan = guild ? worldClan(guild) : null;
    const row = document.data() ?? {};
    const now = Date.now();
    const calendar = calendarAt(now, days, !!currentMembership(membership.data(), now));
    const decision = syncDecision(row, data.revision, upload !== null);
    const cursor = limit.get("badgeCursor") ?? {};
    const {revision, snapshot} = decision;
    let savedAt = row.savedAt ?? 0;
    if (decision.commit && upload) {
      const score = eligibleScore(upload, calendar);
      const coopClaim = Array.isArray(upload.progress.trace) && upload.progress.trace.some((event) => {
        const {kind, target, seq} = asMap(event);
        return kind === "claim" && (target === "guild" || target === "together") && typeof seq === "number" && seq > (cursor.seq ?? 0);
      });
      const evidence = coopClaim ? (await tx.get(db.collection("world_presence").doc(id))).get("coop") : undefined;
      const facts = reconcileWorld(cursor, row.snapshot, upload, calendar, evidence);
      projectWorld(tx, summary, uid, facts, now);
      const previous = row.seasonId === calendar.seasonId && integer(row.best, 0, 20000) ? row.best : 0;
      savedAt = now;
      // Only credit a day with an accepted progression save. Never turn a
      // client-reported score or player level into wallet/ranking points.
      const day = windowAt("daily", now).start;
      const progressed = score > previous && upload.progress.day === day / DAY_MS &&
        (!integer(row.progressDay, 0, Number.MAX_SAFE_INTEGER) || row.progressDay < day);
      if (progressed) recordProgress(tx, uid, "world", now);
      tx.set(ref, {
        revision, savedAt, snapshot: upload.raw, progressDay: progressed ? day : row.progressDay ?? null,
        seasonId: calendar.seasonId, best: Math.max(previous, score),
      });
      if (score > previous) {
        tx.set(seasons.doc(calendar.seasonId).collection("scores").doc(id), {name, score});
      }
    }
    if (!upload) cursor.at = now;
    tx.set(quota, {...syncQuota(limit.data() ?? {}, now), badgeCursor: cursor});
    return {revision, savedAt, snapshot, calendar, name, clan};
  });
  const top = await seasons.doc(result.calendar.seasonId).collection("scores")
    .orderBy("score", "desc").limit(boardLimit).get();
  const board = [];
  for (const doc of top.docs) {
    const entry = doc.data();
    if (typeof entry.name === "string" && /^Luma [A-F0-9]{6}$/.test(entry.name) &&
        integer(entry.score, 1, 20000)) board.push({name: entry.name, score: entry.score});
  }
  return {...result, board};
});

export const worldPresence = onCall(guarded, async (request) => {
  const {id, data} = player(request);
  const guild = roomCode(data.guild);
  const rooms = db.collection("world_presence");
  const ref = rooms.doc(id);
  const ticket = data.op === "join" ? randomUUID() : "";
  return db.runTransaction(async (tx) => {
    const before = (await tx.get(ref)).data() ?? {};
    const now = Date.now();
    const next = changePresence(before, data, guild, now, ticket);
    if (data.op === "leave") {
      if (next) tx.set(ref, {...next, coop: coOpEvidence(before, next, [], now)});
      return {now, guild: "", peers: []};
    }
    const recent = await tx.get(rooms.orderBy("pulse", "desc")
      .startAt(pulseKey(guild, now)).endAt(pulseKey(guild, now - lifetimeMs + 1))
      .limit(peerLimit + 1));
    const peers = [];
    for (const doc of recent.docs) {
      if (doc.id === id) continue;
      const peer = peerView(doc.id, doc.data(), guild, now);
      if (peer) peers.push(peer);
      if (peers.length === peerLimit) break;
    }
    if (next) tx.set(ref, {...next, coop: coOpEvidence(before, next, peers, now)});
    return {now, guild, peers, ...(ticket ? {ticket} : {})};
  });
});
