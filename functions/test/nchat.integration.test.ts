/// <reference lib="es2024.promise" />
import assert from "node:assert/strict";
import {randomUUID} from "node:crypto";
import {after, test, TestContext} from "node:test";
import {FieldValue, Timestamp} from "firebase-admin/firestore";
import {CallableRequest} from "firebase-functions/v2/https";
import {auth, db} from "../src/core/firebase";
import {sha256} from "../src/core/hash";
import {nchatSpace} from "../src/nchat/callables";
import {guildMission, nchatGuild} from "../src/nchat/guild";
import {nchatMessage} from "../src/nchat/messages";
import {migrateSpaces} from "../src/nchat/migrate";
import {watchCompleteSession} from "../src/watch/callables";
import {worldSync} from "../src/world/callables";
import {checkNovaAccess} from "./novaAccess";

const project = process.env.GCLOUD_PROJECT;
const host = process.env.FIRESTORE_EMULATOR_HOST;
const authHost = process.env.FIREBASE_AUTH_EMULATOR_HOST;
const skip = !host || !authHost || project !== "demo-nova-nchat";
after(async () => { if (!skip) await db.terminate(); });

async function account(t: TestContext, role = "member") {
  assert.match(host!, /^127\.0\.0\.1:\d+$/);
  assert.match(authHost!, /^127\.0\.0\.1:\d+$/);
  const response = await fetch(`http://${authHost}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo`, {
    method: "POST", headers: {"Content-Type": "application/json"},
    body: JSON.stringify({email: `${randomUUID()}@example.org`, password: randomUUID(), returnSecureToken: true}),
  });
  assert.equal(response.status, 200);
  const {idToken} = await response.json() as {idToken: string};
  const token = await auth.verifyIdToken(idToken);
  const {uid} = token;
  const username = `member${randomUUID().slice(0, 8)}`;
  const user = db.doc(`users/${uid}`);
  const handle = db.doc(`usernames/${username}`);
  await Promise.all([handle.create({username, uid}), user.create({username, role, uid, displayName: username, anonymous: false})]);
  const req = (fields: object) => ({data: {owner: uid, ...fields}, auth: {uid, token, rawToken: idToken}} as CallableRequest);
  t.after(async () => {
    const reports = await db.collection("reports").where("reporterId", "==", uid).get();
    await Promise.all([db.recursiveDelete(user), auth.deleteUser(uid), handle.delete(), db.doc(`nchat_senders/${uid}`).delete(),
      db.doc(`nchat_limits/${uid}`).delete(), db.doc(`world_limits/${uid}`).delete(), db.recursiveDelete(db.doc(`orb_wallets/${uid}`)),
      ...reports.docs.map((doc) => doc.ref.delete())]);
  });
  return {
    uid, username, user, req,
    space: (action: string, id: string, data: object = {}) => nchatSpace.run(req({id, action, ...data})),
    message: (action: string, id: string, data: object = {}) => nchatMessage.run(req({id, action, ...data})),
    send: (id: string, message: object, clientMessageId: string = randomUUID()) => nchatMessage.run(req({action: "send", id, message, clientMessageId})),
    guild: (action: string, id: string, data: object) => nchatGuild.run(req({id, action, ...data})),
    async access(path: string, status: number, fields?: object) {
      if (process.env.NOVA_DATABASE) return checkNovaAccess(idToken, status, path, fields);
      const res = await fetch(`http://${host}/v1/projects/${project}/databases/(default)/documents/${path}`, {
        headers: {Authorization: `Bearer ${idToken}`, "Content-Type": "application/json"}, method: fields ? "PATCH" : "GET",
        body: fields && JSON.stringify({fields}),
      });
      assert.equal(res.status, status, `${path}: ${await res.text()}`);
    },
  };
}

function cleanup(t: TestContext, id: string) {
  const ref = db.collection("chats").doc(id);
  t.after(async () => {
    await Promise.all([db.recursiveDelete(ref), db.doc(`nchat_directory/${id}`).delete(), db.doc(`nchat_migrations/${id}`).delete()]);
  });
  return ref;
}

test("group additions require reciprocal friendship, current privacy and no pending rules", {skip}, async (t) => {
  const [owner, peer] = await Promise.all([account(t), account(t)]);
  const {id} = await owner.space("create", "", {kind: "group", name: "Club"});
  const ref = cleanup(t, id);
  const add = () => owner.space("add", id, {target: peer.uid});
  await owner.user.collection("friends").doc(peer.uid).set({status: "accepted"});
  await assert.rejects(add(), /not_allowed/);
  await peer.user.collection("friends").doc(owner.uid).set({status: "accepted"});
  const settings = peer.user.collection("nchatSettings").doc("account");
  await settings.set({values: {invitePrivacy: "nobody"}});
  await assert.rejects(add(), /user_unavailable/);
  await assert.rejects(owner.space("invite", id, {target: peer.uid}), /user_unavailable/);
  await settings.set({values: {invitePrivacy: "friends"}});
  await owner.space("update", id, {rules: "Please agree"});
  await assert.rejects(add(), /not_allowed/);
  await owner.space("update", id, {rules: "", verification: true});
  await assert.rejects(add(), /not_allowed/);
  await owner.space("update", id, {verification: false});
  await add();
  await assert.rejects(add(), /already_joined/);
  assert.deepEqual((await ref.get()).get("participants"), [owner.uid, peer.uid]);
});

