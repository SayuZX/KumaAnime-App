import {DocumentSnapshot, FieldPath, FieldValue, Query} from "firebase-admin/firestore";
import {CallableRequest, HttpsError, onCall} from "firebase-functions/v2/https";
import {Collections, db, REGION} from "../core/firebase";
import {requireSignedIn} from "../core/guards";
import {asMap, asString} from "../core/values";
import {peerUid, recordSend, transition, validUid} from "./policy";
import {accessPolicy, mayAccess, mutualContacts} from "../nchat/privacy";
import {enqueueNotification} from "../nchat/outbox";
import {standingBlocks} from "../nchat/standing";

const guarded = {region: REGION, enforceAppCheck: true, maxInstances: 12};
const users = db.collection(Collections.users);
const pageSize = 16;
const friends = (uid: string) => users.doc(uid).collection("friends");
const block = (owner: string, peer: string) => users.doc(owner).collection("blocks").doc(peer);

function session(request: CallableRequest<unknown>) {
  const {uid} = requireSignedIn(request);
  const data = asMap(request.data);
  if (data.owner !== uid) throw new HttpsError("permission-denied", "friend_account_changed");
  return {uid, data};
}

function identity(doc: DocumentSnapshot) {
  const data = doc.data() ?? {};
  const username = asString(data.username);
  const nickname = asString(data.displayName) || asString(data.nickname) || username || doc.id;
  const avatar = asString(data.photoURL) || asString(data.avatarUrl) || asString(data.avatar);
  return {uid: doc.id, nickname, username, avatar: avatar.length <= 2048 && !avatar.startsWith("data:") ? avatar : ""};
}

function member(doc: DocumentSnapshot) {
  return doc.exists && doc.id !== "orbs-verified-bot" &&
    doc.get("anonymous") !== true && doc.get("provider") !== "anonymous" && !standingBlocks(doc.data(), "nchat");
}

export const friendshipChange = onCall(guarded, async (request) => {
  const {uid, data} = session(request);
  const peer = peerUid(data.peer, uid);
  const mine = friends(uid).doc(peer);
  const theirs = friends(peer).doc(uid);
  const myBlock = block(uid, peer);
  const quota = db.collection("friend_request_limits").doc(uid);
  await db.runTransaction(async (tx) => {
    const refreshRanks = () => tx.set(db.doc("nchat_meta/rank_user"), {updatedAt: FieldValue.serverTimestamp()});
    const invalidate = (user: DocumentSnapshot) => {
      if (user.exists) tx.update(user.ref, {socialRevision: FieldValue.serverTimestamp()});
    };
    if (data.action === "unblock") {
      if (!(await tx.get(myBlock)).exists) return;
      refreshRanks();
      tx.delete(myBlock);
      return;
    }
    if (data.action === "block") {
      const [target, sender, link] = await tx.getAll(users.doc(peer), users.doc(uid), mine);
      if (!target.exists) throw new HttpsError("not-found", "friend_unavailable");
      invalidate(sender);
      if (link.get("status") === "accepted") invalidate(target);
      refreshRanks();
      tx.set(myBlock, {createdAt: FieldValue.serverTimestamp()});
      tx.delete(mine);
      tx.delete(theirs);
      return;
    }
    const [a, b, left, right] = await tx.getAll(mine, theirs, myBlock, block(peer, uid));
    const op = transition(data.action, a.get("status"), b.get("status"), left.exists || right.exists);
    if (op === "delete") {
      if (a.get("status") === "accepted") {
        const [sender, target] = await tx.getAll(users.doc(uid), users.doc(peer));
        refreshRanks();
        invalidate(sender);
        invalidate(target);
      }
      tx.delete(mine);
      tx.delete(theirs);
      return;
    }
    const [sender, target] = await tx.getAll(users.doc(uid), users.doc(peer));
    if (!member(sender) || !member(target)) throw new HttpsError("not-found", "friend_unavailable");
    if (op === "send") {
      if (standingBlocks(sender.data(), "friends") || !await mayAccess(tx, db, peer, uid, "friendPrivacy")) {
        throw new HttpsError("permission-denied", "friend_unavailable");
      }
      const limit = await tx.get(quota);
      enqueueNotification(tx, theirs);
      tx.set(quota, {sends: recordSend(limit.get("sends"), peer, Date.now())});
    } else {
      refreshRanks();
      invalidate(sender);
      invalidate(target);
    }
    const since = FieldValue.serverTimestamp();
    tx.set(mine, {...identity(target), status: op === "send" ? "outgoing" : "accepted", since});
    tx.set(theirs, {...identity(sender), status: op === "send" ? "incoming" : "accepted", since});
  });
  return {ok: true};
});

// Only return mutual edges, never the peer's private list. Page the caller's
// side so cursors reveal nothing about non-mutual users on the other side.
async function mutual(uid: string, peer: string, after: string) {
  return db.runTransaction(async tx => {
    if (!await mayAccess(tx, db, peer, uid, "friendsPrivacy")) return {items: [], next: null};
    let query = friends(uid).where("status", "==", "accepted").orderBy(FieldPath.documentId()).select();
    if (after) query = query.startAfter(after);
    const docs = (await tx.get(query.limit(pageSize + 1))).docs;
    const page = docs.slice(0, pageSize);
    const profiles = await mutualContacts(tx, db, peer, uid, page, publicFields);
    const visible = await Promise.all(profiles.map(doc => mayAccess(tx, db, doc.id, uid, "avatarPrivacy")));
    return {
      items: profiles.map((doc, i) => ({...identity(doc), ...(!visible[i] && {avatar: ""}), status: "accepted"})),
      next: docs.length > pageSize ? {uid: page[page.length - 1].id} : null,
    };
  }, {readOnly: true});
}

