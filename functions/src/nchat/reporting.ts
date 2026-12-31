import {DocumentData, FieldValue, Firestore, Transaction} from "firebase-admin/firestore";
import {asMillis, asString} from "../core/values";
import {postKinds} from "./board_content";
import {member, roomKinds} from "./policy";

type SourceType = "message" | "member" | "room" | "clan" | "board_post" | "board_comment" | "profile_post" | "profile_comment";
type Links = {roomId?: string; messageId?: string; postId?: string};
export type ReportSource = Links & {type: SourceType; text: string; createdAt: number | null};
type Scope = {clan?: boolean; msgId?: string; target?: string; postId?: string; commentId?: string};

const media = ["image", "video", "gif", "file", "audio", "sticker", "voice", "location", "event"];

function excerpt(type: SourceType, row: DocumentData): string {
  // Never copy attachments, coordinates, reply previews, identities of voters or forward origins.
  const parts: unknown[] = [];
  switch (type) {
    case "message": {
      const kind = media.includes(row.subtype) ? row.subtype : row.type;
      if (media.includes(kind)) parts.push(`[${kind}]`);
      parts.push(row.forwardCaption, row.text, row.share?.title, row.poll?.question, row.checklist?.title);
      if (Array.isArray(row.poll?.options)) parts.push(...row.poll.options.slice(0, 10));
      if (Array.isArray(row.checklist?.tasks)) parts.push(...row.checklist.tasks.slice(0, 100).map((task: DocumentData) => task?.text));
      break;
    }
    case "board_comment": case "profile_comment": parts.push(row.body); break;
    case "profile_post":
      if (media.includes(row.media?.kind)) parts.push(`[${row.media.kind}]`);
      parts.push(row.body, row.shared?.title);
      break;
    case "board_post":
      parts.push(row.title, row.body, row.media);
      if (Array.isArray(row.options)) parts.push(...row.options.slice(0, 8));
      break;
    case "member": parts.push(row.displayName || row.nickname, row.username); break;
    case "room": parts.push(row.name || row.title, row.description); break;
    case "clan": parts.push(row.name, row.tag, row.motto, row.description); break;
  }
  const text = parts.filter(value => typeof value === "string" && value).join("\n").trim();
  const short = text.length > 1000 ? Array.from(text.slice(0, 2000)).slice(0, 1000).join("") : text;
  return short.replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u202a-\u202e\u2066-\u2069]/gu, "");
}

export function sourceFor(type: SourceType, row: DocumentData, links: Links = {}): ReportSource {
  const at = asMillis(row.createdAt);
  return {type, text: excerpt(type, row), createdAt: at === null ? null : Math.trunc(at), ...links};
}

export function readableMessage(room: DocumentData, row: DocumentData | undefined, viewer: string, now: number): row is DocumentData {
  const cleared = asMillis(room.clearedAt?.[viewer]);
  return !!row && !row.deleted && !row.deletedAt && !row.hiddenFor?.includes(viewer) &&
    (cleared === null || (asMillis(row.createdAt) ?? 0) > cleared) && (!row.expiresAt || (asMillis(row.expiresAt) ?? 0) > now);
}

// Older Board clients placed the item reference before the reason. It is only
// an address: the room grant, parent, item and author must all be resolved.
export function boardAddress(reason: string) {
  const match = /^board\/([a-zA-Z0-9]{20})(?:\/([a-zA-Z0-9]{20}))?: /.exec(reason);
  return match && {postId: match[1], commentId: match[2] ?? ""};
}

export async function spaceReport(tx: Transaction, db: Firestore, uid: string, id: string, scope: Scope, now: number,
  reportedAt?: number) {
  if (scope.clan) {
    const clan = (await tx.get(db.collection("clans").doc(id))).data();
    if (!clan || clan.deletedAt) return null;
    return {target: "", clanId: id, source: sourceFor("clan", clan)};
  }
  const {msgId = "", target = "", postId, commentId = ""} = scope;
  const profile = msgId.startsWith("user_");
  const ref = db.collection("chats").doc(id);
  const room = profile ? null : (await tx.get(ref)).data();
  if (profile) {
    if (msgId !== `user_${target}` || [uid, target].sort().join("_") !== id) return null;
  } else if (!room || !member(room, uid) || (room.kind === "support" && room.requesterId !== uid)) return null;
  const links = {convId: id, msgId};
  if (room && postId) {
    if (!roomKinds.includes(room.kind)) return null;
    const post = ref.collection("board").doc(postId);
    const parent = (await tx.get(post)).data();
    if (!parent || parent.deletedAt || parent.deleted || !postKinds.includes(parent.kind)) return null;
    const item = commentId ? (await tx.get(post.collection("comments").doc(commentId))).data() : parent;
    const author = asString(item?.uid);
    if (!item || item.deletedAt || item.deleted || !author || author === uid) return null;
    return {...links, postId, commentId, target: author,
      source: sourceFor(commentId ? "board_comment" : "board_post", item, {roomId: id, postId})};
  }
  if (room && msgId) {
    const doc = await tx.get(ref.collection("messages").doc(msgId));
    const row = doc.data();
    const sender = asString(row?.senderId);
    if (!readableMessage(room, row, uid, now) || !sender || sender === uid ||
        ((room.kind ?? "direct") === "direct" && !member(room, sender)) ||
        (reportedAt !== undefined && row.edited && (asMillis(doc.updateTime) ?? Infinity) > reportedAt)) return null;
    return {...links, target: sender, source: sourceFor("message", row, {roomId: id, messageId: msgId})};
  }
  if (target) {
    if (uid === target || (room && !member(room, target))) return null;
    const account = (await tx.get(db.collection("users").doc(target))).data();
    if (!account || account.deletedAt) return null;
    return {...links, target, source: sourceFor("member", account, profile ? {} : {roomId: id})};
  }
  return room ? {...links, target: "", source: sourceFor("room", room, {roomId: id})} : null;
}

export function createReport(tx: Transaction, db: Firestore, reporterId: string, reason: string,
  report: {target: string; source: ReportSource; [key: string]: unknown}) {
  tx.create(db.collection("reports").doc(), {...report, type: report.source.type, status: "pending", reason, reporterId,
    createdAt: FieldValue.serverTimestamp()});
  tx.set(db.doc("nchat_meta/moderation"), {revision: FieldValue.increment(1)}, {merge: true});
}
