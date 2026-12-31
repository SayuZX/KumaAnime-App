import {randomBytes} from "node:crypto";
import {DocumentData, FieldValue, Transaction} from "firebase-admin/firestore";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {db, REGION} from "../core/firebase";
import {sha256} from "../core/hash";
import {linkFor, publishDirectory} from "./directory";
import {enqueueNotification} from "./outbox";
import {isRestricted} from "./posting";
import {mayAccess} from "./privacy";
import {recordProgress} from "../quests/progress";
import {validUrl} from "../requests/policy";
import {asMap, asString, asStringList, DAY_MS, Json} from "../core/values";
import {addActivity, assertAllowed, canChat, grants, guardRate, member, memberLimit, permits, rank, requireParticipation, requireSpaceCaller, roomKinds, subscriberCountAfter, text, validId} from "./policy";
import {standingBlocks} from "./standing";
import {boardAddress, createReport, spaceReport} from "./reporting";
import {prepareRoomAction} from "./moderation";

const rooms = db.collection("chats");
const slugs = db.collection("nchat_slugs");
const users = db.collection("users");
const invites = (uid: string) => users.doc(uid).collection("spaceInvites");
const token = () => randomBytes(24).toString("base64url");
const now = () => FieldValue.serverTimestamp();
const creationLimit = 5;
const inviteLifetime = 7 * DAY_MS;

function invalid(code: string): never {
  throw new HttpsError("invalid-argument", code);
}

function color(raw: unknown) {
  if (typeof raw !== "string" || !/^[\da-f]{6}$/i.test(raw)) invalid("invalid_color");
  return raw.toLowerCase();
}

function image(raw: unknown) {
  const value = text(raw, 2048);
  if (value && !validUrl(value)) invalid("invalid_image");
  return value;
}

function settings(data: Json, room: DocumentData = {}): DocumentData {
  const patch: DocumentData = {};
  if (data.name !== undefined || !room.kind) patch.name = text(data.name, 80, true);
  if (data.description !== undefined) patch.description = text(data.description, 500);
  if (data.welcome !== undefined) patch.welcome = text(data.welcome, 500);
  if (data.rules !== undefined) patch.rules = text(data.rules, 2000);
  if (data.theme !== undefined) patch.theme = data.theme === "" ? "" : color(data.theme);
  if (data.avatar !== undefined) {
    patch.avatar = image(data.avatar);
    if (room.avatarUrl !== undefined) patch.avatarUrl = FieldValue.delete();
  }
  if (data.banner !== undefined) {
    patch.banner = image(data.banner);
    if (room.bannerUrl !== undefined) patch.bannerUrl = FieldValue.delete();
  }
  if (data.verification !== undefined) {
    if (typeof data.verification !== "boolean") invalid("invalid_verification");
    patch.verification = data.verification;
  }
  if (data.interests !== undefined) {
    if (!Array.isArray(data.interests) || data.interests.length > 10) invalid("invalid_interests");
    patch.interests = [...new Set(data.interests.map((value) => text(value, 32, true).toLowerCase()))];
  }
  const visibility = data.visibility ?? room.visibility ?? "private";
  if (!["private", "public", "invite"].includes(visibility)) invalid("invalid_visibility");
  const slug = visibility === "public" ? text(data.publicSlug ?? room.publicSlug ?? "", 32).toLowerCase() : "";
  if (visibility === "public" && (!room.kind || room.publicSlug !== slug || room.visibility !== visibility)) {
    if (!/^[a-z0-9][a-z0-9_-]{0,30}[a-z0-9]$/.test(slug) || /official|kuma+a?nime|^(admin|staff|nchat|moderator|support|private|join|folder|clan)/.test(slug)) {
      invalid("invalid_slug");
    }
  }
  if (room.visibility !== visibility || (!room.privateToken && !room.privateTokenHash)) {
    patch.privateToken = token();
    patch.inviteVersion = (room.inviteVersion ?? 0) + 1;
  }
  return {...patch, visibility, publicSlug: slug};
}