test("posting policy and temporary restrictions gate sends without consuming the slow-mode interval on failure", {skip}, async (t) => {
  const [owner, peer] = await Promise.all([account(t), account(t)]);
  const {id, privateToken} = await owner.space("create", "", {kind: "group", name: "Watch", visibility: "invite"});
  const ref = cleanup(t, id);
  await peer.space("join", id, {token: privateToken});
  await assert.rejects(peer.space("posting", id, {postingPolicy: "admins"}), /not_allowed/);
  await assert.rejects(owner.space("posting", id, {slowModeSeconds: -5}), /invalid_duration/);
  await owner.space("posting", id, {postingPolicy: "moderators", slowModeSeconds: 3600});
  await assert.rejects(peer.send(id, {type: "text", text: "Denied"}), /not_allowed/);
  await owner.space("posting", id, {postingPolicy: "members"});
  await owner.space("mute", id, {target: peer.uid, seconds: 600});
  await assert.rejects(peer.send(id, {type: "text", text: "Restricted"}), /not_allowed/);
  await ref.update({restrictedUntil: {[peer.uid]: Date.now() - 1}});
  const operation = randomUUID();
  const first = await peer.send(id, {type: "text", text: "First"}, operation);
  assert.equal((await peer.send(id, {type: "text", text: "First"}, operation)).id, first.id);
  await assert.rejects(peer.send(id, {type: "text", text: "Second"}), /slow_mode/);
  await owner.space("role", id, {target: peer.uid, role: "moderator"});
  await peer.send(id, {type: "text", text: "As moderator"});
  await owner.space("mute", id, {target: peer.uid, seconds: 3600});
  await owner.space("transfer", id, {target: peer.uid});
  await peer.send(id, {type: "text", text: "As owner"});
  assert.equal((await ref.get()).get("restrictedUntil")[peer.uid], undefined);
});

test("disappearance applies only to new messages and rejects stale decisions and blocked peers", {skip}, async (t) => {
  const [alice, bob, visitor] = await Promise.all([account(t), account(t), account(t)]);
  const id = [alice.uid, bob.uid].sort().join("_");
  const room = cleanup(t, id);
  await room.create({kind: "direct", participants: [alice.uid, bob.uid]});
  const earlier = await alice.send(id, {type: "text", text: "Keep"});
  const ttl = {seconds: 86400, previous: 0};
  await assert.rejects(visitor.space("disappear", id, ttl), /not_allowed/);
  await assert.rejects(alice.space("disappear", id, {seconds: 1, previous: 0}), /invalid_duration/);
  await alice.space("disappear", id, ttl);
  await assert.rejects(bob.space("disappear", id, ttl), /policy_changed/);
  const expires = await bob.send(id, {type: "text", text: "Temporary"});
  await bob.space("disappear", id, {seconds: 0, previous: 86400});
  const later = await alice.send(id, {type: "text", text: "Keep again"});
  const messages = room.collection("messages");
  assert.equal((await messages.doc(earlier.id).get()).get("expiresAt"), undefined);
  assert.ok((await messages.doc(expires.id).get()).get("expiresAt").toMillis() > Date.now());
  assert.equal((await messages.doc(later.id).get()).get("expiresAt"), undefined);
  await alice.user.collection("blocks").doc(bob.uid).set({createdAt: Timestamp.now()});
  await assert.rejects(bob.space("disappear", id, ttl), /not_allowed/);
});

