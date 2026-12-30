import {DocumentData, DocumentReference, FieldPath, FieldValue, Transaction} from "firebase-admin/firestore";
import {HttpsError} from "firebase-functions/v2/https";
import {writeAudit} from "../core/audit";
import {Collections, db} from "../core/firebase";
import {asMap, asNonNegInt, asString, DAY_MS, Json} from "../core/values";
import {enqueueNotification} from "../nchat/outbox";
import {sha256} from "../core/hash";
import {applyLedger, readWallet, walletFrom, walletRef} from "../orbs/ledger";
import {calculateLevel} from "../watch/watchLogic";
import {catalog, Definition} from "./catalog";
import {recordProgress, windowAt} from "./progress";
import {prepareBadgeActivity} from "./badgeActivity";

const states = db.collection(Collections.questStates);
const pending = db.collection("quest_pending");
const historySize = 30;

function checkOwner(uid: string, input: Json) {
  if (input.owner !== undefined && input.owner !== uid) throw new HttpsError("permission-denied", "account_changed");
}

export function loginStreak(last: number, streak: number, now: number, checkIn: boolean) {
  const day = windowAt("daily", now).start;
  const checkedIn = last === day;
  if (checkedIn) return {streak, checkedIn};
  const current = last === day - DAY_MS ? streak : 0;
  return {streak: current + Number(checkIn), checkedIn: checkIn};
}

async function count(tx: Transaction, uid: string, item: Definition, now: number, level: number, streak: number, checkedIn: boolean) {
  const {objective, start, target} = item;
  if (!objective) return 0;
  if (objective === "level") return level;
  if (objective === "streak" && !start) return streak;
  if (objective === "streak") {
    if (streak === 0) return 0;
    const lastDay = windowAt("daily", now).start - (checkedIn ? 0 : DAY_MS);
    const firstDay = lastDay - (streak - 1) * DAY_MS;
    const days = await tx.get(db.collection("quest_activity").doc(uid).collection("checkin")
      .where("at", ">=", Math.max(firstDay, start)).where("at", "<=", now).orderBy("at", "desc")
      .limit(Math.min(target, streak)).select());
    return days.size;
  }
  const events = db.collection("quest_activity").doc(uid).collection(objective);
  const result = await tx.get(events.where("at", ">=", start).where("at", "<=", now).orderBy("at", "desc")
    .limit(target).select("amount"));
  return result.docs.reduce((sum, doc) => sum + asNonNegInt(doc.get("amount")), 0);
}

async function evaluate(tx: Transaction, uid: string, now: number, state: DocumentData, user: DocumentData, checkIn = false) {
  const {active, nextChange} = catalog((await tx.get(db.collection("nchat_quests"))).docs, now);
  const last = asNonNegInt(state.lastCheckIn);
  const {checkedIn, streak} = loginStreak(last, asNonNegInt(state.streak), now, checkIn);
  const today = windowAt("daily", now);
  const checkingIn = checkIn && last < today.start;
  const history = states.doc(uid).collection("completed");
  const refs = active.map(item => history.doc(item.key));
  const past = refs.length ? await tx.getAll(...refs) : [];
  const level = calculateLevel(asNonNegInt(user.xp));
  const quests = await Promise.all(active.map(async (item, index) => {
    const record = past[index].data();
    const total = record ? item.target :
      await count(tx, uid, item, now, level, streak, checkedIn) +
        Number(checkingIn && (item.objective === "checkin" || (item.objective === "streak" && item.start > 0)));
    const completed = !!item.objective && total >= item.target;
    const claimed = record?.claimedAt != null;
    return {...item, progress: Math.min(total, item.target), completed, claimed,
      rewardOrbs: record ? asNonNegInt(record.rewardOrbs) : item.rewardOrbs,
      completedAt: record?.completedAt ?? (completed ? now : 0)};
  }));
  const fresh = quests.filter((q, i) => q.completed && !past[i].exists)
    .map(({id, title, titleId, category, key, rewardOrbs}) => ({
      id, title, titleId, category, key, rewardOrbs, completedAt: now, at: now, claimedAt: null,
    }));
  const activity = checkingIn || fresh.length ? await prepareBadgeActivity(tx, uid, now,
    {login: checkingIn, completions: fresh.length}) : null;
  return {quests, fresh, checkedIn, streak, day: today.start, nextChange, resetAt: today.end, write: () => {
    activity?.();
    const patch: DocumentData = {};
    if (checkingIn) {
      patch.lastCheckIn = today.start;
      patch.streak = streak;
      recordProgress(tx, uid, "checkin", now);
    }
    for (const item of fresh) {
      const {id, title, titleId, category, key} = item;
      tx.create(history.doc(key), item);
      recordProgress(tx, uid, "completion", now, {achievement: category === "achievement"});
      const notice = db.doc(`users/${uid}/notifications/${sha256(`quest:${key}`)}`);
      tx.create(notice, {kind: "quest", payload: {title, titleId, questId: id},
        read: false, createdAt: FieldValue.serverTimestamp()});
      enqueueNotification(tx, notice);
    }
    if (fresh.length) {
      patch.completedCount = FieldValue.increment(fresh.length);
      patch.latestCompletion = {key: fresh[0].key, title: fresh[0].title, titleId: fresh[0].titleId, count: fresh.length};
    }
    if (checkingIn || fresh.length) tx.set(states.doc(uid), {uid, ...patch, updatedAt: FieldValue.serverTimestamp()}, {merge: true});
  }};
}