async function reserve(tx: Transaction, id: string, room: DocumentData, slug: string, ownerId: string, uid: string) {
  const old = asString(room.publicSlug);
  if (old === slug && ownerId === room.ownerId) return guardRate(tx, uid, "settings", 20, 60000);
  const previous = old && old !== slug ? await tx.get(slugs.doc(validId(old))) : null;
  const claim = slug ? await tx.get(slugs.doc(validId(slug))) : null;
  if (claim?.exists && claim.get("communityId") !== id) throw new HttpsError("already-exists", "slug_taken");
  await guardRate(tx, uid, "settings", 20, 60000);
  if (previous?.get("communityId") === id) tx.delete(previous.ref);
  if (claim) tx.set(claim.ref, {ownerId, communityId: id, kind: room.kind, createdAt: claim.get("createdAt") ?? now()});
}

async function create(uid: string, data: Json) {
  const kind = asString(data.kind);
  if (!roomKinds.includes(kind)) invalid("invalid_kind");
  const ref = rooms.doc();
  const fields = settings(data);
  const room = {
    ...fields, kind, ownerId: uid, participants: [uid], subscriberCount: 1,
    roleNames: {[uid]: "Owner"}, unread: {[uid]: 0}, lastMessage: "", lastSenderId: "",
  };
  await db.runTransaction(async (tx) => {
    const user = await requireParticipation(tx, uid, "createSpaces");
    assertAllowed(!standingBlocks(user, "community"));
    if (fields.avatar || fields.banner) assertAllowed(!standingBlocks(user, "media"));
    const slug = fields.publicSlug ? await tx.get(slugs.doc(fields.publicSlug)) : null;
    if (slug?.exists) throw new HttpsError("already-exists", "slug_taken");
    await guardRate(tx, uid, "create", creationLimit, 60000);
    if (slug) tx.create(slug.ref, {ownerId: uid, communityId: ref.id, kind, createdAt: now()});
    const {privateToken, ...info} = room as DocumentData;
    const stored: DocumentData = {...info, privateTokenHash: sha256(privateToken),
      spaceVersion: 1, createdAt: now(), lastMessageAt: now()};
    tx.create(ref, stored);
    tx.create(linkFor(ref), {token: privateToken});
    if (stored.visibility === "public") publishDirectory(tx, ref, stored);
    addActivity(tx, ref.id, uid, "create");
  });
  return {id: ref.id, ...room};
}

async function discussion(uid: string, data: Json) {
  const item = asMap(data.topic);
  const kind = asString(item.kind);
  const source = text(item.source ?? "", 128).toLowerCase();
  const refId = text(item.refId, 1024, true);
  if (!["film", "anime"].includes(kind) || (kind === "anime" && !/^[1-9]\d*$/.test(refId))) invalid("invalid_topic");
  const title = text(item.title, 500, true);
  const id = `discussion_${sha256(JSON.stringify([kind, source, refId]))}`;
  if (id !== data.id) invalid("wrong_topic");
  const ref = rooms.doc(id);
  return db.runTransaction(async (tx) => {
    const user = await requireParticipation(tx, uid, "spaces");
    assertAllowed(!standingBlocks(user, "community"));
    if (item.poster) assertAllowed(!standingBlocks(user, "media"));
    const existing = (await tx.get(ref)).data();
    if (existing) {
      assertAllowed(existing.kind === "group" && !existing.ownerId && !existing.clanId && existing.visibility === "public" && !existing.deletedAt);
      if (!member(existing, uid)) await join(tx, uid, id, existing, {});
    } else {
      assertAllowed(!standingBlocks(user, "createSpaces"));
      const topic = {kind, source, refId, title, subtitle: text(item.subtitle ?? "", 2000), poster: text(item.poster ?? "", 4096), series: item.series === true};
      const room = {kind: "group", visibility: "public", participants: [uid], subscriberCount: 1, name: title,
        avatar: topic.poster, description: topic.subtitle, topic, spaceVersion: 1, createdAt: now(), lastMessageAt: now()};
      await guardRate(tx, uid, "discuss", 15, 60000);
      tx.create(ref, room);
      publishDirectory(tx, ref, room);
      addActivity(tx, id, uid, "create");
    }
    return {id};
  });
}