test("invite preview, consent, rotation, targeted identity, account change, member sync and hierarchy", {skip}, async (t) => {
  const [owner, admin, mod, person, guest] = await Promise.all([account(t), account(t), account(t), account(t), account(t, "guest")]);
  const form = {kind: "group", name: "Late night", banner: "https://example.org/banner.webp", visibility: "private", rules: "No spoilers"};
  await assert.rejects(guest.space("create", "", form), /member_required/);
  await assert.rejects(person.space("create", "", {...form, owner: owner.uid}), /account_changed/);
  const {id, privateToken} = await owner.space("create", "", form);
  const ref = cleanup(t, id);
  await person.access(ref.path, 403);
  await owner.access(`${ref.path}/access/link`, 200);
  await person.access(`${ref.path}/access/link`, 403);
  await assert.rejects(person.space("create", "", {...form, avatar: "file:///avatar.jpg"}), /invalid_image/);
  const before = await person.space("preview", "", {private: true, key: privateToken});
  assert.equal(before.banner, form.banner);
  assert.deepEqual(before.participants, []);
  for (const key of ["ownerId", "unread", "lastMessage", "privateToken", "privateTokenHash"]) assert.equal(before[key], undefined);
  await assert.rejects(person.space("join", id, {token: privateToken}), /accept_current_rules/);
  const agree = {rules: form.rules, accepted: true};
  await assert.rejects(person.space("join", id, agree), /not_allowed/);
  assert.equal((await person.space("join", id, {...agree, token: privateToken})).status, "requested");
  const pending = `${ref.path}/requests/${person.uid}`;
  await person.access(pending, 200);
  await mod.access(pending, 403);
  await owner.space("update", id, {rules: "Updated rules"});
  await assert.rejects(owner.space("review", id, {target: person.uid, accept: true}), /request_outdated/);
  await owner.space("review", id, {target: person.uid, accept: false});
  await owner.space("update", id, {rules: form.rules});
  const {token} = await owner.space("rotate", id);
  await assert.rejects(person.space("preview", "", {private: true, key: privateToken}), /invalid_invite/);
  await assert.rejects(person.space("join", id, {...agree, token: privateToken}), /not_allowed/);
  await person.space("join", id, {...agree, token});
  for (const [user, target, role] of [[admin, `@${admin.username.toUpperCase()}`, "admin"], [mod, mod.uid, "moderator"]] as const) {
    await owner.space("invite", id, {target});
    const invite = user.user.collection("spaceInvites").doc(id);
    const code = (await invite.get()).get("token");
    assert.equal((await user.space("preview", "", {key: code, private: true})).id, id);
    await person.access(invite.path, 403);
    await assert.rejects(person.space("preview", "", {private: true, key: code}), /invalid_invite/);
    await assert.rejects(person.space("join", id, {...agree, token: code}), /not_allowed/);
    await Promise.all([user.space("join", id, {...agree, token: code}), user.space("join", id, {...agree, token: code})]);
    assert.equal((await invite.get()).exists, false);
    await owner.space("role", id, {role, target: user.uid});
  }
  await mod.access(pending, 200);
  await mod.space("review", id, {target: person.uid, accept: true});
  await person.access(`${ref.path}/access/link`, 403);
  const snapshot = await ref.get();
  assert.equal(snapshot.get("subscriberCount"), 4);
  assert.deepEqual(snapshot.get("participants"), [owner.uid, admin.uid, mod.uid, person.uid]);
  await assert.rejects(mod.space("kick", id, {target: admin.uid}), /not_allowed/);
  await assert.rejects(admin.space("role", id, {target: person.uid, role: "admin"}), /not_allowed/);
  await assert.rejects(owner.space("leave", id), /not_allowed/);
  await mod.space("mute", id, {target: person.uid});
  await assert.rejects(person.send(id, {type: "text", text: "Muted"}), /not_allowed/);
  await mod.space("unmute", id, {target: person.uid});
  await person.space("report", id, {reason: "Abuse", target: mod.uid});
  assert.equal((await db.collection("reports").where("reporterId", "==", person.uid).get()).docs[0].get("target"), mod.uid);
  await mod.space("ban", id, {target: person.uid});
  await person.access(ref.path, 403);
  await assert.rejects(person.space("join", id, {...agree, token}), /not_allowed/);
  await owner.space("unban", id, {target: person.uid});
  await admin.space("kick", id, {target: mod.uid});
  assert.deepEqual((await ref.get()).get("moderators"), []);
  await owner.space("transfer", id, {target: admin.uid});
  await assert.rejects(owner.space("delete", id), /not_allowed/);
  await owner.space("leave", id);
  await admin.space("delete", id);
  assert.deepEqual((await ref.get()).get("participants"), []);
  await admin.access(ref.path, 403);
  await assert.rejects(person.space("join", id, {...agree, token}), /not_allowed/);
});

test("directory contains only public metadata; personalized search, verification, custom grants and invite-only cutover", {skip}, async (t) => {
  const [hostUser, author, stranger] = await Promise.all([account(t), account(t), account(t)]);
  const slug = `g${randomUUID().slice(0, 10)}`;
  const form = {name: "Watch club", kind: "community", visibility: "public", publicSlug: slug, theme: "ef2830",
    interests: ["Mecha", "mecha", "Film"], welcome: "Welcome", verification: true};
  const {id} = await hostUser.space("create", "", form);
  const ref = cleanup(t, id);
  const claim = db.doc(`nchat_slugs/${slug}`);
  t.after(async () => { await claim.delete(); });
  await assert.rejects(stranger.space("create", "", form), /slug_taken/);
  const directory = db.collection("nchat_directory");
  const listings = await directory.where("visibility", "==", "public").where("kind", "==", "community")
    .where("interests", "array-contains-any", ["mecha"]).orderBy("lastMessageAt", "desc").get();
  const row = listings.docs.find((doc) => doc.id === id)!;
  assert.deepEqual(row.get("interests"), ["mecha", "film"]);
  assert.equal(row.get("participants"), undefined);
  await stranger.access(row.ref.path, 200);
  await stranger.access(ref.path, 403);
  assert.equal((await author.space("preview", "", {key: slug})).welcome, "Welcome");
  assert.equal((await author.space("join", id)).status, "requested");
  await hostUser.space("review", id, {target: author.uid, accept: true});
  const formRole = {name: "Guide", color: "7994dc", badge: "Host", permissions: ["invite", "pin"]};
  await assert.rejects(hostUser.space("customRole", id, {...formRole, permissions: ["transfer"]}), /invalid_permissions/);
  await hostUser.space("customRole", id, formRole);
  const roleId = Object.keys((await ref.get()).get("customRoles"))[0];
  await hostUser.space("assign", id, {target: author.uid, roleId});
  await author.access(`${ref.path}/access/link`, 200);
  await author.space("invite", id, {target: stranger.uid});
  await stranger.space("decline", id);
  await hostUser.space("customRole", id, {roleId, remove: true});
  await author.access(`${ref.path}/access/link`, 403);
  await assert.rejects(author.space("invite", id, {target: stranger.uid}), /not_allowed/);
  await hostUser.space("update", id, {visibility: "invite", verification: false});
  assert.equal((await claim.get()).exists, false);
  assert.equal((await row.ref.get()).exists, false);
  await assert.rejects(stranger.space("join", id), /not_allowed/);
  const token = (await ref.collection("access").doc("link").get()).get("token");
  assert.equal((await stranger.space("join", id, {token})).status, "joined");
});