async function snapshots(tx: Transaction, uid: string) {
  const [state, profile] = await tx.getAll(states.doc(uid), db.collection(Collections.users).doc(uid));
  const user = profile.data();
  if (!user || user.anonymous === true || user.provider === "anonymous" || user.standing === "suspended") {
    throw new HttpsError("permission-denied", "member_required");
  }
  return {state: state.data() ?? {}, user};
}

export async function missionState(uid: string, input: Json) {
  checkOwner(uid, input);
  if (Object.keys(input).some(field => field !== "owner" && field !== "before")) {
    throw new HttpsError("invalid-argument", "invalid_quest_query");
  }
  const cursor = asMap(input.before);
  if (input.before != null && (!Number.isSafeInteger(cursor.at) || !/^[\w.-]{1,180}$/.test(asString(cursor.key)))) {
    throw new HttpsError("invalid-argument", "invalid_cursor");
  }
  return db.runTransaction(async tx => {
    const now = Date.now();
    const {state, user} = await snapshots(tx, uid);
    const [wallet, verified] = await tx.getAll(walletRef(uid), db.collection(Collections.verifiedClaims).doc(uid));
    const {write, fresh, ...result} = await evaluate(tx, uid, now, state, user);
    let query = states.doc(uid).collection("completed").orderBy("at", "desc").orderBy(FieldPath.documentId(), "desc");
    if (input.before != null) query = query.startAfter(cursor.at, cursor.key);
    const page = await tx.get(query.limit(historySize + 1));
    const history: DocumentData[] = page.docs.map(doc => doc.data());
    if (fresh.length && !input.before) {
      history.push(...fresh);
      history.sort((a, b) => b.at - a.at || (a.key < b.key ? 1 : -1));
    }
    write();
    return {now, ...result, history: history.slice(0, historySize), hasMore: history.length > historySize, wallet: walletFrom(wallet.data()),
      state, user, verifiedClaimed: verified.exists};
  });
}

export async function claimMissions(uid: string, input: Json) {
  checkOwner(uid, input);
  const checkIn = input.action === "checkin";
  const all = input.action === "all";
  const partial = all && input.allowPartial === true;
  const allowed = new Set(["owner", "action", ...(checkIn ? ["day"] : all ? ["keys"] : ["questId", "key"])]);
  if (partial) allowed.add("allowPartial");
  const asked = all ? input.keys : [input.key];
  if (!checkIn && (!Array.isArray(asked) || !asked.length || asked.length > 100 ||
      asked.some(key => typeof key !== "string" || !/^[\w.-]{1,180}$/.test(key)))) {
    throw new HttpsError("invalid-argument", "invalid_claim");
  }
  if (Object.keys(input).some(key => !allowed.has(key)) || (!checkIn && !all && input.action !== "claim" && input.action !== undefined)) {
    throw new HttpsError("invalid-argument", "invalid_claim");
  }
  return db.runTransaction(async tx => {
    const now = Date.now();
    const {state, user} = await snapshots(tx, uid);
    const result = await evaluate(tx, uid, now, state, user, checkIn);
    if (checkIn) {
      if (input.day !== result.day || asNonNegInt(state.lastCheckIn) > result.day) {
        throw new HttpsError("failed-precondition", "quest_expired");
      }
      result.write();
      return {status: "checked_in", streak: result.streak, rewardOrbs: 0};
    }
    const keys = new Set(asked as string[]);
    const selected = result.quests.filter(q => keys.has(q.key) && (all || q.id === input.questId));
    if (!partial && selected.length !== keys.size) throw new HttpsError("failed-precondition", "quest_expired");
    if (!partial && selected.some(q => !q.completed)) throw new HttpsError("failed-precondition", "quest_not_completed");
    const payable = selected.filter(q => q.completed && !q.claimed);
    if (partial) for (const item of selected) if (item.completed) keys.delete(item.key);
    const wallet = await readWallet(tx, uid, payable.map(q => `quest_${q.key}`));
    if (wallet.entriesSeen.size) throw new HttpsError("failed-precondition", "quest_ledger_conflict");
    result.write();
    let rewardOrbs = 0;
    for (const item of payable) {
      const receipt = states.doc(uid).collection("completed").doc(item.key);
      const entryId = `quest_${item.key}`;
      if (item.rewardOrbs) applyLedger(tx, wallet, {uid, entryId, kind: "quest_reward", amount: item.rewardOrbs,
        lockedDelta: 0, eventId: item.key, refType: "quest", refId: item.id, actorUid: uid});
      tx.update(receipt, {claimedAt: now, rewardOrbs: item.rewardOrbs});
      rewardOrbs += item.rewardOrbs;
    }
    if (payable.length) {
      tx.set(states.doc(uid), {uid, claimedCount: FieldValue.increment(payable.length), updatedAt: FieldValue.serverTimestamp()}, {merge: true});
      writeAudit(tx, {category: "ledger", action: "quest_claim", actorType: "user", actorUid: uid,
        refPath: states.doc(uid).path, subjectUid: uid, metadata: {rewardOrbs, keys: payable.map(q => q.key)}});
    }
    return {status: partial && keys.size ? "partial" : "claimed", rewardOrbs, count: payable.length,
      balance: wallet.state.balance, ...(partial ? {skipped: [...keys]} : {})};
  });
}

