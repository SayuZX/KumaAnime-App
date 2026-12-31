import {HttpsError} from "firebase-functions/v2/https";
import {db} from "../core/firebase";

const perMinute = {state: 30, invoice: 30, checkout: 15, history: 30, sync: 15};

export async function limitBilling(uid: string, operation: keyof typeof perMinute) {
  const ref = db.collection("billing_limits").doc(`${uid}_${operation}`);
  await db.runTransaction(async (tx) => {
    const current = (await tx.get(ref)).data();
    const now = Date.now();
    if (!current || current.until <= now) {
      tx.set(ref, {count: 1, until: now + 60_000});
    } else {
      if (current.count >= perMinute[operation]) throw new HttpsError("resource-exhausted", "billing_rate_limited");
      tx.update(ref, {count: current.count + 1});
    }
  });
}
