import {DocumentReference, DocumentSnapshot, FieldValue, Timestamp} from "firebase-admin/firestore";
import {MulticastMessage, SendResponse} from "firebase-admin/messaging";
import {resolve} from "node:path";
import {sha256} from "../core/hash";
import {callEvent, mentioned, previewText} from "./policy";
import {projectClanInvitation, recipientPolicy, recordActivity, unreadBadge, visibleAvatar} from "./center";
import {pushEnvelope} from "./push";
import {logger} from "firebase-functions/v2";
import {onDocumentCreated} from "firebase-functions/v2/firestore";
import {Collections, db, messaging, REGION} from "../core/firebase";
import {asBool, asInt, asMap, asMillis, asString, asStringList, DAY_MS} from "../core/values";

interface DeviceTarget {
  token: string;
  platform: string;
  locale: string;
  refs: DocumentSnapshot[];
  protected: boolean;
}

interface DeliveryCount {
  success: number;
  failure: number;
  transient: number;
}

const invalidTokenCodes = new Set([
  "messaging/invalid-registration-token",
  "messaging/registration-token-not-registered",
]);

const transientCodes = new Set([
  "messaging/internal-error",
  "messaging/message-rate-exceeded",
  "messaging/quota-exceeded",
  "messaging/server-unavailable",
  "messaging/unknown-error",
]);

function clean(value: unknown, max: number): string {
  const result = asString(value).replace(/\s+/g, " ").trim().slice(0, max);
  return result.replace(/[\ud800-\udbff]$/, "");
}

function displayName(data: Record<string, unknown>): string {
  return clean(data.displayName, 80) ||
    clean(data.nickname, 80) ||
    clean(data.username, 80) ||
    "Nova";
}

function messageBody(data: Record<string, unknown>, locale: string): string {
  const text = clean(previewText(data.forwardCaption || data.text), 160);
  const id = locale.toLowerCase().startsWith("id");
  const type = asString(data.type, "text");
  const subtype = asString(data.subtype);
  if (subtype === "location") return `📍 ${text || (id ? "Lokasi" : "Location")}`;
  if (subtype === "poll") return `📊 ${text || "Poll"}`;
  if (subtype === "checklist") return `✅ ${text || "Checklist"}`;
  if (subtype === "share") {
    const title = clean(asMap(data.share).title, 300);
    return `🎬 ${text || title || (id ? "Bagikan anime" : "Anime share")}`;
  }
  if (type === "image") return text || (id ? "📷 Foto" : "📷 Photo");
  if (type === "video") return text || "🎥 Video";
  if (type === "audio") return id ? "🎤 Pesan suara" : "🎤 Voice message";
  if (type === "gif") return "🎬 GIF";
  if (type === "sticker") return id ? "🩵 Stiker" : "🩵 Sticker";
  if (type === "file") return clean(data.fileName, 160) || "📎 File";
  return text || (id ? "Pesan baru" : "New message");
}

export async function claimDispatch(ref: DocumentReference, accepted?: Set<string>): Promise<"claimed" | "done" | "busy"> {
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const data = snap.data() ?? {};
    if (["sent", "skipped", "abandoned"].includes(asString(data.status))) return "done";
    if (asInt(data.attempts) >= 8) {
      tx.set(ref, {
        status: "abandoned",
        leaseUntil: FieldValue.delete(),
        updatedAt: FieldValue.serverTimestamp(),
      }, {merge: true});
      return "done";
    }
    const lease = data.leaseUntil;
    if (asString(data.status) === "processing" &&
        lease instanceof Timestamp &&
        lease.toMillis() > Date.now()) {
      return "busy";
    }
    if (accepted) {
      accepted.clear();
      for (const id of asStringList(data.accepted)) accepted.add(id);
    }
    tx.set(ref, {
      status: "processing",
      attempts: FieldValue.increment(1),
      leaseUntil: Timestamp.fromMillis(Date.now() + 120_000),
      updatedAt: FieldValue.serverTimestamp(),
      ...(snap.exists ? {} : {
        createdAt: FieldValue.serverTimestamp(),
        expiresAt: Timestamp.fromMillis(Date.now() + 30 * 86_400_000),
      }),
    }, {merge: true});
    return "claimed";
  });
}