test("forward uses original data, enforces current permissions across anonymous hops, and deduplicates retries", {skip}, async (t) => {
  const [author, relay, recipient, outsider] = await Promise.all([account(t), account(t), account(t), account(t)]);
  const source = cleanup(t, randomUUID());
  const middle = cleanup(t, randomUUID());
  const final = cleanup(t, randomUUID());
  await Promise.all([
    source.create({kind: "direct", participants: [author.uid, relay.uid]}),
    middle.create({kind: "direct", participants: [relay.uid, recipient.uid]}),
    final.create({kind: "direct", participants: [recipient.uid, outsider.uid]}),
  ]);
  const original = await author.send(source.id, {type: "image", text: "Original caption", mediaUrl: "https://example.org/image.webp", width: 600});
  const message = source.collection("messages").doc(original.id);
  const operation = randomUUID();
  const forward = {conversationId: source.id, messageId: original.id, hideSender: true, hideCaption: true, caption: "Look!"};
  const send = () => relay.message("send", middle.id, {clientMessageId: operation, forward});
  const prefs = author.user.collection("nchatSettings").doc("account");
  await assert.rejects(send(), /not_allowed/);
  await prefs.set({values: {forwardPrivacy: "selected", selected: [relay.uid]}});
  await assert.rejects(recipient.message("send", middle.id, {clientMessageId: randomUUID(), forward}), /not_allowed/);
  await assert.rejects(relay.message("send", middle.id, {clientMessageId: operation, forward, message: {type: "text", text: "different"}}), /invalid_message/);
  await assert.rejects(relay.send(middle.id, {type: "text", text: "different", forwardedFrom: author.uid, forwardedMessageType: "text"}), /invalid_message/);
  await message.update({hiddenFor: [relay.uid]});
  await assert.rejects(send(), /not_allowed/);
  await message.update({hiddenFor: [], expiresAt: Timestamp.fromMillis(Date.now() + 86400000)});
  await assert.rejects(send(), /not_allowed/);
  await message.update({expiresAt: FieldValue.delete()});
  await source.update({kind: "group", visibility: "private"});
  await assert.rejects(send(), /not_allowed/);
  await source.update({kind: "direct"});
  const receiverPrefs = recipient.user.collection("nchatSettings").doc("account");
  await receiverPrefs.set({values: {messagePrivacy: "nobody"}});
  await assert.rejects(send(), /not_allowed/);
  await receiverPrefs.set({values: {messagePrivacy: "everyone"}});
  const first = await send();
  assert.equal((await send()).id, first.id);
  assert.equal((await middle.get()).get("unread")[recipient.uid], 1);
  const copy = middle.collection("messages").doc(first.id);
  const hidden = (await copy.get()).data()!;
  assert.equal(hidden.hideSender, true);
  assert.equal(hidden.text, "");
  assert.equal(hidden.forwardCaption, "Look!");
  assert.equal(hidden.width, 600);
  assert.equal(hidden.mediaUrl, "https://example.org/image.webp");
  assert.equal(hidden.forwardedFrom, undefined);
  assert.equal(hidden.forwardedFromName, undefined);
  assert.equal(JSON.stringify(hidden).includes(author.uid), false);
  await recipient.access(`${middle.path}/forwardOrigins/${first.id}`, 403);
  await assert.rejects(relay.message("edit", middle.id, {msgId: first.id, text: "different"}), /not_allowed/);
  await relay.user.collection("nchatSettings").doc("account").set({values: {forwardPrivacy: "everyone"}});
  const next = () => recipient.message("send", final.id, {clientMessageId: randomUUID(),
    forward: {conversationId: middle.id, messageId: first.id}});
  await assert.rejects(next(), /not_allowed/);
  await prefs.set({values: {forwardPrivacy: "everyone", neverAllow: [recipient.uid]}});
  await assert.rejects(next(), /not_allowed/);
  await prefs.set({values: {forwardPrivacy: "everyone"}});
  const result = await next();
  const last = (await final.collection("messages").doc(result.id).get()).data()!;
  assert.equal(last.hideSender, true);
  assert.equal(last.forwardedFrom, undefined);
  assert.equal(last.forwardCaption, undefined);
  assert.equal(last.text, "");
  await author.message("delete", source.id, {ids: [original.id]});
  await assert.rejects(next(), /not_allowed/);
});