async function suggestions(uid: string) {
  const seeds = await friends(uid).where("status", "==", "accepted")
    .orderBy("since", "desc").limit(4).get();
  if (!seeds.docs.length) return [];
  const profiles = await db.getAll(...seeds.docs.map(seed => users.doc(seed.id)), {fieldMask: publicFields});
  const allowed = await db.runTransaction(tx => Promise.all(profiles.map(seed => mayAccess(tx, db, seed.id, uid, "friendsPrivacy"))));
  const visible = profiles.filter((profile, index) => member(profile) && allowed[index]);
  const pages = await Promise.all(visible.map((seed) => friends(seed.id)
    .where("status", "==", "accepted").orderBy("since", "desc").limit(6).get()));
  const scores = new Map<string, {name: string; score: number}>();
  pages.forEach((page, index) => {
    for (const doc of page.docs) {
      if (doc.id === uid || !validUid(doc.id)) continue;
      const previous = scores.get(doc.id);
      scores.set(doc.id, {name: identity(visible[index]).nickname, score: (previous?.score ?? 0) + 1});
    }
  });
  return [...scores].sort((a, b) => b[1].score - a[1].score).slice(0, 8);
}

const publicFields = ["displayName", "nickname", "username", "avatar", "avatarUrl", "photoURL", "anonymous", "provider", "standing"];

export const friendshipDiscover = onCall(guarded, async (request) => {
  const {uid, data} = session(request);
  const cursor = asMap(data.after);
  const after = data.after == null ? "" : peerUid(cursor.uid, "");
  if (data.mode === "mutual") return mutual(uid, peerUid(data.peer, uid), after);
  const recommend = data.mode === "suggest";
  const raw = asString(data.query).trim();
  if (!recommend && (data.mode !== "search" || !raw || raw.length > 129)) {
    throw new HttpsError("invalid-argument", "invalid_friend_search");
  }
  const handle = recommend ? "" : raw.replace(/^@/, "");
  const prefix = handle.toLowerCase();
  const candidates = new Map<string, DocumentSnapshot>();
  const knownBy = new Map<string, string>();
  if (!after) {
    if (recommend) {
      const ranked = await suggestions(uid);
      if (ranked.length) {
        const docs = await db.getAll(...ranked.map(([id]) => users.doc(id)), {fieldMask: publicFields});
        for (const [i, doc] of docs.entries()) {
          candidates.set(doc.id, doc);
          knownBy.set(doc.id, ranked[i][1].name);
        }
      }
    } else {
      // Firebase UIDs are case sensitive. Legacy profiles may still have a
      // mixed-case username, whereas reservations use normalized keys.
      const exact = new Set<string>();
      if (validUid(raw)) exact.add(raw);
      if (validUid(prefix) && /^[a-z0-9._]{3,20}$/.test(prefix)) {
        const reservation = await db.collection("usernames").doc(prefix).get();
        const reserved = reservation.get("uid");
        if (validUid(reserved)) exact.add(reserved);
      }
      if (exact.size) {
        const docs = await db.getAll(...[...exact].map((id) => users.doc(id)), {fieldMask: publicFields});
        for (const doc of docs) {
          if (doc.id === raw || asString(doc.get("username")).toLowerCase() === prefix) candidates.set(doc.id, doc);
        }
      }
      if (handle !== prefix && handle.length <= 20) {
        const legacy = await users.where("username", "==", handle).select(...publicFields).limit(1).get();
        for (const doc of legacy.docs) candidates.set(doc.id, doc);
      }
    }
  }
  let next = null;
  if (recommend || (prefix.length > 0 && prefix.length <= 20)) {
    let query: Query = users.orderBy("username").orderBy(FieldPath.documentId()).select(...publicFields);
    if (recommend) query = query.where("username", ">", "");
    else query = query.where("username", ">=", prefix).where("username", "<=", `${prefix}\uf8ff`);
    if (after) query = query.startAfter(asString(cursor.username), after);
    const docs = (await query.limit(pageSize + 1).get()).docs;
    for (const doc of docs.slice(0, pageSize)) candidates.set(doc.id, doc);
    if (docs.length > pageSize) {
      const last = docs[pageSize - 1];
      next = {uid: last.id, username: last.get("username") as string};
    }
  }
  const matches = [...candidates.values()].filter((doc) => doc.id !== uid && validUid(doc.id) && member(doc));
  if (!matches.length) return {items: [], next};
  const edges = await db.getAll(...matches.flatMap(({id}) =>
    [friends(uid).doc(id), block(uid, id), block(id, uid)]), {fieldMask: ["status"]});
  const allowed = await db.runTransaction(tx => Promise.all(matches.map(doc => accessPolicy(tx, db, doc.id, uid))));
  const items = matches.flatMap((doc, i) => {
    const status = asString(edges[i * 3].get("status"));
    const permits = allowed[i];
    if ((recommend && (status || !permits("friendPrivacy"))) || edges[i * 3 + 1].exists || edges[i * 3 + 2].exists) return [];
    return [{...identity(doc), ...(!permits("avatarPrivacy") && {avatar: ""}), status,
      knownBy: permits("friendsPrivacy") ? knownBy.get(doc.id) ?? "" : ""}];
  });
  return {items, next};
});
