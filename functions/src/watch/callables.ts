import {FieldValue} from "firebase-admin/firestore";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {Collections, db, REGION} from "../core/firebase";
import {clientIpHash, requireCaller} from "../core/guards";
import {sha256} from "../core/hash";
import {asBool, asInt, asMap, asMillis, asNonNegInt, asString, asStringList} from "../core/values";
import {writeAudit} from "../core/audit";
import {applyLedger, readWallet} from "../orbs/ledger";
import {recordTrustedReferralAction} from "../referral/serverEvents";
import {currentMembership, membershipRef} from "../payments/membership";
import {contribute, guildFor} from "../nchat/guild";
import {recordProgress} from "../quests/progress";
import {prepareWatchActivity} from "../quests/badgeActivity";
import {activityXp} from "../quests/xp";
import {
  calculateLevel,
  contentAccessDocId,
  dailyUsageDocId,
  DEFAULT_COMPLETION_THRESHOLD,
  deviceQuotaLimit,
  isEligibleForReward,
  isUsableDeviceHash,
  jakartaDayKey,
  jakartaDayResetMs,
  rewardDocId,
  updateWatchProgress,
  WatchSessionRecord,
} from "./watchLogic";

const DEFAULT_GUEST_QUOTA = 3;
const DEFAULT_LOGGED_IN_QUOTA = 6;
const XP_PER_EPISODE = 5;
const ORBS_PER_EPISODE = 5;

function quota(anonymous: boolean, membership: FirebaseFirestore.DocumentData | null) {
  if (anonymous) return DEFAULT_GUEST_QUOTA;
  return asNonNegInt(membership?.watchQuotaLimit, DEFAULT_LOGGED_IN_QUOTA);
}

export const watchGetQuota = onCall({region: REGION, enforceAppCheck: true}, async (request) => {
  const caller = requireCaller(request);
  const payload = asMap(request.data);
  const deviceHash = asString(payload.deviceHash, "");
  const now = Date.now();
  const dayKey = jakartaDayKey(now);
  const resetsAtMs = jakartaDayResetMs(now);

  const usageRef = db.collection("watch_daily_usage").doc(dailyUsageDocId(dayKey, caller.uid));
  const membership = caller.anonymous ? null : currentMembership((await membershipRef(caller.uid).get()).data(), now);
  const limit = quota(caller.anonymous, membership);

  const refs = [usageRef];
  const deviceTracked = isUsableDeviceHash(deviceHash);
  const deviceLimit = deviceQuotaLimit(limit);
  if (deviceTracked) {
    refs.push(db.collection("watch_daily_usage").doc(dailyUsageDocId(dayKey, `dev_${deviceHash}`)));
  }

  const snaps = await db.getAll(...refs);
  const used = snaps[0].exists ? asNonNegInt(snaps[0].data()?.used, 0) : 0;
  const deviceUsed = deviceTracked && snaps[1]?.exists ? asNonNegInt(snaps[1].data()?.used, 0) : 0;

  const remaining = limit === 0 ? 0 : Math.max(0, limit - used);
  const deviceRemaining = limit === 0 ? 0 : deviceTracked ? Math.max(0, deviceLimit - deviceUsed) : remaining;

  return {
    dayKey,
    used,
    limit,
    remaining: limit === 0 ? 0 : Math.min(remaining, deviceRemaining),
    accountRemaining: remaining,
    deviceRemaining,
    deviceUsed,
    deviceLimit: deviceTracked ? deviceLimit : 0,
    resetsAtMs,
    isGuest: caller.anonymous,
    unlimited: limit === 0,
    deviceTracked,
  };
});