test("catalog shares stay typed and watch invitations are bound to a live host and room", {skip}, async (t) => {
  const [a, b] = await Promise.all([account(t), account(t)]);
  const room = cleanup(t, randomUUID());
  await room.create({kind: "group", visibility: "private", participants: [a.uid, b.uid]});
  const share = {title: "Film", kind: "film", refId: "commonsfilm:29678708", source: "novaContent"};
  const send = (value: object) => a.send(room.id, {type: "text", subtype: "share", share: value});
  const message = await send(share);
  assert.equal((await room.collection("messages").doc(message.id).get()).get("share").source, "novaContent");
  await assert.rejects(send({...share, poster: "file:///thumbnail"}), /invalid_message/);
  const invite = {...share, source: "novaParty", refId: `${a.uid}.${randomUUID()}`};
  const party = db.collection("content_parties").doc(a.uid);
  t.after(async () => { await party.delete(); });
  await party.create({partyId: invite.refId, roomId: randomUUID(), updated: Date.now(), expiresAt: Date.now() + 60000});
  await assert.rejects(send(invite), /not_allowed/);
  await party.update({roomId: room.id});
  const result = await send(invite);
  assert.equal((await room.collection("messages").doc(result.id).get()).get("noForward"), true);
});

test("forwarded shares keep trusted attribution and replies never transfer between rooms", {skip}, async (t) => {
  const [a, b] = await Promise.all([account(t), account(t)]);
  const room = cleanup(t, randomUUID());
  await room.create({kind: "group", visibility: "private", participants: [a.uid, b.uid], disappearSeconds: 0});
  const parent = await b.send(room.id, {type: "text", text: "A private reply"});
  const original = await a.send(room.id, {type: "text", subtype: "share", text: "My comment", replyToId: parent.id,
    replyPreview: "A private reply", share: {title: "Episode 5", kind: "episode", refId: "123"}});
  const result = await b.message("send", room.id, {clientMessageId: randomUUID(), forward: {
    conversationId: room.id, messageId: original.id, hideCaption: true, caption: `@${a.username}`, forwardedFromName: "Not the author",
  }});
  const copy = room.collection("messages").doc(result.id);
  const row = (await copy.get()).data()!;
  assert.equal(row.share.title, "Episode 5");
  assert.equal(row.share.kind, "episode");
  assert.equal(row.text, "");
  assert.equal(row.forwardedFrom, a.uid);
  assert.equal(row.forwardedFromName, a.username);
  assert.equal(row.forwardedMessageType, "text");
  assert.equal(row.replyToId, undefined);
  assert.equal(row.replyPreview, undefined);
  assert.deepEqual((await room.get()).get("lastMentions"), [a.uid]);
  await a.message("reaction", room.id, {msgId: result.id, emoji: "like"});
  await a.message("reaction", room.id, {msgId: result.id, emoji: "happy"});
  assert.deepEqual((await copy.get()).get("reactions"), {happy: [a.uid]});
  await a.user.collection("nchatSettings").doc("account").set({values: {mentionPrivacy: "nobody"}});
  await assert.rejects(b.send(room.id, {type: "text", text: `Hello @${a.username}.`}), /not_allowed/);
  await room.update({disappearSeconds: 86400});
  const ephemeral = await a.send(room.id, {type: "text", text: "Only for today"});
  assert.ok((await room.collection("messages").doc(ephemeral.id).get()).get("expiresAt").toMillis() > Date.now());
});

