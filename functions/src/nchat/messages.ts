import {DocumentData, DocumentReference, FieldValue, Timestamp, Transaction} from "firebase-admin/firestore";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {db, REGION} from "../core/firebase";
import {sha256} from "../core/hash";
import {asMap, asMillis, asNonNegInt, asString, asStringList, DAY_MS, Json} from "../core/values";
import {calculateLevel} from "../watch/watchLogic";
import {integer} from "../world/worldLogic";
import {greetingMetadata, registeredStickers} from "./greetings";
import {prepareBadgeActivity, prepareReaction} from "../quests/badgeActivity";
import {contribute, guildFor} from "./guild";
import {publishDirectory} from "./directory";
import {enqueueNotification} from "./outbox";
import {checkPosting, isRestricted, recordPosting} from "./posting";
import {accessPolicy, mayAccess} from "./privacy";
import {recordProgress} from "../quests/progress";
import {activityXp} from "../quests/xp";
import {addActivity, assertAllowed, canChat, checkMessageText, guardRate, member, permits, requireParticipation, requireSpaceCaller, roomKinds, text, validId} from "./policy";
import {attachmentBlocked, standingBlocks} from "./standing";
import {prepareRoomAction, staffRank} from "./moderation";

const types = ["text", "image", "video", "gif", "file", "audio", "sticker"];
const messagesPerDayWithXp = 50;
const bunnyStickers = new Set(registeredStickers.filter(item => item.packId === "bunny").map(item => item.stickerId));
const stamp = FieldValue.serverTimestamp;

function invalid(): never {
  throw new HttpsError("invalid-argument", "invalid_message");
}

function body(value: unknown, required = false) {
  const result = text(value, 20000, required);
  if (!checkMessageText(result)) throw new HttpsError("failed-precondition", "spam_filtered");
  return result;
}

const stickerFormats = ["webp", "png", "jpg", "gif", "lottie", "tgs", "webm"];
const telegramId = /^tg:[\w-]{1,512}$/;

function stickerFields(raw: Json, url: string, payload: DocumentData) {
  const telegram = telegramId.test(url);
  if (raw.stickerId === undefined) {
    if (telegram) payload.stickerId = url;
    return;
  }
  const id = asString(raw.stickerId);
  if (telegram ? id !== url && !/^[\w-]{1,256}$/.test(id) : !/^[\w.-]{1,256}$/.test(id) || id.startsWith("nchat.")) invalid();
  // Older Telegram packs have a durable file ID but no descriptor.
  payload.stickerId = id;
  if (telegram && raw.packId === undefined && id === url) return;
  const packId = asString(raw.packId);
  const format = asString(raw.format);
  if (!(telegram ? /^[\w-]{1,64}$/ : /^[\w.-]{1,128}$/).test(packId) ||
      (!telegram && ["bunny", "greeting", ".", ".."].includes(packId)) ||
      !stickerFormats.includes(format) || !integer(raw.assetVersion, 1, 2147483647) || typeof raw.animated !== "boolean" ||
      !integer(raw.width, 1, 4096) || !integer(raw.height, 1, 4096)) invalid();
  Object.assign(payload, {packId, format, assetVersion: raw.assetVersion, animated: raw.animated});
  if (raw.thumbnail !== undefined) {
    const thumb = asString(raw.thumbnail);
    if (telegram ? !telegramId.test(thumb) : thumb.length > 4096 || !URL.canParse(thumb) ||
        !URL.canParse(url) || new URL(thumb).origin !== new URL(url).origin ||
        new URL(thumb).username || new URL(thumb).password) invalid();
    payload.thumbnail = thumb;
  }
}