export const watchStartSession = onCall({region: REGION, enforceAppCheck: true}, async (request) => {
  const caller = requireCaller(request);
  const payload = asMap(request.data);
  const contentId = asString(payload.contentId, "").trim();
  const contentKind = asString(payload.contentKind, "unknown").trim().toLowerCase();
  const episodeIndex = asInt(payload.episodeIndex, -1);
  const totalDurationMs = asNonNegInt(payload.totalDurationMs, 0);
  const deviceHash = asString(payload.deviceHash, "");
  const ipHash = clientIpHash(request, sha256) ?? "";

  if (!contentId || contentId.length > 512 || !["anime", "movie", "music", "unknown"].includes(contentKind) ||
      episodeIndex < 0) {
    throw new HttpsError("invalid-argument", "invalid_content_or_episode");
  }

  const now = Date.now();
  const dayKey = jakartaDayKey(now);
  const resetsAtMs = jakartaDayResetMs(now);
  const usageRef = db.collection("watch_daily_usage").doc(dailyUsageDocId(dayKey, caller.uid));
  const deviceTracked = isUsableDeviceHash(deviceHash);
  const deviceUsageRef = deviceTracked ?
    db.collection("watch_daily_usage").doc(dailyUsageDocId(dayKey, `dev_${deviceHash}`)) :
    null;
  const sessionRef = db.collection("watch_sessions").doc();
  const sessionId = sessionRef.id;

  return db.runTransaction(async (tx) => {
    const membership = caller.anonymous ? null : currentMembership((await tx.get(membershipRef(caller.uid))).data(), now);
    const contentSnap = await tx.get(
      db.collection(Collections.contentAccess).doc(
        contentAccessDocId(contentKind, contentId, episodeIndex),
      ),
    );
    const content = contentSnap.data();
    const releaseAt = asMillis(content?.releaseAt);
    if (content?.earlyAccess === true && (releaseAt === null || releaseAt > now) &&
        !asStringList(membership?.featureIds).includes("early_access")) {
      throw new HttpsError("permission-denied", "early_access_required");
    }
    const limit = quota(caller.anonymous, membership);
    const deviceLimit = deviceQuotaLimit(limit);
    const usageSnap = await tx.get(usageRef);
    const currentUsed = usageSnap.exists ? asNonNegInt(usageSnap.data()?.used, 0) : 0;

    if (limit > 0 && currentUsed >= limit) {
      throw new HttpsError("resource-exhausted", "daily_quota_exhausted");
    }

    let deviceUsed = 0;
    if (deviceUsageRef) {
      const deviceSnap = await tx.get(deviceUsageRef);
      deviceUsed = deviceSnap.exists ? asNonNegInt(deviceSnap.data()?.used, 0) : 0;
      if (deviceLimit > 0 && deviceUsed >= deviceLimit) {
        throw new HttpsError("resource-exhausted", "device_quota_exhausted");
      }
    }

    const nextUsed = currentUsed + 1;
    tx.set(usageRef, {
      uid: caller.uid,
      dayKey,
      used: nextUsed,
      limit,
      isGuest: caller.anonymous,
      updatedAt: FieldValue.serverTimestamp(),
      ...(usageSnap.exists ? {} : {createdAt: FieldValue.serverTimestamp()}),
    }, {merge: true});

    if (deviceUsageRef) {
      tx.set(deviceUsageRef, {
        scope: "device",
        deviceHash,
        dayKey,
        used: deviceUsed + 1,
        limit: deviceLimit,
        updatedAt: FieldValue.serverTimestamp(),
      }, {merge: true});
    }

    tx.set(sessionRef, {
      sessionId,
      uid: caller.uid,
      deviceHash,
      ipHash,
      contentId,
      contentKind,
      episodeIndex,
      totalDurationMs,
      playedMs: 0,
      lastPositionMs: 0,
      lastHeartbeatAtMs: now,
      completed: false,
      awarded: false,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });

    return {
      sessionId,
      dayKey,
      used: nextUsed,
      limit,
      remaining: limit === 0 ? 0 : Math.min(
        Math.max(0, limit - nextUsed),
        deviceUsageRef ? Math.max(0, deviceLimit - (deviceUsed + 1)) : Math.max(0, limit - nextUsed)
      ),
      accountRemaining: Math.max(0, limit - nextUsed),
      deviceRemaining: deviceUsageRef ? Math.max(0, deviceLimit - (deviceUsed + 1)) : 0,
      resetsAtMs,
      unlimited: limit === 0,
      deviceTracked,
    };
  });
});