function validInvitation(invite: DocumentData | undefined, room: DocumentData, code: unknown) {
  return !!invite && !!code && invite.token === code && invite.expiresAt > Date.now() &&
    invite.version === (room.inviteVersion ?? 0) && permits(room, invite.inviter, "invite");
}

async function preview(uid: string, data: Json) {
  const key = text(data.key, 128, true);
  if (key.length < 2) invalid("invalid_invite");
  if (!/^[a-zA-Z0-9_-]+$/.test(key)) invalid("invalid_invite");
  await db.runTransaction(async (tx) => {
    await requireParticipation(tx, uid, "community");
    await guardRate(tx, uid, "preview", 45, 60000);
  });
  const privateLink = data.private === true;
  let invite: FirebaseFirestore.QueryDocumentSnapshot | undefined;
  let roomDoc: FirebaseFirestore.DocumentSnapshot | undefined;
  if (privateLink && key.length === 34 && key.startsWith("t_")) {
    invite = (await invites(uid).where("token", "==", key).limit(1).get()).docs[0];
    if (invite) roomDoc = await rooms.doc(invite.id).get();
  } else {
    const lookup = privateLink ? rooms.where("privateTokenHash", "==", sha256(key)) :
      rooms.where("publicSlug", "==", key.toLowerCase()).where("visibility", "==", "public");
    let found = await lookup.limit(2).get();
    if (privateLink && found.empty) found = await rooms.where("privateToken", "==", key).limit(2).get();
    if (found.size === 1) roomDoc = found.docs[0];
  }
  const room = roomDoc?.data();
  if (!roomDoc || !room || room.deletedAt || room.clanId || !roomKinds.includes(room.kind) ||
      (invite && !validInvitation(invite.data(), room, key)) || (await roomDoc.ref.collection("bans").doc(uid).get()).exists) {
    throw new HttpsError("not-found", "invalid_invite");
  }
  return {
    id: roomDoc.id, kind: room.kind, name: room.name ?? room.title ?? "", avatar: room.avatar ?? room.avatarUrl ?? "",
    banner: room.banner ?? room.bannerUrl ?? "", description: room.description ?? "", welcome: room.welcome ?? "", rules: room.rules ?? "",
    theme: room.theme ?? "", verification: room.verification === true, visibility: room.visibility ?? "private",
    publicSlug: room.publicSlug ?? "", subscriberCount: room.subscriberCount ?? room.participants.length,
    participants: member(room, uid) ? [uid] : [], inviteToken: privateLink ? key : "",
  };
}

async function inviteMember(tx: Transaction, uid: string, id: string, room: DocumentData, target: string, add: boolean) {
  assertAllowed(permits(room, uid, "invite"));
  if (add) assertAllowed(rank(room, uid) >= 3 && room.kind === "group" && !room.rules && !room.verification);
  const handle = target.startsWith("@") ? target.slice(1).toLowerCase() : "";
  if (handle && !/^[a-z0-9_.]{3,20}$/.test(handle)) invalid("invalid_handle");
  let raw = handle ? (await tx.get(db.collection("usernames").doc(validId(handle)))).get("uid") : target;
  if (handle && !raw) {
    const legacy = await tx.get(users.where("username", "==", handle).limit(2));
    if (legacy.size === 1) raw = legacy.docs[0].id;
  }
  if (!raw) throw new HttpsError("not-found", "user_unavailable");
  const peer = validId(raw);
  if (member(room, peer)) throw new HttpsError("already-exists", "already_joined");
  const [profile, left, right, ban] = await tx.getAll(users.doc(peer), users.doc(uid).collection("blocks").doc(peer),
    users.doc(peer).collection("blocks").doc(uid), rooms.doc(id).collection("bans").doc(peer));
  const user = profile.data();
  if (!canChat(user) || standingBlocks(user, "spaces") || standingBlocks(user, "community") ||
      (handle && asString(profile.get("username")).toLowerCase() !== handle) ||
      left.exists || right.exists || ban.exists ||
      !await mayAccess(tx, db, peer, uid, room.kind === "community" ? "communityInvitePrivacy" : "invitePrivacy")) {
    throw new HttpsError("not-found", "user_unavailable");
  }
  if (add) {
    const [mine, theirs] = await tx.getAll(users.doc(uid).collection("friends").doc(peer), users.doc(peer).collection("friends").doc(uid));
    assertAllowed(mine.get("status") === "accepted" && theirs.get("status") === "accepted");
  }
  await guardRate(tx, uid, "invite", 15, 60000);
  if (add) {
    addMember(tx, id, room, peer);
    addActivity(tx, id, uid, "add", peer);
    return {uid: peer};
  }
  const invite = invites(peer).doc(id);
  tx.set(invite, {name: room.name ?? room.title ?? "", avatar: room.avatar ?? room.avatarUrl ?? "", kind: room.kind,
    token: `t_${token()}`, inviter: uid, version: room.inviteVersion ?? 0, createdAt: now(), expiresAt: Date.now() + inviteLifetime});
  enqueueNotification(tx, invite);
  addActivity(tx, id, uid, "invite", peer);
  return {uid: peer};
}