export async function targetsFor(uid: string, preference = "messageNotifications"): Promise<DeviceTarget[]> {
  const devices = db.collection("users").doc(uid).collection("devices");
  const [snap, registry] = process.env.NOVA_DATABASE ? await db.runTransaction(async tx => {
    const rows = await tx.get(devices);
    if (rows.empty) return [rows, null] as const;
    const state = await tx.get(db.doc(`nchat_security/${uid}`));
    const policy: Map<string, boolean> = require(resolve(__dirname, "../../../../server/nchat-security.cjs"))
      .devicePolicy(state.data(), rows.docs);
    const {ownerRef} = require(resolve(__dirname, "../../../../server/nchat-notifications.cjs"));
    const eligible = [];
    for (const row of rows.docs) {
      if (!policy.has(row.id)) continue;
      const token = asString(row.get("fcmToken")).trim();
      if (!token) continue;
      const owner = await tx.get(ownerRef(db, token) as DocumentReference);
      if (!owner.exists || owner.get("path") === row.ref.path) eligible.push(row);
    }
    return [{docs: eligible}, policy] as const;
  }, {readOnly: true}) : [await devices.get(), null] as const;
  const targets = new Map<string, DeviceTarget>();
  for (const doc of snap.docs) {
    const data = doc.data();
    const token = asString(data.fcmToken).trim();
    if (!token ||
        data.enabled === false ||
        (preference === "securityNotifications" && data.notificationsAllowed !== true) ||
        data.notificationsAllowed === false ||
        data[preference] === false) continue;
    const existing = targets.get(token);
    if (existing) {
      existing.refs.push(doc);
      existing.protected ||= registry?.get(doc.id) === true;
      continue;
    }
    targets.set(token, {
      token,
      platform: asString(data.platform, "android").toLowerCase(),
      locale: asString(data.locale, "id"),
      refs: [doc],
      protected: registry?.get(doc.id) === true,
    });
  }
  return [...targets.values()];
}

async function deleteInvalidTargets(
  targets: DeviceTarget[],
  responses: SendResponse[],
): Promise<void> {
  const removals = responses.flatMap((response, index) => {
    const code = response.error?.code ?? "";
    if (!invalidTokenCodes.has(code)) return [];
    return targets[index].refs.map(doc => {
      if (!process.env.NOVA_DATABASE) return doc.ref.delete({lastUpdateTime: doc.updateTime});
      const {removeDevice} = require(resolve(__dirname, "../../../../server/nchat-notifications.cjs"));
      return db.runTransaction(tx => removeDevice(tx, doc.ref, doc.updateTime));
    });
  });
  await Promise.allSettled(removals);
}

function countResponses(responses: SendResponse[]): DeliveryCount {
  return responses.reduce<DeliveryCount>((count, response) => {
    if (response.success) count.success += 1;
    else {
      count.failure += 1;
      if (transientCodes.has(response.error?.code ?? "")) count.transient += 1;
    }
    return count;
  }, {success: 0, failure: 0, transient: 0});
}

export async function sendMulticast(
  targets: DeviceTarget[],
  message: Omit<MulticastMessage, "tokens">,
  accepted?: Set<string>,
): Promise<DeliveryCount> {
  if (process.env.FIRESTORE_EMULATOR_HOST) throw new Error("fcm_unavailable_in_emulator");
  const count: DeliveryCount = {success: 0, failure: 0, transient: 0};
  for (let offset = 0; offset < targets.length; offset += 500) {
    const page = targets.slice(offset, offset + 500);
    const response = await messaging.sendEachForMulticast({
      ...message,
      tokens: page.map((target) => target.token),
    });
    if (accepted) response.responses.forEach((result, index) => {
      if (result.success) accepted.add(sha256(page[index].token));
    });
    await deleteInvalidTargets(page, response.responses);
    const pageCount = countResponses(response.responses);
    count.success += pageCount.success;
    count.failure += pageCount.failure;
    count.transient += pageCount.transient;
  }
  return count;
}

