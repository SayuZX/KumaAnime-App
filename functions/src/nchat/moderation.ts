import {DocumentData, FieldValue, Transaction} from "firebase-admin/firestore";
import {writeAudit} from "../core/audit";
import {db} from "../core/firebase";
import {isAdminRole} from "../core/guards";
import {asString, asStringList} from "../core/values";
import {enqueueNotification} from "./outbox";
import {assertAllowed, text, validId} from "./policy";
import {normalizeStanding} from "./standing";

export const ADMIN = 2;

export function staffRank(profile: DocumentData | undefined) {
  const role = asString(profile?.role).trim().toLowerCase();
  const grants = asStringList(profile?.permissions).map(value => value.trim().toLowerCase());
  return isAdminRole(role, grants) ? ADMIN : Number(role === "moderator" || grants.includes("moderator"));
}

export function standingNotice(tx: Transaction, uid: string, payload: Record<string, string>) {
  const ref = db.collection(`users/${uid}/notifications`).doc();
  tx.create(ref, {kind: "standing", payload, read: false, createdAt: FieldValue.serverTimestamp()});
  enqueueNotification(tx, ref, "standing");
}

// Local room roles confer no Nova privileges. An officer using the older space menus
// is still accountable and cannot evade the global hierarchy via those endpoints.
export async function prepareRoomAction(tx: Transaction, actor: string, caller: DocumentData,
  target: string, operation: string, path: string, rawReason: unknown, minutes = "") {
  const role = staffRank(caller);
  if (!role || actor === target) return;
  const subject = (await tx.get(db.collection("users").doc(validId(target)))).data();
  assertAllowed(subject && !subject.deletedAt && staffRank(subject) < role);
  const reason = text(rawReason, 1000, true);
  assertAllowed(reason.replace(/\p{Cf}/gu, "").trim());
  const id = db.collection("audit_logs").doc().id;
  return () => {
    writeAudit(tx, {category: "standing", action: operation, actorType: role === ADMIN ? "admin" : "moderator",
      actorUid: actor, subjectUid: target, refPath: path, reasons: [reason], metadata: {id}});
    tx.set(db.doc("nchat_meta/moderation"), {revision: FieldValue.increment(1)}, {merge: true});
    standingNotice(tx, target, {operation, caseId: id, reason, durationMinutes: minutes,
      status: normalizeStanding(subject.standing) ?? ""});
  };
}
