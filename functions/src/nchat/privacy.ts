import type {DocumentSnapshot, Firestore, Transaction} from "firebase-admin/firestore";

export type PrivacyCheck = (key: string) => boolean;

// The caller pages accepted viewer edges. A stale forward edge must not grant
// access or expose a deleted contact while membership changes are in flight.
export async function mutualContacts(tx: Transaction, db: Firestore, owner: string, viewer: string,
  accepted: readonly DocumentSnapshot[], fields: string[] = [], dependencies?: Set<string>): Promise<DocumentSnapshot[]> {
  const candidates = accepted.filter(({id}) => id !== owner && id !== viewer && id !== "orbs-verified-bot");
  if (!candidates.length) return [];
  const links = await tx.getAll(...candidates.map(({id}) => db.doc(`users/${owner}/friends/${id}`)), {fieldMask: ["status"]});
  const shared = links.filter(doc => doc.get("status") === "accepted");
  if (!shared.length) return [];
  // A blocked or deleted account can become eligible again. Watch both the
  // current and rejected candidates without putting their IDs in the response.
  if (dependencies) {
    dependencies.add(`users/${owner}/blocks`);
    for (const {id} of shared) {
      dependencies.add(`users/${id}`);
      dependencies.add(`users/${id}/friends`);
      dependencies.add(`users/${id}/blocks`);
    }
  }
  const reverse = await tx.getAll(...shared.flatMap(({id}) => [
    db.doc(`users/${id}/friends/${owner}`), db.doc(`users/${id}/friends/${viewer}`),
    db.doc(`users/${id}/blocks/${owner}`), db.doc(`users/${owner}/blocks/${id}`),
    db.doc(`users/${id}/blocks/${viewer}`), db.doc(`users/${viewer}/blocks/${id}`),
  ]), {fieldMask: ["status"]});
  const contacts = shared.filter((_, i) => {
    const offset = i * 6;
    return reverse[offset].get("status") === "accepted" && reverse[offset + 1].get("status") === "accepted" &&
      !reverse[offset + 2].exists && !reverse[offset + 3].exists && !reverse[offset + 4].exists && !reverse[offset + 5].exists;
  });
  if (!contacts.length) return [];
  const profiles = await tx.getAll(...contacts.map(({id}) => db.doc(`users/${id}`)),
    {fieldMask: [...new Set([...fields, "anonymous", "provider", "deletedAt", "standing"])]});
  return profiles.filter(doc => doc.exists && !doc.get("deletedAt") && doc.get("standing") !== "suspended" &&
    doc.get("anonymous") !== true && doc.get("provider") !== "anonymous");
}

// Build one decision per viewer/owner. Never return private contact sets to a client.
export async function accessPolicy(tx: Transaction, db: Firestore, owner: string, viewer: string,
  dependencies?: Set<string>): Promise<PrivacyCheck> {
  if (owner === viewer) return () => true;
  if (!owner || !viewer || owner.includes("/") || viewer.includes("/")) return () => false;
  const [settings, blocked, reverse] = await tx.getAll(db.doc(`users/${owner}/nchatSettings/account`),
    db.doc(`users/${owner}/blocks/${viewer}`), db.doc(`users/${viewer}/blocks/${owner}`));
  const policy = settings.get("values") ?? {};
  if (blocked.exists || reverse.exists || policy.neverAllow?.includes(viewer)) return () => false;
  if (policy.alwaysAllow?.includes(viewer)) return () => true;
  const modes = new Set(Object.values(policy));
  const friends = (uid: string) => db.collection(`users/${uid}/friends`);
  const accepted = modes.has("friends") && (await tx.get(friends(owner).doc(viewer))).get("status") === "accepted";
  let mutual = false;
  if (modes.has("mutual")) {
    const mine = await tx.get(friends(viewer).where("status", "==", "accepted").select());
    for (let i=0; !mutual && i<mine.docs.length; i+=50) {
      mutual = (await mutualContacts(tx, db, owner, viewer, mine.docs.slice(i, i + 50), [], dependencies)).length > 0;
    }
  }
  return (key: string) => {
    switch (policy[key] ?? (key === "forwardPrivacy" ? "nobody" : "everyone")) {
      case "everyone": return true;
      case "friends": return accepted;
      case "selected": return policy.selected?.includes(viewer) === true;
      case "mutual": return mutual;
      default: return false;
    }
  };
}

export async function mayAccess(tx: Transaction, db: Firestore, owner: string, viewer: string, key: string,
  dependencies?: Set<string>): Promise<boolean> {
  return (await accessPolicy(tx, db, owner, viewer, dependencies))(key);
}