export const watchHeartbeat = onCall({region: REGION, enforceAppCheck: true}, async (request) => {
  const caller = requireCaller(request);
  const payload = asMap(request.data);
  const sessionId = asString(payload.sessionId, "");
  const currentPositionMs = asNonNegInt(payload.currentPositionMs, 0);
  const isPlaying = asBool(payload.isPlaying, true);
  const speed = typeof payload.speed === "number" ? payload.speed : 1.0;

  if (!sessionId) {
    throw new HttpsError("invalid-argument", "missing_session_id");
  }

  const sessionRef = db.collection("watch_sessions").doc(sessionId);
  const snap = await sessionRef.get();
  if (!snap.exists) {
    throw new HttpsError("not-found", "session_not_found");
  }

  const data = snap.data()!;
  if (data.uid !== caller.uid) {
    throw new HttpsError("permission-denied", "not_session_owner");
  }

  if (data.completed === true) {
    return {playedMs: data.playedMs, eligible: isEligibleForReward(data as WatchSessionRecord)};
  }

  const now = Date.now();
  const sessionRecord: WatchSessionRecord = {
    sessionId,
    uid: data.uid,
    deviceHash: data.deviceHash || "",
    contentId: asString(data.contentId),
    contentKind: asString(data.contentKind, "unknown"),
    episodeIndex: asInt(data.episodeIndex, 0),
    totalDurationMs: asNonNegInt(data.totalDurationMs, 0),
    playedMs: asNonNegInt(data.playedMs, 0),
    lastPositionMs: asNonNegInt(data.lastPositionMs, 0),
    lastHeartbeatAtMs: asNonNegInt(data.lastHeartbeatAtMs, now),
    completed: false,
    awarded: false,
  };

  const updated = updateWatchProgress(sessionRecord, currentPositionMs, isPlaying, speed, now);

  await sessionRef.update({
    playedMs: updated.session.playedMs,
    lastPositionMs: updated.session.lastPositionMs,
    lastHeartbeatAtMs: now,
    updatedAt: FieldValue.serverTimestamp(),
  });

  return {
    playedMs: updated.session.playedMs,
    eligible: isEligibleForReward(updated.session),
    skippedForward: updated.skippedForward,
  };
});