function attachment(raw: Json, payload: DocumentData) {
  const sticker = payload.type === "sticker";
  const id = sticker ? asString(raw.stickerId) : "";
  const url = text(raw.mediaUrl ?? (telegramId.test(id) || greetingMetadata(id) ? id : ""), 4096);
  const local = greetingMetadata(url);
  if (local) {
    if ((raw.mediaUrl !== undefined && raw.mediaUrl !== url) || !sticker || payload.text || raw.subtype || raw.albumId || raw.fileName ||
        raw.fileSize !== undefined || raw.duration !== undefined || raw.waveform !== undefined || raw.thumbnail !== undefined) invalid();
    for (const [key, value] of Object.entries(local)) if (raw[key] !== undefined && raw[key] !== value) invalid();
    Object.assign(payload, local, {mediaUrl: url});
    return;
  }
  if (sticker) stickerFields(raw, url, payload);
  if (url) {
    if (!(sticker && telegramId.test(url))) {
      if (!URL.canParse(url)) invalid();
      const parsed = new URL(url);
      if (parsed.protocol !== "https:" || parsed.username || parsed.password) invalid();
    }
    payload.mediaUrl = url;
  } else if (payload.type !== "text") invalid();
  if (raw.fileName) payload.fileName = text(raw.fileName, 512);
  if (raw.albumId) {
    if (!["image", "video"].includes(payload.type)) invalid();
    payload.albumId = validId(raw.albumId);
  }
  for (const key of ["duration", "fileSize", "width", "height"]) {
    if (raw[key] === undefined) continue;
    if (!integer(raw[key], 0, Number.MAX_SAFE_INTEGER)) invalid();
    payload[key] = raw[key];
  }
  if (raw.waveform !== undefined) {
    if (!Array.isArray(raw.waveform) || raw.waveform.length > 1024 || !raw.waveform.every((n) => integer(n, 0, 255))) invalid();
    payload.waveform = raw.waveform;
  }
  const subtype = asString(raw.subtype);
  if (subtype) payload.subtype = subtype;
  switch (subtype) {
    case "": case "voice": case "video":
      if (!url && !payload.text) invalid();
      break;
    case "location": {
      const {lat, lng, name, address, accuracy} = asMap(raw.location);
      if (typeof lat !== "number" || typeof lng !== "number" || !Number.isFinite(lat) || !Number.isFinite(lng) ||
          Math.abs(lat) > 90 || Math.abs(lng) > 180) invalid();
      if (accuracy !== undefined && (typeof accuracy !== "number" || !Number.isFinite(accuracy) || accuracy < 0 || accuracy > 100000)) invalid();
      payload.location = {lat, lng, name: text(name ?? "", 200), address: text(address ?? "", 500),
        ...(accuracy === undefined ? {} : {accuracy})};
      break;
    }
    case "poll": {
      const p = asMap(raw.poll);
      if (!Array.isArray(p.options) || p.options.length < 2 || p.options.length > 10) invalid();
      const options = p.options.map((v) => text(v, 500, true));
      if (p.quiz && !integer(p.correct, 0, options.length - 1)) invalid();
      const anonymous = p.anonymous !== false;
      payload.poll = {question: body(p.question, true), options, anonymous, multiple: !p.quiz && p.multiple === true,
        quiz: p.quiz === true, ...(p.quiz ? {correct: p.correct} : {}), closed: false,
        ...(anonymous ? {counts: options.map(() => 0), voters: 0} : {})};
      break;
    }
    case "checklist": {
      const c = asMap(raw.checklist);
      if (!Array.isArray(c.tasks) || c.tasks.length === 0 || c.tasks.length > 100) invalid();
      const tasks = c.tasks.map((row) => ({id: validId(asMap(row).id), text: text(asMap(row).text, 500, true)}));
      if (new Set(tasks.map((t) => t.id)).size !== tasks.length) invalid();
      payload.checklist = {tasks, title: text(c.title ?? "", 500), othersCanMark: c.othersCanMark !== false};
      break;
    }
    case "share": {
      const s = asMap(raw.share);
      if (!["anime", "film", "article", "episode", "playlist", "song", "profile", "community"].includes(asString(s.kind))) invalid();
      if (s.kind === "playlist" || s.kind === "song") {
        const url = asString(s.refId);
        if (!URL.canParse(url)) invalid();
        const parsed = new URL(url);
        if (parsed.protocol !== "https:" || parsed.username || parsed.password) invalid();
      }
      payload.share = {kind: s.kind, refId: text(s.refId, 2048, true), title: text(s.title, 500, true), subtitle: text(s.subtitle ?? "", 2000),
        poster: text(s.poster ?? "", 4096), source: text(s.source ?? "", 128), series: s.series === true};
      const {source, refId, poster} = payload.share;
      if (source === "novaContent" || source === "novaParty") {
        if (!["anime", "film", "article"].includes(asString(s.kind))) invalid();
        if (source === "novaParty") {
          if (s.kind === "article" || !/^[A-Za-z0-9_-]{1,128}\.[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/.test(refId)) invalid();
          payload.noForward = true;
        } else if (refId.length > 512 || !/^[a-z0-9_-]{1,48}:(?!\/\/)[^\\\s\x00-\x1f]+$/u.test(refId)) invalid();
        if (poster) {
          if (!URL.canParse(poster)) invalid();
          const image = new URL(poster);
          if (image.protocol !== "https:" || image.port || image.username || image.password) invalid();
        }
      }
      break;
    }
    case "event":
      if (!["callIncoming", "callOutgoing", "callMissed"].includes(asString(raw.eventKind))) invalid();
      payload.eventKind = raw.eventKind;
      payload.callType = raw.callType === "video" ? "video" : "voice";
      payload.callStatus = text(raw.callStatus ?? "", 32);
      payload.callId = text(raw.callId ?? "", 128);
      break;
    default: invalid();
  }
}

function hasProvenance(raw: Json) {
  return raw.hideSender === true || raw.forwardedFrom || raw.forwardedFromName || raw.forwardedMessageType || raw.forwardCaption;
}

function message(raw: Json) {
  const type = asString(raw.type);
  if (hasProvenance(raw) || !types.includes(type) || Buffer.byteLength(JSON.stringify(raw)) > 120000) invalid();
  const payload: DocumentData = {type, text: body(raw.text ?? ""), createdAt: stamp(), reactions: {}};
  attachment(raw, payload);
  if (raw.replyToId) {
    payload.replyToId = validId(raw.replyToId);
    if (raw.replyPreview) payload.replyPreview = text(raw.replyPreview, 2000);
    if (raw.replySenderName) payload.replySenderName = text(raw.replySenderName, 80);
  }
  return payload;
}

function assertReadable(row: DocumentData | undefined, room: DocumentData, uid: string): asserts row is DocumentData {
  const cleared = asMillis(room.clearedAt?.[uid]);
  assertAllowed(row && !row.deleted && !row.hiddenFor?.includes(uid) &&
    (!cleared || (asMillis(row.createdAt) ?? 0) > cleared) && (!row.expiresAt || (asMillis(row.expiresAt) ?? 0) > Date.now()));
}

function temporaryMedia(value: unknown): boolean {
  if (typeof value !== "string" || !value.includes("?") || !URL.canParse(value)) return false;
  const keys = new Set(Array.from(new URL(value).searchParams.keys(), (key) => key.toLowerCase()));
  return keys.has("x-amz-signature") || keys.has("x-goog-signature") || keys.has("x-amz-expires") || keys.has("x-goog-expires") ||
    (keys.has("signature") && (keys.has("expires") || keys.has("policy"))) || (keys.has("sig") && keys.has("se"));
}

function assertShareable(room: DocumentData | undefined, row: DocumentData | undefined, uid: string, leaving: boolean,
  reupload = false): asserts row is DocumentData {
  assertAllowed(room && !room.deletedAt && ((room.kind ?? "direct") === "direct" || roomKinds.includes(room.kind)) &&
    room.allowForwarding !== false && !room.protectedContent && !room.noForward);
  assertReadable(row, room, uid);
  assertAllowed(!temporaryMedia(row.mediaUrl) && !temporaryMedia(row.share?.poster) && !temporaryMedia(row.share?.refId));
  // Room-bound encrypted locators cannot be forwarded verbatim. Only the
  // authenticated gateway can attach a freshly sealed copy for this target.
  const encrypted = /^https:\/\/media\.nchat\.invalid\/v1\/[a-f0-9]{32}$/.test(asString(row.mediaUrl));
  assertAllowed(reupload ? encrypted && row.canReshare === true : !encrypted && !row.noForward);
  assertAllowed(!row.expiresAt && !row.private && !row.restricted && !row.viewOnce &&
    row.allowForwarding !== false && !row.protectedContent && row.subtype !== "event" && !row.eventKind);
  if (leaving && row.senderId !== uid && (room.kind ?? "direct") !== "direct") {
    assertAllowed(room.visibility === "public" && !room.clanId);
  }
}

async function resolveShare(tx: Transaction, share: DocumentData, uid: string) {
  if (share.kind === "profile") {
    const peer = validId(share.refId);
    const profile = (await tx.get(db.collection("users").doc(peer))).data();
    assertAllowed(profile && profile.anonymous !== true && profile.provider !== "anonymous");
    const avatar = asString(profile.photoURL) || asString(profile.avatarUrl) || asString(profile.avatar);
    share.title = asString(profile.displayName) || asString(profile.nickname) || asString(profile.username) || peer;
    share.subtitle = asString(profile.username);
    share.poster = avatar.startsWith("https://") && avatar.length <= 4096 &&
      await mayAccess(tx, db, peer, uid, "avatarPrivacy") ? avatar : "";
    share.source = "";
    return;
  }
  if (share.kind !== "community") return;
  const slug = validId(share.refId).toLowerCase();
  const claim = await tx.get(db.collection("nchat_slugs").doc(slug));
  assertAllowed(claim.exists);
  const target = (await tx.get(db.collection("chats").doc(validId(claim.get("communityId"))))).data();
  assertAllowed(target && !target.deletedAt && !target.clanId && target.visibility === "public" && target.publicSlug === slug);
  share.title = asString(target.name) || asString(target.title) || slug;
  share.subtitle = asString(target.description);
  share.poster = asString(target.avatar) || asString(target.avatarUrl);
  share.source = "";
}

async function forwardedMessage(tx: Transaction, uid: string, destination: string, input: Json, user: DocumentData, reupload?: Json) {
  const id = validId(input.conversationId);
  const messageId = validId(input.messageId);
  const source = db.collection("chats").doc(id);
  const [conversation, snapshot, provenance] = await tx.getAll(source, source.collection("messages").doc(messageId),
    source.collection("forwardOrigins").doc(messageId));
  const room = conversation.data();
  const row = snapshot.data();
  assertAllowed(room && member(room, uid) && !room.hiddenFor?.includes(uid) && !isRestricted(room, uid));
  assertShareable(room, row, uid, id !== destination, !!reupload);
  assertAllowed((!room.kind || room.kind === "direct" || !standingBlocks(user, "community")) && !attachmentBlocked(user, row));
  const sender = validId(row.senderId);
  if (id !== destination && sender !== uid) assertAllowed(await mayAccess(tx, db, sender, uid, "forwardPrivacy"));

  // The public fields in older clients were self-reported. Only server-owned
  // provenance can authorize another hop, including an anonymous forward.
  const previous = provenance.data();
  assertAllowed(previous || !hasProvenance(row));
  const origin = previous ?? {conversationId: id, messageId, senderId: sender};
  const author = validId(origin.senderId);
  let original = row;
  if (previous) {
    const root = db.collection("chats").doc(validId(origin.conversationId));
    const [rootRoom, rootMessage] = await tx.getAll(root, root.collection("messages").doc(validId(origin.messageId)));
    const value = rootMessage.data();
    assertShareable(rootRoom.data(), value, uid, root.id !== destination, !!reupload);
    assertAllowed(value.senderId === author && !hasProvenance(value));
    original = value;
    if (author !== uid && author !== sender && id !== destination && root.id !== destination) {
      assertAllowed(await mayAccess(tx, db, author, uid, "forwardPrivacy"));
    }
  }
  const type = asString(row.type);
  if (!types.includes(type)) invalid();
  const omitCaption = input.hideCaption === true && (type !== "text" || row.subtype === "share");
  const payload: DocumentData = {type, text: omitCaption ? "" : body(row.text ?? ""), createdAt: stamp(), reactions: {}};
  // Never copy replies, votes, reactions, mentions, sender roles or previous
  // commentary. Rebuild each attachment from its allow-listed fields.
  attachment(row, payload);
  if (reupload) {
    assertAllowed(["image", "video", "gif"].includes(type) && reupload.type === type &&
      reupload.fileSize === row.fileSize && reupload.mediaUrl !== row.mediaUrl && !reupload.viewOnce &&
      /^https:\/\/media\.nchat\.invalid\/v1\/[a-f0-9]{32}$/.test(asString(reupload.mediaUrl)));
    payload.mediaUrl = reupload.mediaUrl;
  }
  if (payload.albumId && input.batchId !== undefined) {
    payload.albumId = sha256(JSON.stringify([uid, destination, validId(input.batchId), id, sender, payload.albumId]));
  } else {
    delete payload.albumId;
  }
  assertAllowed(!/(?:n\.chat\/private\/|kumaanime:\/\/(?:join|chat|clan)[^\s"]*(?:token|invite)=)/i.test(JSON.stringify(payload)));
  const caption = text(input.caption ?? "", 1000);
  if (caption) payload.forwardCaption = body(caption);
  if (input.hideSender === true || row.hideSender === true) {
    payload.hideSender = true;
  } else {
    let name = asString(row.forwardedFromName) || asString(original.senderName);
    if (!name) {
      const profile = (await tx.get(db.collection("users").doc(author))).data();
      assertAllowed(profile);
      name = asString(profile.displayName) || asString(profile.nickname) || asString(profile.username);
    }
    payload.forwardedFrom = author;
    payload.forwardedFromName = Array.from(name).slice(0, 80).join("");
    payload.forwardedMessageType = original.type;
  }
  return {payload, origin};
}

async function authorizeText(tx: Transaction, uid: string, room: DocumentData, user: DocumentData, value: string) {
  if (/n\.chat\/private\/|kumaanime:\/\/(?:join|chat|clan)[^\s]*(?:token|invite)=/i.test(value)) {
    assertAllowed(!standingBlocks(user, "spaces") && !standingBlocks(user, "community"));
  }
  if ((room.kind ?? "direct") === "direct") {
    const peer = room.participants.find((who: string) => who !== uid);
    assertAllowed(room.participants.length === 2 && peer);
    const allowed = await accessPolicy(tx, db, validId(peer), uid);
    assertAllowed(allowed("messagePrivacy"));
    if (/kumaanime:\/\/clan\?invite=([a-z0-9]{6,32})\b/i.test(value)) assertAllowed(allowed("clanInvitePrivacy"));
    if (/n\.chat\/private\/|kumaanime:\/\/(?:join|chat)[^\s]*(?:token|invite)=/i.test(value)) assertAllowed(allowed("invitePrivacy"));
  }
  const handles = new Set<string>();
  for (const found of value.matchAll(/(?<![\p{L}\p{N}_./@+\-=])@([a-zA-Z0-9._]+)/gu)) {
    const handle = found[1].replace(/\.+$/, "").toLowerCase();
    if (handle && handle.length <= 64 && !/^__.*__$/.test(handle)) handles.add(handle);
    if (handles.size > 12) throw new HttpsError("failed-precondition", "spam_filtered");
  }
  if (!handles.size) return [];
  const claims = await tx.getAll(...Array.from(handles, (key) => db.collection("usernames").doc(key)));
  const ids = new Set<string>();
  for (const claim of claims) {
    const peer = asString(claim.get("uid"));
    if (peer && peer !== uid && member(room, peer)) ids.add(peer);
  }
  for (const peer of ids) assertAllowed(await mayAccess(tx, db, peer, uid, "mentionPrivacy"));
  return [...ids];
}

export async function send(tx: Transaction, uid: string, ref: DocumentReference, room: DocumentData, data: Json, reupload?: Json) {
  assertAllowed(member(room, uid));
  const operation = validId(data.clientMessageId);
  if (operation.length > 128) invalid();
  const msg = ref.collection("messages").doc(`client_${sha256(`${uid}\0${operation}`)}`);
  const profileRef = db.collection("users").doc(uid);
  const ledgerRef = db.collection("nchat_senders").doc(uid);
  const tombstone = ref.collection("removedMessages").doc(msg.id);
  const [previous, profile, ledger, removed] = await tx.getAll(msg, profileRef, ledgerRef, tombstone);
  if (removed.exists) throw new HttpsError("failed-precondition", "message_removed");
  if (previous.exists) {
    assertAllowed(previous.get("senderId") === uid && previous.get("clientMessageId") === operation);
    return {id: msg.id};
  }
  const user = profile.data();
  assertAllowed(user && canChat(user) && !standingBlocks(user, "messages"));
  const posting = await checkPosting(tx, ref.id, room, uid);
  const direct = (room.kind ?? "direct") === "direct";
  if (!direct) assertAllowed(!standingBlocks(user, "community"));
  if (room.kind === "channel") assertAllowed(permits(room, uid, "announce"));
  if (data.forward !== undefined && data.message !== undefined) invalid();
  const forward = data.forward === undefined ? null : await forwardedMessage(tx, uid, ref.id, asMap(data.forward), user, reupload);
  const payload = forward?.payload ?? message(asMap(data.message));
  // Authorize the reconstructed attachment, never the client-supplied type.
  if (payload.type !== "text" || payload.mediaUrl || payload.share || ["location", "voice", "video"].includes(payload.subtype)) {
    assertAllowed(!standingBlocks(user, "media") && !attachmentBlocked(user, payload));
  }
  if (payload.subtype === "event") assertAllowed(!standingBlocks(user, "calls"));
  if (payload.share?.kind === "community") assertAllowed(!standingBlocks(user, "community"));
  if (payload.share) await resolveShare(tx, payload.share, uid);
  if (payload.share?.source === "novaParty") {
    assertAllowed(!standingBlocks(user, "together"));
    const party = (await tx.get(db.collection("content_parties").doc(uid))).data();
    assertAllowed(party && party.partyId === payload.share.refId && party.roomId === ref.id && party.expiresAt > Date.now());
    if (direct) {
      const peer = room.participants.find((id: string) => id !== uid);
      assertAllowed(peer && await mayAccess(tx, db, peer, uid, "invitePrivacy"));
    }
  }
  if (payload.subtype === "event") assertAllowed(direct);
  if (payload.replyToId) {
    const parent = (await tx.get(ref.collection("messages").doc(payload.replyToId))).data();
    assertReadable(parent, room, uid);
    payload.replySenderId = parent.senderId;
    if (parent.expiresAt) delete payload.replyPreview;
  }
  const lastMentions = await authorizeText(tx, uid, room, user, payload.forwardCaption ? `${payload.forwardCaption}\n${payload.text}` : payload.text);
  const now = Date.now();
  if ([86400, 604800, 2592000].includes(room.disappearSeconds)) {
    payload.expiresAt = Timestamp.fromMillis(now + room.disappearSeconds * 1000);
  }
  const day = Math.floor(now / DAY_MS);
  const daily = ledger.get("day") === day ? asNonNegInt(ledger.get("daily")) : 0;
  const recent: number[] = (ledger.get("recent") ?? []).filter((at: number) => now - at < 5000);
  const fingerprint = sha256(JSON.stringify([ref.id, payload.type, payload.subtype, payload.text, payload.mediaUrl, payload.share?.refId, forward?.origin]));
  const duplicate = ledger.get("last") === fingerprint && now - ledger.get("at") < 10000;
  const copies = duplicate ? asNonNegInt(ledger.get("copies")) + 1 : 1;
  if (recent.length >= 12 || copies > 3) throw new HttpsError("resource-exhausted", "message_rate");
  const earn = daily < messagesPerDayWithXp && !duplicate && payload.subtype !== "event" && !payload.forwardedMessageType && !payload.hideSender;
  const xpAwarded = earn ? await activityXp(tx, db, uid, 1, now) : 0;
  const guild = xpAwarded ? await guildFor(tx, uid, asString(user.clanId)) : null;
  const bunny = !forward && !duplicate && payload.type === "sticker" && bunnyStickers.has(payload.mediaUrl);
  if (earn || bunny) {
    const peer = direct && room.participants.find((id: string) => id !== uid && id !== "orbs-verified-bot");
    const friend = peer && (await tx.getAll(db.doc(`users/${uid}/friends/${peer}`), db.doc(`users/${peer}/friends/${uid}`)))
      .every(link => link.get("status") === "accepted");
    const award = await prepareBadgeActivity(tx, uid, now, {friend: !!friend, bunny,
      community: room.kind === "community" && room.visibility === "public"});
    award();
  }
  recordPosting(tx, posting);
  if (forward) tx.create(ref.collection("forwardOrigins").doc(msg.id), forward.origin);
  tx.set(ledgerRef, {day, daily: daily + Number(earn), recent: [...recent, now], last: fingerprint, at: now, copies});
  if (earn) {
    recordProgress(tx, uid, "message", now, {xp: xpAwarded, community: room.kind === "community" && room.visibility === "public" ? ref.id : ""});
    if (xpAwarded) {
      const xp = asNonNegInt(user.xp) + xpAwarded;
      tx.update(profileRef, {xp, level: calculateLevel(xp)});
      if (guild) contribute(tx, guild, xpAwarded, now);
    }
  }
  if (!direct) {
    payload.senderName = asString(user.displayName) || asString(user.nickname) || asString(user.username) || uid;
    payload.senderRole = asString(asMap(room.roleNames)[uid]) || asString(user.role);
  }
  const unread = {...room.unread};
  for (const peer of room.participants) {
    if (peer !== uid) unread[peer] = asNonNegInt(unread[peer]) + 1;
  }
  const typing = {...room.typing};
  delete typing[uid];
  const preview = payload.forwardCaption || payload.text || asString(payload.fileName) || asString(payload.share?.title) || payload.subtype || typeLabel(payload.type);
  tx.create(msg, {...payload, clientMessageId: operation, senderId: uid});
  if (payload.subtype !== "event") enqueueNotification(tx, msg);
  if (room.visibility === "public" && !direct) publishDirectory(tx, ref, {...room, lastMessageAt: stamp()});
  tx.update(ref, {lastMessageId: msg.id, lastMessage: Array.from(preview as string).slice(0, 500).join(""),
    lastMessageType: payload.type, lastSenderId: uid, lastMessageAt: stamp(), lastMentions,
    lastMessageExpiresAt: payload.expiresAt ?? FieldValue.delete(), lastHiddenFor: FieldValue.delete(), hiddenFor: [], unread, typing});
  return {id: msg.id};
}

function typeLabel(type: string) {
  const labels: Record<string, string> = {audio: "Pesan suara", file: "Berkas", sticker: "Stiker", gif: "GIF", video: "Video", image: "Foto"};
  return labels[type] ?? "";
}

function canPin(room: DocumentData, uid: string, id: string) {
  return (room.kind ?? "direct") === "direct" || (id.startsWith("discussion_") && !room.ownerId) || permits(room, uid, "pin");
}

async function vote(tx: Transaction, uid: string, ref: DocumentReference, row: DocumentData, index: unknown) {
  const poll = row.poll;
  if (!Array.isArray(poll?.options) || !integer(index, 0, poll.options.length - 1) || poll.closed) invalid();
  const receipt = ref.collection("votes").doc(uid);
  const anonymous = Array.isArray(poll.counts);
  const before = asStringList(anonymous ? (await tx.get(receipt)).get("picks") : row.pollVotes?.[uid]);
  const key = String(index);
  const picks = before.includes(key) ? before.filter((v) => v !== key) : poll.multiple ? [...before, key] : [key];
  await guardRate(tx, uid, "vote", 30, 10000);
  if (anonymous) {
    const counts = poll.counts.map((count: number, i: number) => count + Number(picks.includes(String(i))) - Number(before.includes(String(i))));
    tx.update(ref, {"poll.counts": counts, "poll.voters": poll.voters + Math.sign(picks.length) - Math.sign(before.length)});
    if (picks.length) tx.set(receipt, {picks});
    else tx.delete(receipt);
  } else {
    const votes = {...row.pollVotes};
    if (picks.length) votes[uid] = picks;
    else delete votes[uid];
    tx.update(ref, {pollVotes: votes});
  }
}

export async function remove(tx: Transaction, uid: string, room: DocumentData, ref: DocumentReference, ids: unknown,
  local?: {user: DocumentData; reason: unknown}) {
  if (!Array.isArray(ids) || !ids.length || ids.length > 150) invalid();
  const docs = await tx.getAll(...[...new Set(ids.map(validId))].map((id) => ref.collection("messages").doc(id)));
  const unread = {...room.unread};
  const patch: DocumentData = {unread, pinnedMessageIds: FieldValue.arrayRemove(...ids)};
  const decisions = [];
  if (local && staffRank(local.user)) {
    const subjects = new Set<string>();
    for (const doc of docs) {
      const sender = doc.get("senderId");
      if (!doc.exists || sender === uid || subjects.has(sender)) continue;
      assertAllowed(roomKinds.includes(room.kind) && permits(room, uid, "moderate") && !isRestricted(room, uid) &&
        !standingBlocks(local.user, "community"));
      subjects.add(sender);
      decisions.push(await prepareRoomAction(tx, uid, local.user, sender, "deleteEveryone", doc.ref.path, local.reason));
    }
  }
  await guardRate(tx, uid, "delete", 20, 60000);
  for (const record of decisions) record?.();
  for (const doc of docs) {
    const row = doc.data();
    if (!row) continue;
    assertAllowed(row.senderId === uid || (roomKinds.includes(room.kind) && permits(room, uid, "moderate")));
    if (row.senderId !== uid) addActivity(tx, ref.id, uid, "removeMessage", row.senderId);
    const at = asMillis(row.createdAt);
    const latest = room.lastMessageId ? room.lastMessageId === doc.id : room.lastSenderId === row.senderId && at === asMillis(room.lastMessageAt);
    if (latest) Object.assign(patch, {lastMessage: "", lastMessageType: "deleted", lastMessageExpiresAt: FieldValue.delete(), lastMentions: []});
    for (const peer of room.participants) {
      const through = room.readThrough?.[peer] ?? room.lastRead?.[peer];
      if (unread[peer] > 0 && peer !== row.senderId && !row.hiddenFor?.includes(peer) && at && at > (asMillis(through) ?? 0)) unread[peer]--;
    }
    if (row.clientMessageId) tx.set(ref.collection("removedMessages").doc(doc.id), {removedAt: stamp()});
    if (hasProvenance(row)) tx.delete(ref.collection("forwardOrigins").doc(doc.id));
    tx.delete(doc.ref);
  }
  tx.update(ref, patch);
}

export const nchatMessage = onCall({region: REGION, enforceAppCheck: true, maxInstances: 30}, async (request): Promise<DocumentData> => {
  const {uid, data} = await requireSpaceCaller(request);
  const id = validId(data.id);
  const ref = db.collection("chats").doc(id);
  return db.runTransaction(async (tx) => {
    const room = (await tx.get(ref)).data();
    assertAllowed(room && member(room, uid) && (roomKinds.includes(room.kind) || (room.kind ?? "direct") === "direct"));
    if (data.action === "send") return send(tx, uid, ref, room, data);
    const user = await requireParticipation(tx, uid, data.action === "delete" ? "nchat" : "messages");
    if (data.action !== "delete" && roomKinds.includes(room.kind)) assertAllowed(!standingBlocks(user, "community"));
    if (data.action === "reaction") {
      const msg = ref.collection("messages").doc(validId(data.msgId));
      const row = (await tx.get(msg)).data();
      assertReadable(row, room, uid);
      assertAllowed(!isRestricted(room, uid));
      const key = text(data.emoji, 64, true);
      if (["constructor", "prototype", "__proto__"].includes(key)) invalid();
      const reactions = {...row.reactions};
      const adding = !asStringList(reactions[key]).includes(uid);
      for (const [emoji, peers] of Object.entries(reactions)) {
        const others = asStringList(peers).filter((peer) => peer !== uid);
        if (others.length) reactions[emoji] = others;
        else delete reactions[emoji];
      }
      if (adding) reactions[key] = [...asStringList(reactions[key]), uid];
      if (Object.keys(reactions).length > 80) throw new HttpsError("resource-exhausted", "reaction_limit");
      const award = adding ? await prepareReaction(tx, uid, row.senderId, msg.path, Date.now()) : null;
      await guardRate(tx, uid, "react", 40, 10000);
      award?.();
      tx.update(msg, {reactions});
      if (adding && row.senderId !== uid) enqueueNotification(tx, msg, uid);
      return {ok: true};
    }
    if (data.action === "delete") {
      await remove(tx, uid, room, ref, data.ids, {user, reason: data.reason});
      return {ok: true};
    }
    assertAllowed(!isRestricted(room, uid));
    if (data.action === "unpinAll") {
      assertAllowed(canPin(room, uid, id));
      tx.update(ref, {pinnedMessageIds: []});
      if (roomKinds.includes(room.kind)) addActivity(tx, id, uid, "unpinAll");
      return {ok: true};
    }
    const msg = ref.collection("messages").doc(validId(data.msgId));
    const row = (await tx.get(msg)).data();
    if (!row || row.deleted) throw new HttpsError("not-found", "message_missing");
    assertReadable(row, room, uid);
    switch (data.action) {
      case "edit": {
        assertAllowed(row.senderId === uid && !hasProvenance(row) && (room.kind !== "channel" || permits(room, uid, "announce")));
        assertAllowed(!attachmentBlocked(user, row));
        if (row.share?.source === "novaParty") assertAllowed(!standingBlocks(user, "together"));
        if (row.share?.kind === "community") assertAllowed(!standingBlocks(user, "community"));
        if (row.subtype === "event") assertAllowed(!standingBlocks(user, "calls"));
        const value = body(data.text, true);
        const lastMentions = await authorizeText(tx, uid, room, user, value);
        await guardRate(tx, uid, "edit", 20, 10000);
        tx.update(msg, {text: value, edited: true});
        if (room.lastMessageId === msg.id || (!room.lastMessageId && room.lastSenderId === uid && asMillis(room.lastMessageAt) === asMillis(row.createdAt))) {
          tx.update(ref, {lastMessage: Array.from(value).slice(0, 500).join(""), lastMentions,
            lastMessageExpiresAt: row.expiresAt ?? FieldValue.delete()});
        }
        break;
      }
      case "pin": {
        assertAllowed(canPin(room, uid, id));
        const pinned = asStringList(room.pinnedMessageIds);
        const add = typeof data.pinned === "boolean" ? data.pinned : !pinned.includes(msg.id);
        if (add === pinned.includes(msg.id)) break;
        if (add && pinned.length >= 100) throw new HttpsError("resource-exhausted", "pin_limit");
        await guardRate(tx, uid, "pin", 30, 60000);
        tx.update(ref, {pinnedMessageIds: add ? FieldValue.arrayUnion(msg.id) : FieldValue.arrayRemove(msg.id)});
        if (roomKinds.includes(room.kind)) addActivity(tx, id, uid, add ? "pin" : "unpin", row.senderId);
        break;
      }
      case "vote":
        await vote(tx, uid, msg, row, data.index);
        break;
      case "close":
        assertAllowed(row.poll && (row.senderId === uid || permits(room, uid, "moderate")));
        tx.update(msg, {"poll.closed": true});
        break;
      case "task": {
        const key = validId(data.taskId);
        assertAllowed(row.checklist?.tasks?.some((task: Json) => task.id === key) && (row.checklist.othersCanMark !== false || row.senderId === uid));
        const done = {...row.checklistDone};
        assertAllowed(!Object.entries(done).some(([peer, keys]) => peer !== uid && asStringList(keys).includes(key)));
        const mine = asStringList(done[uid]);
        done[uid] = mine.includes(key) ? mine.filter((value) => value !== key) : [...mine, key];
        if (!done[uid].length) delete done[uid];
        await guardRate(tx, uid, "task", 30, 10000);
        tx.update(msg, {checklistDone: done});
        break;
      }
      default: invalid();
    }
    return {ok: true};
  });
});