export async function deliverPush(targets: DeviceTarget[], build: (id: boolean, protectedDevice: boolean) => Record<string, string>,
  ttl = DAY_MS, accepted?: Set<string>) {
  const total: DeliveryCount = {success: 0, failure: 0, transient: 0};
  const groups = new Map<string, DeviceTarget[]>();
  for (const target of targets) {
    if (accepted?.has(sha256(target.token))) continue;
    const key = `${target.platform}:${target.locale.toLowerCase().startsWith("id")}:${target.protected}`;
    const group = groups.get(key);
    if (group) group.push(target);
    else groups.set(key, [target]);
  }
  const results = await Promise.allSettled([...groups.values()].map(async (group) => {
    const device = group[0];
    const indonesian = device.locale.toLowerCase().startsWith("id");
    const data = {...build(indonesian, device.protected), locale: indonesian ? "id" : "en"};
    const sent = await sendMulticast(group, pushEnvelope(data, device.platform === "ios", ttl), accepted);
    total.success += sent.success;
    total.failure += sent.failure;
    total.transient += sent.transient;
  }));
  // Wait for successful sibling groups before a retry records its checkpoint.
  for (const result of results) if (result.status === "rejected") throw result.reason;
  return total;
}

const skipped = {success: 0, failure: 0, transient: 0};
async function deliverToRecipient(
  uid: string, baseData: Record<string, string>, senderName: string, chatName: string,
  conversationKind: string, messageData: Record<string, unknown>, unread: unknown,
): Promise<DeliveryCount> {
  const {conversationId, senderId, messageId} = baseData;
  const policy = await recipientPolicy(uid, conversationId, senderId);
  if (policy.blocked || policy.user.standing === "suspended" || policy.user.anonymous === true) return skipped;
  const text = `${asString(messageData.forwardCaption)}\n${asString(messageData.text)}`;
  if (conversationKind === "direct") await projectClanInvitation(uid, senderId, text);
  const event = baseData.event || (mentioned(text, asString(policy.user.username)) ? "mention" :
    messageData.replyToId && messageData.replySenderId === uid ? "reply" : "message");
  if (conversationKind === "direct" && policy.nickname) senderName = clean(policy.nickname, 80);
  const title = conversationKind === "direct" || !chatName ? senderName : `${senderName} · ${chatName}`;
  if (event === "mention" || event === "reply" || event === "reaction") {
    await recordActivity(uid, event, baseData.updateId || `${conversationId}:${messageId}`, {
      conversationId, conversationKind, messageId, senderId, title: policy.preview ? title : "",
    });
  }
  if (!policy.allows(conversationKind, event) || (event !== "reaction" && unread === 0)) return skipped;
  if (conversationKind === "direct" && event !== "reaction" && policy.values.requestNotifications === false &&
      !asStringList(policy.values.acceptedRequests).includes(conversationId) && !asStringList(policy.values.archived).includes(conversationId)) {
    const friend = await db.doc(`users/${uid}/friends/${senderId}`).get();
    if (friend.get("status") !== "accepted") {
      const sent = await db.collection(`chats/${conversationId}/messages`).where("senderId", "==", uid).limit(1).select().get();
      if (!sent.docs.length) return skipped;
    }
  }
  const targets = await targetsFor(uid);
  if (!targets.length) return skipped;
  const [badge, avatar] = await Promise.all([
    unreadBadge(uid, policy.settings.badgeEnabled === "true"),
    policy.showAvatar ? visibleAvatar(baseData.senderAvatar, senderId, uid) : "",
  ]);
  return deliverPush(targets, (id, locked) => {
    const show = policy.preview && !locked;
    const fallback = id ? "Pesan baru" : "New message";
    const body = event === "reaction" ? (id ? "Menanggapi pesan Anda" : "Reacted to your message") :
      messageBody(messageData, id ? "id" : "en");
    return {...baseData, ...policy.settings, event, preview: String(show), protected: String(locked), recipientUid: uid,
      badge: String(badge), title: show ? title : "NChat", body: show ? body : fallback,
      senderName: show ? senderName : "", senderAvatar: show ? avatar : "", chatName: show ? chatName : ""};
  });
}

