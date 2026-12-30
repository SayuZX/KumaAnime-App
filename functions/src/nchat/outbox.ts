import {DocumentReference, FieldValue, GrpcStatus, QueryDocumentSnapshot, Timestamp, Transaction} from "firebase-admin/firestore";
import {logger} from "firebase-functions/v2";
import {resolve} from "node:path";
import {db} from "../core/firebase";
import {DAY_MS} from "../core/values";
import {dispatchCall, dispatchChatMessage, dispatchRead, dispatchReaction} from "../notifications/messageNotifications";
import {projectAchievements} from "../notifications/center";
import {dispatchQuest} from "../quests/dispatch";
import {dispatchRelease} from "../notifications/contentRelease";
import {dispatchStanding} from "../notifications/standing";
import {dispatchRequestUpdate} from "../requests/notifications";
import {dispatchFriend, dispatchSpaceBoard, dispatchSpaceInvitation} from "./notifications";

const outbox = db.collection("nchat_outbox");
const concurrency = 4;
const maxAttempts = 8;
const leaseMs = 300_000;

export function enqueueNotification(tx: Transaction, source: DocumentReference, ownerUid?: string) {
  if (process.env.NOVA_NCHAT_OUTBOX !== "1") return;
  tx.create(outbox.doc(), {source, ...(ownerUid && {ownerUid}), attempts: 0, dueAt: FieldValue.serverTimestamp()});
}

// The job and its source write share one commit time. Re-read current state,
// but never deliver a new document (or a replacement invite) for an old job.
async function deliver(job: QueryDocumentSnapshot) {
  const source: DocumentReference = job.get("source");
  const created = job.createTime;
  const ownerUid = job.get("ownerUid") || "";
  switch (source.parent.id) {
    case "nchat_security":
      return require(resolve(__dirname, "../../../../server/nchat-security.cjs"))
        .dispatchLogin(source, ownerUid, job.get("login"), job.get("recipient"));
    case "messages": {
      const message = await source.get();
      if (message.createTime?.isEqual(created)) await dispatchChatMessage(message);
      else if (ownerUid) await dispatchReaction(message, created, ownerUid);
      return;
    }
    case "calls": return dispatchCall(source, created);
    case "chats": return dispatchRead(source, ownerUid, created);
    case "devices": return projectAchievements(source, created);
    case "notifications":
      if (ownerUid === "standing") return dispatchStanding(source, created);
      return ownerUid === "contentRelease" ? dispatchRelease(source, created) : dispatchQuest(source, created);
    case "friends": return dispatchFriend(source, created);
    case "request_updates": {
      const update = await source.get();
      if (update.createTime?.isEqual(created)) await dispatchRequestUpdate(update);
      return;
    }
    case "spaceInvites": return dispatchSpaceInvitation(source, created);
    case "board": return dispatchSpaceBoard(source, created);
    default: throw new Error("invalid_outbox_source");
  }
}

async function processJob(job: QueryDocumentSnapshot) {
  const version = {lastUpdateTime: job.updateTime};
  const attempts = job.get("attempts") + 1;
  if (attempts > maxAttempts || Date.now() - job.createTime.toMillis() > DAY_MS) {
    await job.ref.delete(version);
    return;
  }

  // dueAt doubles as the lease deadline. Only the winner of the conditional
  // write may deliver, and a late worker cannot acknowledge a newer attempt.
  const claim = await job.ref.update({attempts, dueAt: Timestamp.fromMillis(Date.now() + leaseMs)}, version);
  const lease = {lastUpdateTime: claim.writeTime};
  try {
    await deliver(job);
  } catch {
    if (attempts < maxAttempts) {
      const delay = 5000 * 2 ** (attempts - 1);
      await job.ref.update({dueAt: Timestamp.fromMillis(Date.now() + delay)}, lease);
      logger.warn("NChat notification deferred", {attempts});
      return;
    }
    logger.error("NChat notification attempts exhausted", {attempts});
  }
  await job.ref.delete(lease);
}

export function startOutbox(): () => void {
  const head = outbox.orderBy("dueAt").limit(concurrency);
  const active = new Set<string>();
  let pending: QueryDocumentSnapshot[] = [];
  let stopped = process.env.NOVA_NCHAT_OUTBOX !== "1";
  let unsubscribe: (() => void) | undefined;
  let wake: NodeJS.Timeout | undefined;
  let reconnect: NodeJS.Timeout | undefined;
  let backoff = 1000;

  function reconnectLater() {
    if (stopped || reconnect) return;
    unsubscribe?.();
    clearTimeout(wake);
    pending = [];
    logger.warn("NChat outbox connection interrupted", {retryMs: backoff});
    reconnect = setTimeout(listen, backoff);
    backoff = Math.min(60_000, backoff * 2);
  }

  function pump() {
    if (stopped || reconnect) return;
    clearTimeout(wake);
    for (const job of pending) {
      if (active.size >= concurrency) break;
      if (active.has(job.id)) continue;
      const delay = job.get("dueAt").toMillis() - Date.now();
      if (delay > 0) {
        wake = setTimeout(pump, delay);
        break;
      }
      active.add(job.id);
      void processJob(job).catch((error) => {
        // Another worker may have already leased or completed this version.
        if (error.code !== GrpcStatus.FAILED_PRECONDITION && error.code !== GrpcStatus.NOT_FOUND) reconnectLater();
      }).finally(() => {
        active.delete(job.id);
        pending = pending.filter((doc) => doc.id !== job.id || !doc.updateTime.isEqual(job.updateTime));
        pump();
      });
    }
  }

  function listen() {
    reconnect = undefined;
    unsubscribe = head.onSnapshot((snapshot) => {
      backoff = 1000;
      pending = snapshot.docs;
      pump();
    }, reconnectLater);
  }

  if (!stopped) listen();
  return () => {
    stopped = true;
    unsubscribe?.();
    clearTimeout(wake);
    clearTimeout(reconnect);
  };
}