export const watchCompleteSession = onCall({region: REGION, enforceAppCheck: true}, async (request) => {
  const caller = requireCaller(request);
  const payload = asMap(request.data);
  const sessionId = asString(payload.sessionId, "");
  const finalPositionMs = asNonNegInt(payload.finalPositionMs, 0);
  const speed = typeof payload.speed === "number" ? payload.speed : 1.0;

  if (!sessionId) {
    throw new HttpsError("invalid-argument", "missing_session_id");
  }

  const now = Date.now();
  const sessionRef = db.collection("watch_sessions").doc(sessionId);

  return db.runTransaction(async (tx) => {
    const sessionSnap = await tx.get(sessionRef);
    if (!sessionSnap.exists) {
      throw new HttpsError("not-found", "session_not_found");
    }

    const data = sessionSnap.data()!;
    if (data.uid !== caller.uid) {
      throw new HttpsError("permission-denied", "not_session_owner");
    }

    const sessionRecord: WatchSessionRecord = {
      sessionId,
      uid: data.uid,
      deviceHash: data.deviceHash || "",
      contentId: asString(data.contentId),
      contentKind: asString(data.contentKind, "unknown"),
      episodeIndex: asInt(data.episodeIndex, 0),
      totalDurationMs: asNonNegInt(data.totalDurationMs, 0),
      playedMs: asNonNegInt(data.playedMs, 0),
      lastPositionMs: asNonNegInt(data.lastPositionMs, 0),
      lastHeartbeatAtMs: asNonNegInt(data.lastHeartbeatAtMs, now),
      completed: data.completed === true,
      awarded: data.awarded === true,
    };

    const updated = updateWatchProgress(sessionRecord, finalPositionMs, true, speed, now);
    const finalSession = updated.session;

    if (!isEligibleForReward(finalSession, DEFAULT_COMPLETION_THRESHOLD)) {
      tx.update(sessionRef, {
        playedMs: finalSession.playedMs,
        lastPositionMs: finalSession.lastPositionMs,
        lastHeartbeatAtMs: now,
        completed: true,
        updatedAt: FieldValue.serverTimestamp(),
      });
      return {
        awarded: false,
        reason: "insufficient_watch_progress",
        playedMs: finalSession.playedMs,
        totalDurationMs: finalSession.totalDurationMs,
      };
    }

    const rewardId = rewardDocId(
      caller.uid,
      finalSession.contentKind,
      finalSession.contentId,
      finalSession.episodeIndex,
    );
    const rewardRef = db.collection("watch_rewards").doc(rewardId);
    const rewardSnap = await tx.get(rewardRef);

    if (rewardSnap.exists) {
      tx.update(sessionRef, {
        completed: true,
        updatedAt: FieldValue.serverTimestamp(),
      });
      return {
        awarded: false,
        reason: "already_rewarded",
        playedMs: finalSession.playedMs,
      };
    }

    // Provision or update user doc atomically
    const userRef = db.collection(Collections.users).doc(caller.uid);
    const userSnap = await tx.get(userRef);
    const wallet = await readWallet(tx, caller.uid, [`watch_${rewardId}`]);
    let currentXp = 0;
    let clanId = "";
    if (userSnap.exists) {
      const userData = userSnap.data()!;
      currentXp = asNonNegInt(userData.xp, 0);
      clanId = asString(userData.clanId, "");
    }

    const kind = finalSession.contentKind;
    const paced = finalSession.totalDurationMs >= 60000 && now - (asMillis(data.createdAt) ?? now) >= Math.max(30000, finalSession.playedMs / 3);
    const watchKind = paced && (kind === "anime" || kind === "movie" && finalSession.episodeIndex === 0) ? kind : undefined;
    const activity = paced && (kind === "anime" || kind === "movie") ?
      await prepareWatchActivity(tx, caller.uid, now, watchKind,
        finalSession.contentId.includes(":") ? sha256(finalSession.contentId) : undefined, finalSession.episodeIndex) : null;
    const xpAwarded = activity ? await activityXp(tx, db, caller.uid, XP_PER_EPISODE, now) : 0;
    const guild = xpAwarded ? await guildFor(tx, caller.uid, clanId) : null;
    const newXp = currentXp + xpAwarded;
    const newLevel = calculateLevel(newXp);

    // A referral action may only originate from this server-observed, eligible
    // completion. The deterministic referral id in the helper makes a retry
    // harmless and replaces the old client-reported action endpoint.
    await recordTrustedReferralAction(tx, caller.uid, "episode_watched", {
      type: "watch_reward",
      id: rewardId,
    });

    tx.set(rewardRef, {
      id: rewardId,
      uid: caller.uid,
      contentId: finalSession.contentId,
      contentKind: finalSession.contentKind,
      episodeIndex: finalSession.episodeIndex,
      xpAwarded,
      orbsAwarded: ORBS_PER_EPISODE,
      sessionId,
      awardedAt: FieldValue.serverTimestamp(),
    });

    // Orbs are never mirrored to `users.orbs`: that legacy field can be
    // stale and must not be used to authorize a spend/quest.  The deterministic
    // ledger id makes retries and concurrent completion calls harmless.
    applyLedger(tx, wallet, {
      uid: caller.uid,
      entryId: `watch_${rewardId}`,
      kind: "watch_reward",
      amount: ORBS_PER_EPISODE,
      lockedDelta: 0,
      eventId: null,
      refType: "watch_reward",
      refId: rewardId,
      note: `${finalSession.contentKind}:${finalSession.contentId}:${finalSession.episodeIndex}`,
      actorUid: caller.uid,
    });

    tx.set(userRef, {
      xp: newXp,
      level: newLevel,
      ...(activity ? {episodesWatched: FieldValue.increment(1)} : {}),
      updatedAt: FieldValue.serverTimestamp(),
    }, {merge: true});

    if (activity) {
      activity();
      recordProgress(tx, caller.uid, "watch", now, {xp: xpAwarded});
    }
    if (guild) contribute(tx, guild, xpAwarded, now);

    tx.update(sessionRef, {
      playedMs: finalSession.playedMs,
      lastPositionMs: finalSession.lastPositionMs,
      lastHeartbeatAtMs: now,
      completed: true,
      awarded: true,
      updatedAt: FieldValue.serverTimestamp(),
    });

    writeAudit(tx, {
      category: "entitlement",
      action: "watch_xp_rewarded",
      actorType: "user",
      actorUid: caller.uid,
      subjectUid: caller.uid,
      refPath: `watch_rewards/${rewardId}`,
      metadata: {
        contentId: finalSession.contentId,
        contentKind: finalSession.contentKind,
        episodeIndex: finalSession.episodeIndex,
        xp: xpAwarded,
        orbs: ORBS_PER_EPISODE,
        playedMs: finalSession.playedMs,
      },
    });

    return {
      awarded: true,
      xpAwarded,
      orbsAwarded: ORBS_PER_EPISODE,
      newXp,
      newLevel,
    };
  });
});