export async function dispatchReaction(snap: DocumentSnapshot, revision: Timestamp, actor: string) {
  const msg = snap.data();
  if (!actor || !snap.updateTime?.isEqual(revision) || !msg || msg.deleted || actor === msg.senderId ||
      (asMillis(msg.expiresAt) ?? Infinity) <= Date.now() ||
      !Object.values(asMap(msg.reactions)).some((users) => asStringList(users).includes(actor))) return;
  const chat = snap.ref.parent.parent!;
  const [room, user] = await db.getAll(chat, db.doc(`users/${actor}`));
  const members = asStringList(room.get("participants"));
  if (room.get("deletedAt") || !members.includes(actor) || !members.includes(msg.senderId) ||
      (asMillis(asMap(room.get("clearedAt"))[msg.senderId]) ?? 0) >= (asMillis(msg.createdAt) ?? Infinity) ||
      asStringList(msg.hiddenFor).includes(msg.senderId) || asStringList(room.get("hiddenFor")).includes(msg.senderId)) return;
  const kind = room.get("clanId") ? "clan" : asString(room.get("kind"), "direct");
  const profile = user.data() ?? {};
  const result = await deliverToRecipient(msg.senderId, {kind: "message", event: "reaction", conversationId: chat.id,
    conversationKind: kind, senderId: actor, messageId: snap.id, senderAvatar: clean(profile.photoURL || profile.avatar, 512),
    createdAt: String(revision.toMillis()), updateId: sha256(`${snap.ref.path}:${actor}:${revision.seconds}:${revision.nanoseconds}`)},
  displayName(profile), clean(room.get("name"), 100), kind, msg, undefined);
  if (result.transient) throw new Error("notification_delivery_transient_failure");
}

export async function dispatchRead(ref: DocumentReference, uid: string, revision: Timestamp) {
  if (!uid) return;
  const room = await ref.get();
  if (!room.exists || asMap(room.get("unread"))[uid] !== 0 ||
      !asStringList(room.get("participants")).includes(uid) && room.get("kind") !== "support") return;
  const targets = await targetsFor(uid);
  if (!targets.length) return;
  const policy = await recipientPolicy(uid, ref.id, "");
  const badge = await unreadBadge(uid, policy.settings.badgeEnabled === "true");
  const result = await deliverPush(targets, () => ({kind: "message_read", recipientUid: uid, conversationId: ref.id,
    through: String(revision.toMillis()), badge: String(badge), badgeEnabled: policy.settings.badgeEnabled}));
  if (result.transient) throw new Error("notification_delivery_transient_failure");
}