function addMember(tx: Transaction, id: string, room: DocumentData, peer: string) {
  if (room.participants.length >= memberLimit) throw new HttpsError("resource-exhausted", "space_full");
  const ref = rooms.doc(id);
  const subscriberCount = subscriberCountAfter(room, 1);
  tx.update(ref, {participants: FieldValue.arrayUnion(peer), subscriberCount,
    unread: {...room.unread, [peer]: 0}, hiddenFor: FieldValue.arrayRemove(peer)});
  if (room.kind === "community" && room.visibility === "public") recordProgress(tx, peer, "join", Date.now(), {community: ref.id});
  if (room.visibility === "public") publishDirectory(tx, ref, {...room, subscriberCount});
  tx.delete(ref.collection("requests").doc(peer));
  tx.delete(invites(peer).doc(id));
}

async function join(tx: Transaction, uid: string, id: string, room: DocumentData, data: Json) {
  if (member(room, uid)) return {status: "joined"};
  const ref = rooms.doc(id);
  const [ban, invite] = await tx.getAll(ref.collection("bans").doc(uid), invites(uid).doc(id));
  const targeted = validInvitation(invite.data(), room, data.token);
  if (targeted) {
    const actor = validId(invite.get("inviter"));
    const blocks = await tx.getAll(users.doc(actor).collection("blocks").doc(uid), users.doc(uid).collection("blocks").doc(actor));
    assertAllowed(!blocks.some((item) => item.exists));
  }
  const code = text(data.token ?? "", 128);
  const link = !!code && (room.privateTokenHash ? sha256(code) === room.privateTokenHash : code === room.privateToken);
  assertAllowed(!ban.exists && (targeted || link || room.visibility === "public"));
  if (room.rules && (data.accepted !== true || data.rules !== room.rules)) {
    throw new HttpsError("failed-precondition", "accept_current_rules");
  }
  const approval = room.verification === true || (room.visibility !== "public" && room.visibility !== "invite" && !targeted);
  await guardRate(tx, uid, "join", 20, 60000);
  if (approval) {
    tx.set(ref.collection("requests").doc(uid), {uid, createdAt: now(), rules: room.rules ?? "", visibility: room.visibility ?? "private"});
    tx.delete(invite.ref);
    return {status: "requested"};
  }
  addMember(tx, id, room, uid);
  addActivity(tx, id, uid, "join", uid);
  return {status: "joined"};
}

async function review(tx: Transaction, uid: string, id: string, room: DocumentData, data: Json) {
  assertAllowed(permits(room, uid, "moderate"));
  const target = validId(data.target);
  const ref = rooms.doc(id);
  const [pending, profile, ban] = await tx.getAll(ref.collection("requests").doc(target), users.doc(target), ref.collection("bans").doc(target));
  if (!pending.exists || typeof data.accept !== "boolean") invalid("invalid_request");
  if (data.accept && (pending.get("rules") !== (room.rules ?? "") || pending.get("visibility") !== (room.visibility ?? "private"))) {
    throw new HttpsError("failed-precondition", "request_outdated");
  }
  await guardRate(tx, uid, "manage", 60, 60000);
  if (data.accept) {
    const user = profile.data();
    assertAllowed(canChat(user) && !standingBlocks(user, "spaces") && !standingBlocks(user, "community") &&
      !ban.exists && !member(room, target));
    addMember(tx, id, room, target);
  } else tx.delete(pending.ref);
  addActivity(tx, id, uid, data.accept ? "approve" : "reject", target);
  return {ok: true};
}

