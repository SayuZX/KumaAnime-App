import {DocumentReference, FieldValue, Timestamp} from "firebase-admin/firestore";
import {db} from "../core/firebase";
import {sha256} from "../core/hash";
import {DAY_MS} from "../core/values";
import {recipientPolicy} from "./center";
import {claimDispatch, deliverPush, targetsFor} from "./messageNotifications";

export async function dispatchStanding(ref: DocumentReference, created: Timestamp) {
  const notification = await ref.get();
  if (notification.get("kind") !== "standing" || notification.get("read") ||
      !notification.createTime?.isEqual(created) || Date.now() - created.toMillis() > DAY_MS) return;
  const uid = ref.parent.parent!.id;
  const policy = await recipientPolicy(uid, "", "");
  if (!policy.allows("standing", "standing")) return;
  const targets = await targetsFor(uid, "standingNotifications");
  if (!targets.length) return;
  const dispatch = db.doc(`notification_dispatches/standing_${sha256(ref.path)}`);
  const accepted = new Set<string>();
  const claim = await claimDispatch(dispatch, accepted);
  if (claim === "done") return;
  if (claim === "busy") throw new Error("notification_dispatch_busy");
  const finish = {updatedAt: FieldValue.serverTimestamp(), leaseUntil: FieldValue.delete()};
  try {
    // No severity, appeal, moderator or reason goes to the lock screen or FCM.
    const delivery = await deliverPush(targets, id => ({
      ...policy.settings, kind: "standing", recipientUid: uid, updateId: ref.id,
      preview: "false", protected: "true", title: "Nova Moderation",
      body: id ? "Buka Nova untuk melihat pembaruan moderasi." : "Open Nova to view a moderation update.",
    }), DAY_MS, accepted);
    if (delivery.transient) throw new Error("notification_delivery_transient_failure");
    await dispatch.update({...finish, status: "sent", accepted: FieldValue.delete()});
  } catch (error) {
    await dispatch.update({...finish, status: "failed", accepted: [...accepted]});
    throw error;
  }
}
