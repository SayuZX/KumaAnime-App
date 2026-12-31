import {DocumentData, FieldValue, Timestamp, Transaction} from "firebase-admin/firestore";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {db, REGION} from "../core/firebase";
import {publishDirectory} from "./directory";
import {enqueueNotification} from "./outbox";
import {sha256} from "../core/hash";
import {recordProgress} from "../quests/progress";
import {prepareReaction} from "../quests/badgeActivity";
import {asString, Json} from "../core/values";
import {isRestricted} from "./posting";
import {standingBlocks} from "./standing";
import {prepareRoomAction} from "./moderation";
import {invalid, validUrl} from "../requests/policy";
import {addActivity, guardRate, member, permits, requireParticipation, requireSpaceCaller, roomKinds, validId} from "./policy";
import {bodyText, changeDirectory, Directory, eventKinds, moderated, normalized, postKinds, publication, reactions} from "./board_content";

function denied(): never {
  throw new HttpsError("permission-denied", "board_denied");
}

function flag(value: unknown): boolean {
  if (typeof value !== "boolean") invalid("flag");
  return value;
}

async function author(tx: Transaction, uid: string) {
  const profile = (await tx.get(db.doc(`users/${uid}`))).data() ?? {};
  const name = asString(profile.displayName).trim() || asString(profile.nickname).trim() || asString(profile.username).trim() || uid;
  const photo = asString(profile.photoURL) || asString(profile.avatarUrl) || asString(profile.avatar);
  return {uid, name: name.slice(0, 100), avatar: validUrl(photo) ? photo : ""};
}

async function moderate(tx: Transaction, uid: string, id: string, action: string, now: Timestamp, content: string) {
  const history = db.doc(`nchat_limits/${uid}/board/${id}`);
  const digest = sha256(normalized(content));
  const previous = (await tx.get(history)).data();
  const duplicate = previous?.digest === digest && now.toMillis() - previous.at.toMillis() < 60000;
  await guardRate(tx, uid, "boardContent", 10, 60000);
  if (duplicate || moderated(content)) {
    const reason = duplicate ? "duplicate" : "filtered";
    addActivity(tx, id, uid, "board.filter", action, reason);
    return reason;
  }
  tx.set(history, {at: now, digest});
  return "";
}

function preference(action: string, data: Json, post: DocumentData, previous: DocumentData, now: Timestamp) {
  const patch: Json = {};
  const personal: Json = {};
  if (action === "vote") {
    if (post.kind !== "poll" || post.closed) throw new HttpsError("failed-precondition", "poll_closed");
    const index = data.option;
    if (typeof index !== "number" || !Number.isInteger(index) || index < 0 || index >= post.options.length) invalid("option");
    const votes = post.votes as number[];
    if (previous.option !== undefined) votes[previous.option]--;
    votes[index]++;
    personal.option = index;
    patch.votes = votes;
  } else if (action === "react") {
    const reaction = data.reaction;
    if (typeof reaction !== "string" || (reaction && !reactions.includes(reaction))) invalid("reaction");
    const counts = post.reactions ?? {};
    if (previous.reaction) counts[previous.reaction]--;
    if (reaction) counts[reaction] = (counts[reaction] ?? 0) + 1;
    personal.reaction = reaction;
    patch.reactions = counts;
  } else {
    if (!eventKinds.includes(post.kind) || post.endsAt.toMillis() <= now.toMillis()) {
      throw new HttpsError("failed-precondition", "event_ended");
    }
    const going = flag(data.going);
    personal.going = going;
    patch.attending = post.attending + Number(going) - Number(previous.going === true);
  }
  return {patch, personal};
}

type Result = {key?: string; blocked?: string; remove?: string; now?: number};

