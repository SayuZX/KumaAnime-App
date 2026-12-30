import {MulticastMessage} from "firebase-admin/messaging";
import {sha256} from "../core/hash";
import {DAY_MS} from "../core/values";

// APNs duplicates the alert title and body in aps; fit large Unicode profile
// names and tokenized avatar URLs without cutting a UTF-16 surrogate in half.
function fitPayload(data: Record<string, string>, ios: boolean) {
  const alertBytes = ios ? Buffer.byteLength(JSON.stringify([data.title, data.body])) : 0;
  const budget = 3456 - alertBytes;
  if (Buffer.byteLength(JSON.stringify(data)) <= budget) return data;
  const copy = {...data};
  delete copy.senderAvatar;
  delete copy.callerAvatar;
  if (Buffer.byteLength(JSON.stringify(copy)) > budget) {
    for (const key of ["chatName", "senderName", "callerName", "title", "body"]) {
      if (copy[key]) copy[key] = Array.from(copy[key]).slice(0, 48).join("");
    }
  }
  return copy;
}

// APNs collapse identifiers are limited to 64 bytes, not 64 Unicode scalars.
export function pushEnvelope(data: Record<string, string>, ios: boolean, ttl = DAY_MS): Omit<MulticastMessage, "tokens"> {
  data = fitPayload(data, ios);
  const call = data.kind === "call" || data.kind === "call_cancel";
  const clear = data.kind === "call_cancel" || data.kind === "message_read";
  const tag = sha256(`${data.recipientUid}:${call ? "call" : "chat"}:${data.callId || data.conversationId || data.updateId}`);
  if (!ios) {
    // An FCM notification block bypasses Android MessagingStyle and our action receiver.
    return {data, android: {priority: "high", ttl, ...(call && {collapseKey: tag})}};
  }
  const headers = {"apns-expiration": String(Math.floor((Date.now() + ttl) / 1000))};
  const badge = data.badgeEnabled === "false" ? 0 : data.badge ? Number(data.badge) : undefined;
  if (clear) return {data, apns: {
    headers: {...headers, "apns-priority": "5", "apns-push-type": "background", "apns-collapse-id": tag},
    payload: {aps: {contentAvailable: true}},
  }};
  const message = data.kind === "message";
  const category = data.protected === "true" ? undefined : call ? "NCHAT_CALL" : message ? "NCHAT_MESSAGE" : undefined;
  // Unique IDs preserve history in each APNs thread, while retries replace the same alert.
  const collapse = call ? tag : sha256(`${tag}:${data.updateId || data.messageId}`);
  return {data, apns: {
    headers: {...headers, "apns-priority": "10", "apns-push-type": "alert", "apns-collapse-id": collapse},
    payload: {aps: {
      alert: {title: data.title, body: data.body}, threadId: tag,
      ...(category && {category}), ...(badge !== undefined && {badge}),
      ...(data.sound !== "false" && {sound: "default"}),
      ...((message || call) && {mutableContent: true}),
    }},
  }};
}