export async function dispatchCall(ref: DocumentReference, revision: Timestamp) {
  const snap = await ref.get();
  const row = snap.data();
  if (!row) return;
  const age = Date.now() - revision.toMillis();
  const updated = !!snap.updateTime?.isEqual(revision) ||
    (row.status === "ongoing" && row.answeredAt instanceof Timestamp && row.answeredAt.isEqual(revision));
  const kind = callEvent(row.status, age, !!snap.createTime?.isEqual(revision), updated);
  if (!kind) return;
  const {callerId, calleeId, chatId} = row;
  const ringing = kind === "call";
  if (!calleeId || callerId === calleeId || !asStringList(row.participants).includes(calleeId)) return;
  const targets = await targetsFor(calleeId, ringing ? "callNotifications" : "callCleanup");
  if (!targets.length) return;
  const data = {kind, callId: ref.id, status: row.status, callerUid: callerId, calleeUid: calleeId,
    recipientUid: calleeId, chatId, convId: chatId, callType: row.type};
  if (!ringing) {
    const clear = await deliverPush(targets, () => ({kind, callId: ref.id, recipientUid: calleeId}), 300_000);
    if (clear.transient) throw new Error("notification_delivery_transient_failure");
    if (row.status !== "missed" || row.answeredAt || !chatId) return;
    const policy = await recipientPolicy(calleeId, chatId, callerId);
    if (policy.blocked || !policy.allows("direct", row.type)) return;
    const recipients = await targetsFor(calleeId, "callNotifications");
    if (!recipients.length) return;
    const updateId = sha256(`missed:${calleeId}:${ref.id}`);
    const missed = await deliverPush(recipients, (id, locked) => ({
      ...policy.settings, kind: "missedCall", conversationId: chatId, conversationKind: "direct",
      callType: row.type, recipientUid: calleeId, updateId, preview: "false", protected: String(locked),
      title: "NChat", body: id ? "Panggilan tidak terjawab" : "Missed call",
    }), 300_000);
    if (missed.transient) throw new Error("notification_delivery_transient_failure");
    return;
  }
  const policy = await recipientPolicy(calleeId, chatId, callerId);
  if (policy.blocked || !policy.allows("direct", row.type)) return;
  const sender = (await db.doc(`users/${callerId}`).get()).data() ?? {};
  const avatar = policy.showAvatar ? await visibleAvatar(clean(sender.photoURL || sender.avatarUrl || sender.avatar, 512), callerId, calleeId) : "";
  const expiresAt = revision.toMillis() + 45_000;
  if ((await ref.get()).get("status") !== "ringing" || Date.now() >= expiresAt) return;
  const result = await deliverPush(targets, (id, locked) => {
    const show = policy.preview && !locked;
    const video = row.type === "video";
    const title = id ? (video ? "Panggilan video masuk" : "Panggilan suara masuk") :
      (video ? "Incoming video call" : "Incoming voice call");
    const callerName = show ? clean(policy.nickname, 80) || displayName(sender) : "NChat";
    return {...data, ...policy.settings, protected: String(locked), preview: String(show), title, body: callerName,
      callerName, callerAvatar: show ? avatar : "", expiresAt: String(expiresAt)};
  }, Math.max(0, expiresAt - Date.now()));
  if (result.transient) throw new Error("notification_delivery_transient_failure");
}

export const notifyChatMessageCreated = onDocumentCreated({
  document: "chats/{chatId}/messages/{messageId}",
  region: REGION,
  retry: true,
  timeoutSeconds: 300,
  memory: "512MiB",
}, async (event) => {
  if (event.data) await dispatchChatMessage(event.data);
});