function customRole(room: DocumentData, data: Json) {
  const roles = {...asMap(room.customRoles)};
  const roleId = data.roleId ? validId(data.roleId) : rooms.doc().id;
  if (data.roleId && !Object.hasOwn(roles, roleId)) invalid("unknown_role");
  if (data.remove === true) {
    delete roles[roleId];
    const members = Object.fromEntries(Object.entries(asMap(room.memberRoles)).filter(([, role]) => role !== roleId));
    return {customRoles: roles, memberRoles: members};
  }
  if (!data.roleId && Object.keys(roles).length >= 32) throw new HttpsError("resource-exhausted", "role_limit");
  if (!Array.isArray(data.permissions) || data.permissions.length > grants.length ||
      !data.permissions.every((grant) => grants.includes(grant))) invalid("invalid_permissions");
  roles[roleId] = {name: text(data.name, 24, true), badge: text(data.badge ?? "", 12), color: color(data.color),
    permissions: [...new Set(data.permissions)]};
  return {customRoles: roles};
}

export function removeMember(room: DocumentData, target: string) {
  const patch: DocumentData = {participants: FieldValue.arrayRemove(target), subscriberCount: subscriberCountAfter(room, -1),
    admins: FieldValue.arrayRemove(target), moderators: FieldValue.arrayRemove(target), mutedMembers: FieldValue.arrayRemove(target),
    hiddenFor: FieldValue.arrayRemove(target)};
  for (const key of ["memberRoles", "roleNames", "typing", "recording", "restrictedUntil", "unread", "lastDelivered", "lastRead", "readThrough"]) {
    if (!Object.hasOwn(asMap(room[key]), target)) continue;
    patch[key] = {...room[key]};
    delete patch[key][target];
  }
  return patch;
}