test("realtime group delivery, delayed retries, pin permission, reply and hidden forwarding, private polls, reports and throttling", {skip}, async (t) => {
  const [hostUser, writer, other] = await Promise.all([account(t), account(t), account(t)]);
  const {id, privateToken} = await hostUser.space("create", "", {name: "News", kind: "group", visibility: "invite"});
  const ref = cleanup(t, id);
  const messages = ref.collection("messages");
  await writer.space("join", id, {token: privateToken});
  const {promise: received, resolve, reject} = Promise.withResolvers<string>();
  const stop = messages.orderBy("createdAt", "desc").limit(1).onSnapshot((snap) => {
    if (!snap.empty) resolve(snap.docs[0].id);
  }, reject);
  t.after(stop);
  const original = {type: "text", text: `Hello @${hostUser.username}`, senderId: other.uid, senderRole: "Owner"};
  const attempts = await Promise.all([writer.send(id, original, "same"), writer.send(id, original, "same")]);
  const msgId = attempts[0].id;
  assert.equal(msgId, attempts[1].id);
  assert.equal(await received, msgId);
  const msg = messages.doc(msgId);
  const stored = await msg.get();
  assert.equal(stored.get("senderId"), writer.uid);
  assert.equal(stored.get("senderRole"), "member");
  assert.equal((await ref.get()).get("unread")[hostUser.uid], 1);
  await hostUser.access(msg.path, 200);
  await hostUser.message("reaction", id, {msgId, emoji: "like"});
  await writer.message("reaction", id, {msgId, emoji: "like"});
  await hostUser.message("reaction", id, {msgId, emoji: "like"});
  assert.deepEqual((await msg.get()).get("reactions.like"), [writer.uid]);
  await other.access(msg.path, 403);
  await writer.access(msg.path, 403, {text: {stringValue: "Edit bypass"}});
  await assert.rejects(writer.message("pin", id, {msgId}), /not_allowed/);
  await hostUser.message("pin", id, {msgId, pinned: true});
  await hostUser.message("pin", id, {msgId, pinned: true});
  assert.deepEqual((await ref.get()).get("pinnedMessageIds"), [msgId]);
  await writer.message("edit", id, {msgId, text: "Updated"});
  assert.equal((await ref.get()).get("lastMessage"), "Updated");
  const reply = await hostUser.send(id, {type: "image", mediaUrl: "https://example.org/c.webp", replyToId: msgId, replyPreview: "Updated"});
  assert.equal((await messages.doc(reply.id).get()).get("replySenderId"), writer.uid);
  await assert.rejects(hostUser.send(id, {type: "text", text: "x", hideSender: true, forwardedFrom: writer.uid}), /invalid_message/);
  await assert.rejects(hostUser.send(id, {type: "text", text: "Updated", hideSender: true, replySenderId: writer.uid}), /invalid_message/);
  const forward = await hostUser.message("send", id, {clientMessageId: randomUUID(),
    forward: {conversationId: id, messageId: reply.id, hideSender: true}});
  assert.equal((await messages.doc(forward.id).get()).get("hideSender"), true);
  assert.equal((await messages.doc(forward.id).get()).get("replySenderId"), undefined);
  const poll = await writer.send(id, {type: "text", subtype: "poll", poll: {question: "Day?", options: ["Sat", "Sun"]}});
  const ballot = {msgId: poll.id, index: 0};
  await Promise.all([writer.message("vote", id, ballot), hostUser.message("vote", id, ballot)]);
  await hostUser.message("vote", id, {...ballot, index: 1});
  const result = await messages.doc(poll.id).get();
  assert.deepEqual(result.get("poll.counts"), [1, 1]);
  assert.equal(result.get("poll.voters"), 2);
  assert.equal(result.get("pollVotes"), undefined);
  await writer.access(`${result.ref.path}/votes/${writer.uid}`, 200);
  await hostUser.access(`${result.ref.path}/votes/${writer.uid}`, 403);
  await writer.message("close", id, ballot);
  await assert.rejects(hostUser.message("vote", id, ballot), /invalid_message/);
  await hostUser.space("report", id, {msgId, reason: "Report test"});
  await hostUser.message("delete", id, {ids: [msgId]});
  await assert.rejects(writer.send(id, original, "same"), /message_removed/);
  assert.deepEqual((await ref.get()).get("pinnedMessageIds"), []);
  for (let i = 0; i < 3; i++) await writer.send(id, {type: "text", text: "Repeated"});
  await assert.rejects(writer.send(id, {type: "text", text: "Repeated"}), /message_rate/);
  await assert.rejects(writer.send(id, {type: "text", text: "https://example.org/ ".repeat(10)}), /spam_filtered/);
  await assert.rejects(other.send(id, original), /not_allowed/);
  for (const attachment of [
    {type: "audio", mediaUrl: "https://example.org/v.m4a", waveform: [4, 42], duration: 23},
    {type: "file", mediaUrl: "https://example.org/agenda.pdf", fileName: "agenda.pdf", fileSize: 848},
    {type: "sticker", mediaUrl: "tg:group_kit-1"},
    {type: "text", subtype: "share", share: {title: "Review", kind: "article", refId: "https://example.org"}},
    {type: "text", subtype: "location", location: {lat: 3.2, lng: 111.4}},
  ]) {
    const posted = await hostUser.send(id, attachment);
    assert.equal((await messages.doc(posted.id).get()).get("type"), attachment.type);
  }
  const task = await hostUser.send(id, {type: "text", subtype: "checklist", checklist: {title: "Plan", tasks: [{id: "one", text: "Test"}]}});
  await writer.message("task", id, {msgId: task.id, taskId: "one"});
  await assert.rejects(hostUser.message("task", id, {msgId: task.id, taskId: "one"}), /not_allowed/);
  assert.deepEqual((await messages.doc(task.id).get()).get("checklistDone")[writer.uid], ["one"]);
});

test("old public room and private bearer survive migration; unchanged legacy posts, memberships and receipts", {skip}, async (t) => {
  const [a, b] = await Promise.all([account(t), account(t)]);
  const ref = cleanup(t, randomUUID());
  const token = randomUUID();
  const legacy = {participants: [a.uid, b.uid], title: "Archive", avatarUrl: "https://example.org/image", ownerId: a.uid,
    kind: "community", visibility: "private", privateToken: token, unread: {[b.uid]: 3}, admins: [b.uid]};
  await ref.create(legacy);
  const old = ref.collection("messages").doc("legacy");
  await old.create({text: "Old", senderId: b.uid, createdAt: Timestamp.fromMillis(1000)});
  const pub = cleanup(t, randomUUID());
  await pub.create({...legacy, visibility: "public", publicSlug: pub.id, privateToken: ""});
  t.after(async () => { await db.doc(`nchat_slugs/${pub.id}`).delete(); });
  const first = await migrateSpaces(db, project!);
  assert.equal((await ref.get()).get("privateToken"), token);
  await ref.update({lastMessage: "Newer"});
  await assert.rejects(migrateSpaces(db, project!, first.digest), /migration_plan_changed/);
  const next = await migrateSpaces(db, project!);
  assert.equal((await migrateSpaces(db, project!, next.digest)).migrated, next.planned);
  assert.equal((await migrateSpaces(db, project!)).planned, 0);
  const updated = await ref.get();
  assert.equal(updated.get("privateToken"), undefined);
  assert.equal(updated.get("name"), "Archive");
  assert.deepEqual(updated.get("admins"), legacy.admins);
  assert.deepEqual(updated.get("participants"), legacy.participants);
  assert.deepEqual(updated.get("unread"), legacy.unread);
  assert.equal((await old.get()).get("text"), "Old");
  assert.equal((await b.space("preview", "", {key: token, private: true})).id, ref.id);
  assert.equal((await db.doc(`nchat_directory/${pub.id}`).get()).get("name"), "Archive");
  await a.access(`nchat_migrations/${ref.id}`, 403);
});

