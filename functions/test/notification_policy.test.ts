import assert from "node:assert/strict";
import {test} from "node:test";
import {callEvent, inQuietHours, mentioned, notificationPolicy, previewText} from "../src/notifications/policy";
import {pushEnvelope} from "../src/notifications/push";

const now = Date.UTC(2026, 8, 2, 15);

test("push previews mask spoilers before truncating, including a partial final span", () => {
  assert.equal(previewText("Finale ||private\nending|| tomorrow ||surprise"), "Finale ••• tomorrow •••");
  assert.equal(previewText(`Start ||${"secret".repeat(80)}|| end`).slice(0, 160), "Start ••• end");
});

test("room overrides can restore notifications but cannot override the account preview privacy ceiling", () => {
  const policy = notificationPolicy({notifications: false}, {notifications: true, chatPreview: true}, undefined,
    {nchatPrefs: {messagePreview: false}}, now);
  assert.equal(policy.allows("direct", "message"), true);
  assert.equal(policy.preview, false);
  assert.equal(policy.showAvatar, false);
  assert.equal(notificationPolicy({}, {hidePreview: true}, undefined, {}, now).settings.preview, "false");
  assert.equal(notificationPolicy({groupNotifications: false}, {notifications: true}, undefined, {}, now)
    .allows("group", "message"), true);
});

test("legacy permanent mute and expiring mutes cover incoming calls, but not after expiry", () => {
  assert.equal(notificationPolicy({}, {}, {muted: true}, {}, now).allows("direct", "voice"), false);
  assert.equal(notificationPolicy({}, {}, {muted: true, until: now}, {}, now).allows("group", "message"), true);
  assert.equal(notificationPolicy({}, {muteUntil: now + 1}, undefined, {}, now).allows("group", "mention"), false);
  assert.equal(notificationPolicy({}, {muteUntil: 0}, {muted: true}, {}, now).allows("direct", "video"), true);
});

test("overnight quiet hours honor local time and exclude the end boundary", () => {
  const settings = {quietHours: true, timezoneOffset: 420, quietStart: 1320, quietEnd: 420};
  assert.equal(inQuietHours(settings, now - 1), false);
  assert.equal(inQuietHours(settings, now), true);
  assert.equal(inQuietHours(settings, now + 9 * 3600000 - 1), true);
  assert.equal(inQuietHours(settings, now + 9 * 3600000), false);
});

test("mention-only excludes replies, reactions, snippets, email, paths and longer names", () => {
  const settings = notificationPolicy({mentionsOnly: true, videoCallNotifications: false}, {}, undefined, {}, now);
  assert.equal(settings.allows("group", "mention"), true);
  for (const kind of ["message", "reply", "reaction", "video"]) assert.equal(settings.allows("group", kind), false);
  assert.equal(settings.allows("group", "voice"), true);
  assert.equal(mentioned("See @Rin_1.", "rin_1"), true);
  for (const sample of ["a@rin_1", "x/@rin_1", "@rin_12", "`@rin_1`", "字@rin_1"]) {
    assert.equal(mentioned(sample, "rin_1"), false);
  }
});

test("invalidated or stale ringing jobs cannot ring, and answer/reject/end stop sibling devices", () => {
  assert.equal(callEvent("ringing", 44000, true, false), "call");
  assert.equal(callEvent("ringing", 45000, true, true), null);
  assert.equal(callEvent("ringing", 1000, false, true), null);
  for (const status of ["cancelled", "ongoing", "busy", "ended", "declined", "missed"]) {
    assert.equal(callEvent(status, 10, false, true), "call_cancel");
    assert.equal(callEvent(status, 10, true, false), null);
  }
});

test("large UTF-8 previews shrink before APNs delivery without dropping the room route", () => {
  const data = {kind: "message", recipientUid: "owner", conversationId: "room", messageId: "id",
    title: "名".repeat(300), body: "示".repeat(512), senderAvatar: "https://example.com/" + "a".repeat(500)};
  const notification = pushEnvelope(data, true);
  assert.ok(Buffer.byteLength(JSON.stringify(notification)) < 4096);
  assert.equal(notification.data?.conversationId, "room");
  assert.equal(data.body.length, 512);
});

test("Android stays data-only; APNs groups distinct alerts, suppresses actions on protected devices and clears silently", () => {
  const data = {kind: "message", recipientUid: "owner", conversationId: "chat".repeat(40), messageId: "1",
    title: "NChat", body: "New message", badge: "4", sound: "false"};
  const android = pushEnvelope(data, false);
  assert.equal(android.notification, undefined);
  assert.equal(android.android?.priority, "high");
  const ios = pushEnvelope(data, true).apns!;
  const second = pushEnvelope({...data, messageId: "2", protected: "true"}, true).apns!;
  assert.equal(ios.payload!.aps.threadId, second.payload!.aps.threadId);
  assert.notEqual(ios.headers!["apns-collapse-id"], second.headers!["apns-collapse-id"]);
  assert.equal(ios.headers!["apns-collapse-id"].length, 64);
  assert.equal(ios.payload!.aps.category, "NCHAT_MESSAGE");
  assert.equal(second.payload!.aps.category, undefined);
  assert.equal(ios.payload!.aps.badge, 4);
  assert.equal(pushEnvelope({...data, badgeEnabled: "false"}, true).apns!.payload!.aps.badge, 0);
  assert.equal(ios.payload!.aps.sound, undefined);
  const incoming = pushEnvelope({...data, kind: "call", callId: "session"}, true).apns!;
  const clear = pushEnvelope({...data, kind: "call_cancel", callId: "session"}, true).apns!;
  assert.equal(incoming.headers!["apns-collapse-id"], clear.headers!["apns-collapse-id"]);
  assert.equal(incoming.payload!.aps.category, "NCHAT_CALL");
  assert.equal(clear.payload!.aps.alert, undefined);
  assert.equal(clear.payload!.aps.contentAvailable, true);
});