async function manage(tx: Transaction, uid: string, action: string, id: string, room: DocumentData, data: Json) {
  const ref = rooms.doc(id);
  const caller = rank(room, uid);
  const patch: DocumentData = {};
  const hasTarget = ["transfer", "assign", "role", "tag", "kick", "ban", "unban", "mute", "unmute"].includes(action);
  const target = action === "leave" ? uid : hasTarget ? validId(data.target) : "";
  const other = rank(room, target);
  let detail = "";
  if (action === "update" || action === "transfer" || action === "delete") {
    assertAllowed(action === "update" ? caller >= 3 : caller === 4);
    if (action === "update") Object.assign(patch, settings(data, room));
    if (action === "transfer") {
      assertAllowed(other > 0 && other < 4);
      const restricted = {...asMap(room.restrictedUntil)};
      delete restricted[target];
      patch.restrictedUntil = restricted;
      Object.assign(patch, {ownerId: target, admins: [...asStringList(room.admins).filter((who) => who !== uid && who !== target), uid],
        moderators: FieldValue.arrayRemove(uid, target), mutedMembers: FieldValue.arrayRemove(target),
        roleNames: {...room.roleNames, [uid]: "Admin", [target]: "Owner"}});
    }
    // Keep the document id occupied: a later room must never inherit its messages.
    if (action === "delete") Object.assign(patch, {deletedAt: now(), participants: [], visibility: "private", publicSlug: "", privateToken: ""});
    await reserve(tx, id, room, patch.publicSlug ?? asString(room.publicSlug), patch.ownerId ?? room.ownerId, uid);
  } else {
    await guardRate(tx, uid, "manage", 60, 60000);
    switch (action) {
      case "posting": {
        assertAllowed(caller >= 3);
        if (data.postingPolicy !== undefined) {
          if (!["members", "moderators", "admins"].includes(asString(data.postingPolicy))) invalid("invalid_posting_policy");
          patch.postingPolicy = data.postingPolicy;
        }
        if (data.slowModeSeconds !== undefined) {
          if (typeof data.slowModeSeconds !== "number" || ![0, 5, 10, 30, 60, 300, 900, 3600].includes(data.slowModeSeconds)) invalid("invalid_duration");
          patch.slowModeSeconds = data.slowModeSeconds;
        }
        if (!Object.keys(patch).length) invalid("missing_policy");
        break;
      }
      case "rotate":
        assertAllowed(caller >= 3);
        patch.privateToken = token();
        patch.inviteVersion = FieldValue.increment(1);
        break;
      case "customRole":
        assertAllowed(caller === 4);
        Object.assign(patch, customRole(room, data));
        break;
      case "assign": {
        assertAllowed(caller === 4 && other > 0 && other < 4);
        const roles = {...asMap(room.memberRoles)};
        if (data.roleId === "") delete roles[target];
        else {
          const roleId = validId(data.roleId);
          if (!Object.hasOwn(asMap(room.customRoles), roleId)) invalid("unknown_role");
          roles[target] = roleId;
        }
        patch.memberRoles = roles;
        break;
      }
      case "role": {
        assertAllowed(caller === 4 && other > 0 && other < 4);
        const role = asString(data.role);
        if (!["member", "admin", "moderator"].includes(role)) invalid("invalid_role");
        patch.admins = role === "admin" ? FieldValue.arrayUnion(target) : FieldValue.arrayRemove(target);
        patch.moderators = role === "moderator" ? FieldValue.arrayUnion(target) : FieldValue.arrayRemove(target);
        patch.roleNames = {...room.roleNames};
        if (role === "member") delete patch.roleNames[target];
        else patch.roleNames[target] = role === "admin" ? "Admin" : "Moderator";
        detail = role;
        break;
      }
      case "tag": {
        assertAllowed(caller >= 3 && other > 0 && other < caller);
        const tag = text(data.tag, 24);
        patch.roleNames = {...room.roleNames};
        if (tag) patch.roleNames[target] = tag;
        else delete patch.roleNames[target];
        break;
      }
      case "leave":
      case "kick":
      case "ban":
        assertAllowed(action === "leave" ? caller !== 4 : caller >= 2 && other > 0 && caller > other);
        Object.assign(patch, removeMember(room, target));
        if (action === "ban") tx.set(ref.collection("bans").doc(target), {uid: target, createdAt: now(), actor: uid});
        tx.delete(invites(target).doc(id));
        break;
      case "unban":
        assertAllowed(caller >= 2 && target && !other);
        tx.delete(ref.collection("bans").doc(target));
        break;
      case "mute":
      case "unmute": {
        assertAllowed(caller >= 2 && other > 0 && caller > other);
        const restricted = {...asMap(room.restrictedUntil)};
        delete restricted[target];
        const seconds = data.seconds ?? 0;
        if (typeof seconds !== "number" || ![0, 600, 3600, 86400, 604800].includes(seconds)) invalid("invalid_duration");
        if (action === "mute" && seconds) {
          restricted[target] = Date.now() + seconds * 1000;
          detail = String(seconds);
        }
        patch.restrictedUntil = restricted;
        patch.mutedMembers = action === "mute" && !seconds ? FieldValue.arrayUnion(target) : FieldValue.arrayRemove(target);
        break;
      }
      default: invalid("invalid_action");
    }
  }
  const rotated = patch.privateToken;
  if (rotated !== undefined) {
    if (rotated) tx.set(linkFor(ref), {token: rotated});
    else tx.delete(linkFor(ref));
    patch.privateTokenHash = rotated ? sha256(rotated) : FieldValue.delete();
    patch.privateToken = FieldValue.delete();
  }
  if (Object.keys(patch).length) tx.update(ref, patch);
  if ((room.visibility === "public" || patch.visibility === "public") && (patch.visibility || patch.subscriberCount !== undefined)) {
    publishDirectory(tx, ref, {...room, ...patch});
  }
  addActivity(tx, id, uid, action, target, detail);
  return action === "rotate" ? {token: rotated} : {ok: true};
}

