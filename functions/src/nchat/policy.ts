import {DocumentData, FieldValue, Transaction} from "firebase-admin/firestore";
import {CallableRequest, HttpsError} from "firebase-functions/v2/https";
import {db} from "../core/firebase";
import {requireSignedIn} from "../core/guards";
import {asMap, asString, asStringList} from "../core/values";
import {Restriction, standingBlocks} from "./standing";

const eligible = ["member", "beta_tester", "betatester", "contributor", "moderator", "administrator", "admin", "developer", "owner", "founder"];
export const grants = ["pin", "invite", "announce", "moderate", "channels"];
export const roomKinds = ["group", "channel", "community"];
export const memberLimit = 1000;

// Legacy channels can have an audience larger than their explicit chat roster.
// The audience is a count, never an invitation or membership grant.
export function subscriberCountAfter(room: DocumentData, delta: number): number {
  const roster = room.participants.length;
  const previous = room.kind === "channel" && Number.isSafeInteger(room.subscriberCount) ?
    Math.max(room.subscriberCount, roster) : roster;
  return previous + delta;
}

export function validId(value: unknown): string {
  if (typeof value !== "string" || !/^[\w.:-]{1,256}$/.test(value) || value === "." || value === ".." ||
      /^__.*__$/.test(value) || value === "constructor" || value === "prototype") {
    throw new HttpsError("invalid-argument", "invalid_id");
  }
  return value;
}

export function text(value: unknown, limit: number, required = false): string {
  if (typeof value !== "string") throw new HttpsError("invalid-argument", "invalid_text");
  const clean = value.trim();
  if ((required && !clean) || clean.length > limit * 2 || Array.from(clean).length > limit || /[\u0000-\u0008\u000b\u000c\u000e-\u001f\u202a-\u202e]/u.test(clean)) {
    throw new HttpsError("invalid-argument", "invalid_text");
  }
  return clean;
}

export function canChat(profile: DocumentData | undefined) {
  return profile?.anonymous !== true && profile?.provider !== "anonymous" && !standingBlocks(profile, "nchat") &&
    eligible.includes(asString(profile?.role).trim().toLowerCase().replaceAll(" ", "_"));
}

export function checkMessageText(value: string) {
  return !/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u202a-\u202e]/u.test(value) &&
    !/(?:^|\s)@(everyone|all|here)\b/i.test(value) &&
    (value.match(/https?:\/\//gi)?.length ?? 0) <= 8 && (value.match(/(?:^|\s)@[\w.]+/g)?.length ?? 0) <= 12;
}

export async function requireParticipation(tx: Transaction, uid: string, feature: Restriction) {
  const profile = (await tx.get(db.collection("users").doc(uid))).data();
  assertAllowed(profile && canChat(profile) && !standingBlocks(profile, feature));
  return profile;
}

export async function requireSpaceCaller(request: CallableRequest<unknown>) {
  const {uid} = requireSignedIn(request);
  const data = asMap(request.data);
  if (data.owner !== uid) throw new HttpsError("permission-denied", "account_changed");
  const profile = (await db.collection("users").doc(validId(uid)).get()).data();
  if (!canChat(profile)) throw new HttpsError("permission-denied", "member_required");
  return {uid, data};
}

export function member(room: DocumentData, uid: string) {
  return !room.deletedAt && Array.isArray(room.participants) && room.participants.includes(uid);
}

export function permits(room: DocumentData, uid: string, permission: string): boolean {
  if (!member(room, uid)) return false;
  if (room.ownerId === uid) return true;
  if (["role", "assign", "customRole", "transfer", "delete"].includes(permission)) return false;
  if (Array.isArray(room.admins) && room.admins.includes(uid)) return true;
  if (!grants.includes(permission)) return false;
  if (["moderate", "pin", "announce"].includes(permission) && room.moderators?.includes(uid)) return true;
  const id = asString(asMap(room.memberRoles)[uid]);
  return !!id && asStringList(asMap(asMap(room.customRoles)[id]).permissions).includes(permission);
}

export function rank(room: DocumentData, uid: string): number {
  if (!member(room, uid)) return 0;
  if (room.ownerId === uid) return 4;
  if (room.admins?.includes(uid)) return 3;
  return permits(room, uid, "moderate") ? 2 : 1;
}

export function assertAllowed(condition: unknown): asserts condition {
  if (!condition) throw new HttpsError("permission-denied", "not_allowed");
}

// Bounded timestamps give a sliding window even across simultaneous requests.
// Read this after the other reads: Firestore transactions cannot read after writes.
export async function guardRate(tx: Transaction, uid: string, bucket: string, limit: number, periodMs: number): Promise<void> {
  const ref = db.collection("nchat_limits").doc(uid);
  const prev = (await tx.get(ref)).data()?.[bucket];
  const now = Date.now();
  const times: number[] = Array.isArray(prev) ? prev.filter((ms) => ms > now - periodMs) : [];
  if (times.length >= limit) throw new HttpsError("resource-exhausted", "too_many_requests");
  times.push(now);
  tx.set(ref, {[bucket]: times}, {merge: true});
}

export function addActivity(tx: Transaction, roomId: string, actor: string, action: string, target = "", detail = "") {
  tx.create(db.collection("chats").doc(roomId).collection("activity").doc(), {
    actor, action, target, detail, createdAt: FieldValue.serverTimestamp(),
  });
}