test("legacy owners need separate approval, and revoked access stops the entire migration before any writes", {skip}, async (t) => {
  const [owner, peer] = await Promise.all([account(t), account(t)]);
  const normal = cleanup(t, `a_${randomUUID()}`);
  const empty = cleanup(t, `b_${randomUUID()}`);
  const channel = cleanup(t, `c_${randomUUID()}`);
  const base = {ownerId: owner.uid, kind: "group", visibility: "private", name: "Archive", roleNames: {[owner.uid]: "Owner"}};
  await normal.create({...base, participants: [owner.uid]});
  await empty.create({...base, participants: [], subscriberCount: 0});
  await channel.create({...base, kind: "channel", participants: [peer.uid], subscriberCount: 1, unread: {[peer.uid]: 3}});
  const initial = await migrateSpaces(db, project!);
  assert.equal(initial.restoreCount, 2);
  assert.ok(initial.ownerDigest);
  await assert.rejects(migrateSpaces(db, project!, initial.digest), /confirm_owner_restoration/);
  await assert.rejects(migrateSpaces(db, project!, initial.digest, "unrelated"), /confirm_owner_restoration/);
  const ban = channel.collection("bans").doc(owner.uid);
  await ban.create({uid: owner.uid});
  await assert.rejects(migrateSpaces(db, project!, initial.digest, initial.ownerDigest), /review_owner/);
  assert.equal((await normal.get()).get("spaceVersion"), undefined);
  assert.deepEqual((await empty.get()).get("participants"), []);
  await ban.delete();
  await owner.user.update({standing: "suspended"});
  await assert.rejects(migrateSpaces(db, project!), /review_owner/);
  await owner.user.update({standing: FieldValue.delete()});
  const next = await migrateSpaces(db, project!);
  assert.equal(next.ownerDigest, initial.ownerDigest);
  const result = await migrateSpaces(db, project!, next.digest, next.ownerDigest);
  assert.equal(result.migrated, 3);
  assert.deepEqual((await empty.get()).get("participants"), [owner.uid]);
  const updated = await channel.get();
  assert.deepEqual(updated.get("participants"), [peer.uid, owner.uid]);
  assert.equal(updated.get("subscriberCount"), 2);
  assert.deepEqual(updated.get("unread"), {[peer.uid]: 3});
  const audit = await db.doc(`nchat_migrations/${channel.id}`).get();
  assert.equal(audit.get("restoredOwner"), owner.uid);
  assert.deepEqual(audit.get("original.participants"), [peer.uid]);
  assert.equal((await migrateSpaces(db, project!)).planned, 0);
});

test("legacy channel audience survives join and leave, and a changed slug claim invalidates approval", {skip}, async (t) => {
  const [owner, viewer] = await Promise.all([account(t), account(t)]);
  const room = cleanup(t, randomUUID());
  const slug = `news-${randomUUID().slice(0, 10)}`;
  const claim = db.doc(`nchat_slugs/${slug}`);
  t.after(async () => { await claim.delete(); });
  await room.create({kind: "channel", visibility: "public", publicSlug: slug, name: "News", verified: true,
    ownerId: owner.uid, participants: [owner.uid], subscriberCount: 10100});
  const first = await migrateSpaces(db, project!);
  await claim.create({communityId: room.id, ownerId: owner.uid});
  await assert.rejects(migrateSpaces(db, project!, first.digest), /migration_plan_changed/);
  assert.equal((await room.get()).get("spaceVersion"), undefined);
  const next = await migrateSpaces(db, project!);
  await migrateSpaces(db, project!, next.digest);
  const directory = db.doc(`nchat_directory/${room.id}`);
  await viewer.access(room.path, 403);
  await viewer.space("join", room.id);
  assert.equal((await room.get()).get("subscriberCount"), 10101);
  assert.equal((await directory.get()).get("subscriberCount"), 10101);
  await viewer.space("leave", room.id);
  assert.equal((await directory.get()).get("subscriberCount"), 10100);
  assert.deepEqual((await room.get()).get("participants"), [owner.uid]);
  await viewer.access(room.path, 403);
});
test("discussion IDs are canonical, legacy members can leave and return, and channels enforce announcement grants", {skip}, async (t) => {
  const [a, b] = await Promise.all([account(t), account(t)]);
  const topic = {kind: "film", title: "Live watch", refId: randomUUID(), source: "Local"};
  const id = `discussion_${sha256(JSON.stringify([topic.kind, "local", topic.refId]))}`;
  const room = cleanup(t, id);
  await a.space("discussion", id, {topic});
  await b.space("discussion", id, {topic});
  await b.space("leave", id);
  await b.space("discussion", id, {topic});
  assert.deepEqual((await room.get()).get("participants"), [a.uid, b.uid]);
  await b.send(id, {type: "text", text: "I liked it"});
  const channel = await a.space("create", "", {name: "Channel", kind: "channel", visibility: "invite"});
  cleanup(t, channel.id);
  await b.space("join", channel.id, {token: channel.privateToken});
  await assert.rejects(b.send(channel.id, {type: "text", text: "News"}), /not_allowed/);
  await a.space("role", channel.id, {target: b.uid, role: "moderator"});
  await b.send(channel.id, {type: "text", text: "News"});
});