export const nchatBoard = onCall({region: REGION, enforceAppCheck: true, maxInstances: 20}, async (request) => {
  const {uid, data} = await requireSpaceCaller(request);
  const id = validId(data.id);
  const action = asString(data.action);
  const roomRef = db.collection("chats").doc(id);
  const board = roomRef.collection("board");
  const directoryRef = board.doc("directory");
  const result = await db.runTransaction<Result>(async (tx) => {
    const user = await requireParticipation(tx, uid, "spaces");
    if (standingBlocks(user, "community")) denied();
    if (action === "publish" && standingBlocks(user, "board")) denied();
    if (action === "comment" && standingBlocks(user, "messages")) denied();
    if ((action === "sync" || (action === "publish" && data.media)) && standingBlocks(user, "media")) denied();
    if (action === "publish" && data.kind === "watch" && standingBlocks(user, "together")) denied();
    const room = (await tx.get(roomRef)).data();
    if (!room || !roomKinds.includes(room.kind) || !member(room, uid)) denied();
    const muted = isRestricted(room, uid);
    if (muted && action !== "sync") denied();
    const can = (permission: string) => permits(room, uid, permission);
    const now = Timestamp.now();
    const touch = () => {
      const lastBoardAt = FieldValue.serverTimestamp();
      tx.update(roomRef, {lastBoardAt});
      if (room.visibility === "public") publishDirectory(tx, roomRef, {...room, lastBoardAt});
    };
    const directory = async () => ((await tx.get(directoryRef)).data() ?? {channels: [], categories: []}) as Directory;
    if (action === "section") {
      if (room.kind !== "community" || !can("channels")) denied();
      const sections = await directory();
      const item = changeDirectory(sections, data, board.doc().id);
      if (data.remove === true && data.kind === "channel" &&
          !(await tx.get(board.where("channelId", "==", item.id).limit(1))).empty) {
        throw new HttpsError("failed-precondition", "section_not_empty");
      }
      await guardRate(tx, uid, "boardManage", 20, 60000);
      if (data.remove !== true && moderated(item.name)) {
        addActivity(tx, id, uid, "board.filter", "section", "filtered");
        return {blocked: "filtered"};
      }
      tx.set(directoryRef, {...sections, updatedAt: now});
      addActivity(tx, id, uid, `board.${data.kind}.${data.remove === true ? "delete" : data.sectionId ? "edit" : "create"}`, item.id, item.name);
      touch();
      return {key: item.id};
    }
    if (action === "publish") {
      const {kind, fields, contents} = publication(data, now);
      if ((kind === "announcement" || eventKinds.includes(kind) || room.kind === "channel") && !can("announce")) denied();
      if (room.kind !== "community" && (kind === "post" || kind === "poll")) denied();
      const channelId = data.channelId ? validId(data.channelId) : "";
      if (channelId && (room.kind !== "community" || !(await directory()).channels.some((channel) => channel.id === channelId))) {
        throw new HttpsError("not-found", "section_missing");
      }
      const profile = await author(tx, uid);
      const blocked = await moderate(tx, uid, id, action, now, contents);
      if (blocked) return {blocked};
      const doc = board.doc();
      tx.create(doc, {...profile, ...fields, channelId, createdAt: now, feedAt: now, commentCount: 0});
      if (fields.announcedAt || fields.startsAt) {
        enqueueNotification(tx, doc);
        addActivity(tx, id, uid, `board.${kind}`, doc.id, asString(fields.title));
      }
      touch();
      return {key: doc.id};
    }
    const postRef = board.doc(validId(data.postId));
    const post = (await tx.get(postRef)).data();
    if (!post || !postKinds.includes(post.kind)) throw new HttpsError("not-found", "post_missing");
    if (action === "sync") {
      if (post.kind === "watch" && standingBlocks(user, "together")) denied();
      if (!["watch", "listen"].includes(post.kind) || now.toMillis() >= post.endsAt.toMillis()) {
        throw new HttpsError("failed-precondition", "event_ended");
      }
      await guardRate(tx, uid, "boardClock", 12, 60000);
      return {now: now.toMillis()};
    }
    const comments = postRef.collection("comments");
    const commentId = data.commentId ? validId(data.commentId) : "";
    const target = commentId ? comments.doc(commentId) : postRef;
    const item = commentId ? (await tx.get(target)).data() : post;
    if (!item) throw new HttpsError("not-found", "comment_missing");
    if (commentId && !["react", "remove"].includes(action)) invalid("action");
    if (action === "comment") {
      if (post.locked) throw new HttpsError("failed-precondition", "thread_locked");
      const body = bodyText(data.body, 1500);
      const profile = await author(tx, uid);
      const blocked = await moderate(tx, uid, id, action, now, body);
      if (blocked) return {blocked};
      const doc = comments.doc();
      tx.create(doc, {...profile, body, createdAt: now});
      tx.update(postRef, {commentCount: post.commentCount + 1});
      touch();
      return {key: doc.id};
    }
    if (["react", "vote", "rsvp"].includes(action)) {
      const response = target.collection("responses").doc(uid);
      const prior = (await tx.get(response)).data() ?? {};
      const {patch, personal} = preference(action, data, item, prior, now);
      const award = action === "react" && personal.reaction ?
        await prepareReaction(tx, uid, item.uid, target.path, now.toMillis()) : null;
      await guardRate(tx, uid, "boardResponse", 40, 60000);
      award?.();
      if (action === "rsvp" && personal.going === true && prior.attendanceCredited !== true &&
          prior.going !== true && room.kind === "community" && room.visibility === "public" && item.uid !== uid) {
        personal.attendanceCredited = true;
        recordProgress(tx, uid, "event", now.toMillis(), {community: id});
      }
      tx.set(response, personal, {merge: true});
      tx.update(target, patch);
      return {key: target.id};
    }
    const owns = item.uid === uid;
    const log = (verb: string) => addActivity(tx, id, uid, `board.${verb}`, target.id, commentId ? postRef.id : item.kind);
    if (action === "remove") {
      if (!owns && !can("moderate")) denied();
      const record = await prepareRoomAction(tx, uid, user, item.uid, commentId ? "removeComment" : "removePost", target.path, data.reason);
      await guardRate(tx, uid, "boardManage", 20, 60000);
      record?.();
      tx.delete(target);
      if (commentId) tx.update(postRef, {commentCount: post.commentCount - 1});
      log("remove");
      touch();
      return {key: target.id, remove: target.path};
    }
    const patch: Json = {};
    if (action === "pin") {
      if (!can("pin")) denied();
      patch.pinnedAt = flag(data.enabled) ? now : FieldValue.delete();
    } else if (action === "lock") {
      if (!can("moderate")) denied();
      patch.locked = flag(data.enabled);
    } else if (action === "close") {
      if (!owns && !can("moderate")) denied();
      if (post.kind !== "poll" || post.closed) throw new HttpsError("failed-precondition", "poll_closed");
      patch.closed = true;
    } else invalid("action");
    await guardRate(tx, uid, "boardManage", 20, 60000);
    tx.update(postRef, patch);
    log(data.enabled === false ? `un${action}` : action);
    touch();
    return {key: target.id};
  });
  if (result.blocked) throw new HttpsError("failed-precondition", `board_${result.blocked}`);
  if (result.remove) await db.recursiveDelete(db.doc(result.remove));
  return result.now ? {now: result.now} : {key: result.key};
});