async function report(tx: Transaction, uid: string, id: string, data: Json) {
  const reason = text(data.reason, 500, true);
  const clan = data.action === "reportClan";
  const msgId = data.msgId ? validId(data.msgId) : "";
  const target = msgId.startsWith("user_") ? validId(msgId.slice(5)) : data.target ? validId(data.target) : "";
  const board = data.postId ? {postId: validId(data.postId), commentId: data.commentId ? validId(data.commentId) : ""} :
    !clan && !msgId ? boardAddress(reason) : null;
  if ((board && (msgId || clan)) || (data.commentId && !data.postId) || (clan && (msgId || target))) invalid("invalid_report");
  const reporter = (await tx.get(users.doc(uid))).data();
  assertAllowed(canChat(reporter) && !reporter?.deletedAt);
  const item = await spaceReport(tx, db, uid, id, {clan, msgId, target, ...board}, Date.now());
  assertAllowed(item && (!data.target || item.target === data.target));
  if (item.target) validId(item.target);
  await guardRate(tx, uid, "report", 8, 60000);
  createReport(tx, db, uid, reason, clan ? {...item, details: text(data.details ?? "", 1000)} : item);
  return {ok: true};
}

export const nchatSpace = onCall({region: REGION, enforceAppCheck: true, maxInstances: 20}, async (request): Promise<DocumentData> => {
  const {uid, data} = await requireSpaceCaller(request);
  const action = asString(data.action);
  if (action === "create") return create(uid, data);
  if (action === "preview") return preview(uid, data);
  if (action === "discussion") return discussion(uid, data);
  const id = validId(data.id);
  if (action === "decline") {
    await invites(uid).doc(id).delete();
    return {ok: true};
  }
  return db.runTransaction(async (tx) => {
    if (action === "report" || action === "reportClan") return report(tx, uid, id, data);
    const user = await requireParticipation(tx, uid, action === "leave" ? "nchat" : "spaces");
    const room = (await tx.get(rooms.doc(id))).data();
    assertAllowed(room && !room.deletedAt && !room.clanId);
    if (action !== "leave" && roomKinds.includes(room.kind)) assertAllowed(!standingBlocks(user, "community"));
    if (action === "update" && (data.avatar || data.banner)) assertAllowed(!standingBlocks(user, "media"));
    if (action === "disappear") {
      const direct = (room.kind ?? "direct") === "direct";
      assertAllowed(member(room, uid) && !isRestricted(room, uid));
      if (direct) {
        const peer = room.participants.find((who: string) => who !== uid);
        assertAllowed(room.participants.length === 2 && peer && [uid, peer].sort().join("_") === id);
        const blocks = await tx.getAll(users.doc(uid).collection("blocks").doc(peer), users.doc(peer).collection("blocks").doc(uid));
        assertAllowed(!blocks.some((item) => item.exists));
      } else assertAllowed(roomKinds.includes(room.kind) && rank(room, uid) >= 3);
      const seconds = data.seconds;
      if (typeof seconds !== "number" || ![0, 86400, 604800, 2592000].includes(seconds)) invalid("invalid_duration");
      if (data.previous !== (room.disappearSeconds ?? 0)) throw new HttpsError("failed-precondition", "policy_changed");
      await guardRate(tx, uid, "disappear", 10, 60000);
      tx.update(rooms.doc(id), {disappearSeconds: seconds});
      if (!direct) addActivity(tx, id, uid, action, "", String(seconds));
      return {ok: true};
    }
    assertAllowed(roomKinds.includes(room.kind));
    if (action === "join") return join(tx, uid, id, room, data);
    assertAllowed(member(room, uid));
    if (action !== "leave") assertAllowed(!isRestricted(room, uid));
    if (action === "invite" || action === "add") return inviteMember(tx, uid, id, room, text(data.target, 128, true), action === "add");
    if (action === "review") return review(tx, uid, id, room, data);
    const moderation = ["mute", "unmute", "kick", "ban", "unban"].includes(action) ?
      await prepareRoomAction(tx, uid, user, validId(data.target), `room.${action}`, `chats/${id}`,
        data.reason, action === "mute" && typeof data.seconds === "number" ? String(data.seconds / 60) : "") : undefined;
    const result = await manage(tx, uid, action, id, room, data);
    moderation?.();
    return result;
  });
});