test("batched clan XP crosses both thresholds once; daily progress rolls over before Monday's weekly reset", () => {
  const sunday = Date.UTC(2026, 11, 27);
  const saturday = guildMission({}, 47, sunday - 1);
  assert.equal(saturday.bonus, 5);
  const rewards = guildMission(saturday.patch, 10, sunday);
  assert.equal(rewards.patch.daily, 10);
  assert.equal(rewards.patch.weekly, 57);
  assert.equal(rewards.bonus, 30);
  const extra = guildMission(rewards.patch, 1, sunday + 1);
  assert.equal(extra.bonus, 0);
  const monday = guildMission(extra.patch, 1, Date.UTC(2026, 11, 28));
  assert.equal(monday.patch.daily, 1);
  assert.equal(monday.patch.weekly, 1);
  assert.equal(monday.bonus, 0);
});

test("clan progress is credited once for message and completed episode, race-safe donations, permissions and World readback", {skip}, async (t) => {
  const [leader, player, outsider] = await Promise.all([account(t), account(t), account(t)]);
  const reference = db.collection("clans").doc();
  const id = reference.id;
  const chat = cleanup(t, randomUUID());
  const session = db.collection("watch_sessions").doc();
  const activeRef = db.doc("world_seasons/active");
  await reference.create({name: "Aurelia", tag: "AUR", leaderUid: leader.uid, chatId: chat.id, totalXp: 15994,
    worldId: `clan:${id}`, reputation: 135, achievements: ["first_build"], seasonXp: 90, seasonId: "previous"});
  const dedicated = reference.collection("world").doc("state");
  await dedicated.create({level: 1, treasury: 26, revision: 7});
  await chat.create({clanId: id, kind: "group", participants: [leader.uid, player.uid], ownerId: leader.uid});
  await leader.user.update({clanId: id});
  await player.user.update({clanId: id});
  const member = reference.collection("members").doc(player.uid);
  await member.create({role: "member", xp: 0});
  await reference.collection("members").doc(leader.uid).create({role: "leader", xp: 0});
  t.after(async () => {
    const season = (await reference.get()).get("seasonId");
    await Promise.all([db.recursiveDelete(reference), session.delete(), db.doc(`world_seasons/${season}/clans/${id}`).delete(), activeRef.delete()]);
  });
  const msg = {text: "To the guild", type: "text"};
  await Promise.all([player.send(chat.id, msg, "retry"), player.send(chat.id, msg, "retry")]);
  assert.equal((await reference.get()).get("totalXp"), 15995);
  await session.create({uid: player.uid, contentId: randomUUID(), contentKind: "anime", episodeIndex: 1,
    createdAt: Date.now() - 1150000, totalDurationMs: 1200000, playedMs: 1150000, lastPositionMs: 1150000, lastHeartbeatAtMs: Date.now()});
  const complete = () => watchCompleteSession.run(player.req({sessionId: session.id, finalPositionMs: 1150000}));
  const awarded = await complete();
  assert.equal(awarded.awarded, true);
  assert.equal((await complete()).awarded, false);
  assert.equal((await member.get()).get("supplies"), 6);
  assert.equal((await member.get()).get("xp"), 6);
  assert.equal((await reference.get()).get("seasonXp"), 6);
  const hall = reference.collection("guild").doc("hall");
  await outsider.access(hall.path, 403);
  await player.access(hall.path, 200);
  assert.equal((await hall.get()).get("materials"), 5);
  assert.equal((await hall.get()).get("dailyWins"), 1);
  const donate = () => player.guild("donate", id, {amount: 5, balance: 6});
  const race = await Promise.allSettled([donate(), donate()]);
  assert.equal(race.filter((attempt) => attempt.status === "fulfilled").length, 1);
  await assert.rejects(player.guild("build", id, {stage: 0}), /not_allowed/);
  await assert.rejects(outsider.guild("donate", id, {amount: 1, balance: 1}), /not_allowed/);
  await leader.guild("build", id, {stage: 0});
  await assert.rejects(leader.guild("build", id, {stage: 0}), /cannot_build/);
  const state = await worldSync.run(player.req({revision: 0}));
  assert.deepEqual(state.clan, {name: "Aurelia", tag: "AUR", xp: 16000, level: 5, reputation: 150, materials: 0, stage: 1});
  assert.deepEqual((await reference.get()).get("achievements"), ["first_build", "clan_level_5"]);
  assert.deepEqual((await dedicated.get()).data(), {level: 2, treasury: 26, revision: 7});
  assert.equal((await db.doc(`world_seasons/${state.calendar.seasonId}/clans/${id}`).get()).get("score"), 6);
  await outsider.space("reportClan", id, {reason: "offensive_name"});
  await member.delete();
  await player.user.update({clanId: FieldValue.delete()});
  assert.equal((await worldSync.run(player.req({revision: 0}))).clan, null);
  await assert.rejects(player.space("leave", chat.id), /not_allowed/);
});