export async function dispatchChatMessage(messageSnap: DocumentSnapshot) {
  const messageData = messageSnap.data();
  if (!messageData) return;
  const senderId = asString(messageData.senderId).trim();
  if (!senderId ||
      asBool(messageData.deleted) ||
      asBool(messageData.suppressNotification) ||
      (asMillis(messageData.expiresAt) ?? Infinity) <= Date.now() ||
      asString(messageData.subtype) === "event") return;

  const chatId = messageSnap.ref.parent.parent!.id;
  const messageId = messageSnap.id;
  const dispatchRef = db.collection(Collections.notificationDispatches).doc(`${chatId}_${messageId}`);
  const claim = await claimDispatch(dispatchRef);
  if (claim === "done") return;
  if (claim === "busy") throw new Error("notification_dispatch_busy");

  try {
    const createdAt = messageData.createdAt;
    if (createdAt instanceof Timestamp &&
        Date.now() - createdAt.toMillis() > 86_400_000) {
      await dispatchRef.set({
        status: "skipped",
        reason: "message_expired",
        leaseUntil: FieldValue.delete(),
        updatedAt: FieldValue.serverTimestamp(),
      }, {merge: true});
      return;
    }
    const [chatSnap, senderSnap] = await Promise.all([
      db.collection("chats").doc(chatId).get(),
      db.collection("users").doc(senderId).get(),
    ]);
    if (!chatSnap.exists || chatSnap.get("deletedAt")) {
      await dispatchRef.set({
        status: "skipped",
        reason: "chat_missing",
        leaseUntil: FieldValue.delete(),
        updatedAt: FieldValue.serverTimestamp(),
      }, {merge: true});
      return;
    }

    const chatData = chatSnap.data() ?? {};
    let participants = asStringList(chatData.participants);
    if (chatData.kind === "support") {
      const requester = chatData.requesterId;
      if (!requester || chatId !== `support_${requester}` || senderSnap.get("anonymous") === true ||
          senderSnap.get("standing") === "suspended") {
        participants = [];
      } else if (senderId === requester) {
        const staff = await db.collection("users").where("role", "in", ["founder", "moderator", "Founder", "Moderator"])
          .select("standing", "anonymous").get();
        participants = [requester, ...staff.docs.filter((s) => s.get("standing") !== "suspended" &&
          s.get("anonymous") !== true).map((s) => s.id)];
      } else {
        const role = asString(senderSnap.get("role")).toLowerCase();
        participants = ["founder", "moderator"].includes(role) ? [senderId, requester] : [];
      }
    }
    if (!participants.includes(senderId)) {
      await dispatchRef.set({
        status: "skipped",
        reason: "sender_not_participant",
        leaseUntil: FieldValue.delete(),
        updatedAt: FieldValue.serverTimestamp(),
      }, {merge: true});
      return;
    }
    const hiddenFor = new Set([
      ...asStringList(chatData.hiddenFor),
      ...asStringList(messageData.hiddenFor),
    ]);
    const messageTime = asMillis(messageData.createdAt) ?? messageSnap.createTime?.toMillis() ?? Date.now();
    const cleared = asMap(chatData.clearedAt);
    const recipients = [...new Set(participants)]
      .filter((uid) => uid !== senderId && !hiddenFor.has(uid) && (asMillis(cleared[uid]) ?? 0) < messageTime);
    const senderData = senderSnap.data() ?? {};
    const senderName = clean(messageData.senderName, 80) || displayName(senderData);
    const senderAvatar = clean(senderData.photoURL || senderData.avatarUrl || senderData.avatar || messageData.senderAvatar, 512);
    const conversationKind = chatData.clanId ? "clan" : clean(chatData.kind, 32) || "direct";
    const chatName = clean(chatData.name || chatData.title, 100);
    const baseData = {
      kind: "message",
      conversationId: chatId,
      conversationKind,
      messageId,
      senderId,
      senderName,
      senderAvatar: /^https?:\/\//.test(senderAvatar) ? senderAvatar : "",
      createdAt: String(messageTime),
    };

    const total: DeliveryCount = {success: 0, failure: 0, transient: 0};
    for (let offset = 0; offset < recipients.length; offset += 20) {
      const page = recipients.slice(offset, offset + 20);
      const results = await Promise.all(page.map((uid) => deliverToRecipient(
        uid,
        baseData,
        senderName,
        chatName,
        conversationKind,
        messageData,
        conversationKind === "support" && uid !== chatData.requesterId ? undefined : asMap(chatData.unread)[uid],
      )));
      for (const result of results) {
        total.success += result.success;
        total.failure += result.failure;
        total.transient += result.transient;
      }
    }

    if (total.transient > 0) {
      await dispatchRef.set({
        status: "failed",
        successCount: total.success,
        failureCount: total.failure,
        updatedAt: FieldValue.serverTimestamp(),
      }, {merge: true});
      throw new Error("notification_delivery_transient_failure");
    }
    await dispatchRef.set({
      status: "sent",
      successCount: total.success,
      failureCount: total.failure,
      recipientCount: recipients.length,
      completedAt: FieldValue.serverTimestamp(),
      leaseUntil: FieldValue.delete(),
      lastError: FieldValue.delete(),
      updatedAt: FieldValue.serverTimestamp(),
    }, {merge: true});
    logger.info("chat message notifications dispatched", {
      recipients: recipients.length,
      success: total.success,
      failure: total.failure,
    });
  } catch (err) {
    await dispatchRef.set({
      status: "failed",
      lastError: clean(String(err), 500),
      leaseUntil: FieldValue.delete(),
      updatedAt: FieldValue.serverTimestamp(),
    }, {merge: true});
    logger.error("chat message notification dispatch failed", {
      code: err instanceof Error ? err.name : "delivery_failed",
    });
    throw err;
  }
}