type MilestoneSettlement = (tx: Transaction, uid: string, user: DocumentData, completions: number, at: number) => Promise<void>;

async function settle(ref: DocumentReference, milestones?: MilestoneSettlement) {
  await db.runTransaction(async tx => {
    const task = await tx.get(ref);
    if (!task.exists) return;
    const uid = task.get("uid");
    const [state, profile] = await tx.getAll(states.doc(uid), db.collection(Collections.users).doc(uid));
    const user = profile.data();
    if (user && user.anonymous !== true && user.provider !== "anonymous" && user.standing !== "suspended") {
      const evaluated = await evaluate(tx, uid, task.get("at"), state.data() ?? {}, user);
      await milestones?.(tx, uid, user, evaluated.fresh.length, task.get("at"));
      evaluated.write();
      tx.set(states.doc(uid), {uid, progressAt: FieldValue.serverTimestamp(), progressionAt: FieldValue.serverTimestamp()}, {merge: true});
    }
    tx.delete(ref);
  });
}

// A transactional, coalescing queue persists across worker restarts. The state
// and claim paths perform their own evaluation and never trust queue latency.
export function startQuestWorker(milestones?: MilestoneSettlement) {
  let stopped = false;
  let timer: NodeJS.Timeout;
  const dirty = new Set<string>();
  const live = db as typeof db & {onChange: (listener: (paths: string[]) => void) => () => void};
  const stop = live.onChange(paths => {
    for (const path of paths) {
      if (path === "*" || path === "app_config/leaderboard" || /^users\/[^/]+\/(blocks|friends|nchatSettings)\//.test(path)) {
        for (const kind of ["user", "clan", "community"]) dirty.add(kind);
      } else if (path.startsWith("nova_rank/")) dirty.add(path.split("/")[1]);
      else if (path.startsWith("avatar_decorations/") || /^nova_progression\/[^/]+$/.test(path)) dirty.add("user");
      else if (/^clans\/[^/]+$/.test(path) || path === "app_config/clans") dirty.add("clan");
      else if (path.startsWith("nchat_directory/")) dirty.add("community");
    }
  });
  let lastPublished = 0;
  async function drain() {
    let delay = 3000;
    try {
      if (dirty.size && Date.now() - lastPublished >= 10000) {
        const batch = db.batch();
        const changes = [...dirty];
        dirty.clear();
        for (const kind of changes) batch.set(db.doc(`nchat_meta/rank_${kind}`), {updatedAt: FieldValue.serverTimestamp()});
        try {
          await batch.commit();
          lastPublished = Date.now();
        } catch (error) {
          for (const kind of changes) dirty.add(kind);
          throw error;
        }
      }
      const page = await pending.orderBy("at").limit(24).get();
      for (const doc of page.docs) {
        if (stopped) return;
        try {
          await settle(doc.ref, milestones);
        } catch (error) {
          console.error("quest_settlement_deferred", error instanceof Error ? error.name : "unknown");
          delay = 15000;
        }
      }
      if (page.size === 24 && delay === 3000) delay = 0;
    } catch (error) {
      console.error("quest_worker_deferred", error instanceof Error ? error.name : "unknown");
      delay = 15000;
    }
    if (!stopped) timer = setTimeout(drain, delay).unref();
  }
  void drain();
  return () => { stopped = true; stop(); clearTimeout(timer); };
}
