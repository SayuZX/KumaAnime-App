import {asInt, asMap, asString, Json} from "../core/values";
import {standingBlocks} from "../nchat/standing";

// Mask before shortening: a closing delimiter can fall outside the push body.
export function previewText(value: unknown): string {
  return asString(value).replace(/\|\|[\s\S]*?(?:\|\||$)/g, "•••");
}

export function mentioned(text: string, username: string): boolean {
  const handle = username.trim().replace(/^@/, "").toLowerCase();
  if (!/^[a-z0-9._]{3,20}$/.test(handle)) return false;
  const tokens = text.replace(/`[^`]*`/g, " ").matchAll(/(?<![\p{L}\p{N}_./@+\-=])@([a-zA-Z0-9._]+)/gu);
  for (const [, token] of tokens) {
    const raw = token.toLowerCase();
    if (raw === handle || raw.replace(/\.+$/, "") === handle) return true;
  }
  return false;
}

export function inQuietHours(values: Json, now: number): boolean {
  if (values.quietHours !== true) return false;
  const local = new Date(now + 60_000 * asInt(values.timezoneOffset));
  const minute = local.getUTCHours() * 60 + local.getUTCMinutes();
  const start = asInt(values.quietStart, 1320);
  const end = asInt(values.quietEnd, 420);
  return start < end ? minute >= start && minute < end : minute >= start || minute < end;
}

export function notificationPolicy(account: Json, room: Json, legacy: Json | undefined, profile: Json, now: number) {
  const values = {...account, ...room};
  const until = asInt(values.muteUntil, legacy && legacy.muted !== false ? asInt(legacy.until, -1) : 0);
  const quiet = inQuietHours(values, now) || values.doNotDisturb === true || until < 0 || until > now;
  const preview = asMap(profile.nchatPrefs).messagePreview !== false && account.messagePreview !== false &&
    values.chatPreview !== false && account.hidePreview !== true && values.hidePreview !== true &&
    values.appLock !== true && values.chatLock !== true;
  function allows(kind: string, event: string) {
    if (quiet || values.notifications === false) return false;
    if (event === "standing") return true;
    if (standingBlocks(profile, "nchat")) return false;
    if (event === "voice" || event === "video") {
      return !standingBlocks(profile, kind === "group" ? "rooms" : "calls") &&
        values.callNotifications !== false && values[`${event}CallNotifications`] !== false;
    }
    if (event === "friend") return values.friendNotifications !== false;
    if (event === "request" && values.requestNotifications === false) return false;
    if (event === "mention" && values.notifyMentions === false) return false;
    if (event === "reply" && values.notifyReplies === false) return false;
    if (event === "reaction" && values.notifyReactions === false) return false;
    if (values.mentionsOnly === true && ["message", "reply", "reaction", "spaceBoard"].includes(event)) return false;
    const type = kind === "channel" ? "community" : kind;
    return room.notifications === true || values[`${type}Notifications`] !== false;
  }
  return {
    allows, preview,
    settings: {
      preview: String(preview), sound: String(values.sound !== false),
      vibration: String(values.vibration !== false), vibrationPattern: asString(values.vibrationPattern, "default"),
      notificationTone: asString(values.notificationTone, "default"), badgeEnabled: String(account.badge !== false),
    },
    showAvatar: preview && values.dataSaver !== true && values.disableBackgroundDownloads !== true,
  };
}

// Non-ringing updates clear previously delivered alerts, even if preferences changed mid-call.
export function callEvent(status: string, ageMs: number, created: boolean, updated: boolean) {
  if (status === "ringing") return created && ageMs < 45_000 ? "call" : null;
  if (!updated || ageMs > 300_000) return null;
  return ["ongoing", "busy", "declined", "missed", "cancelled", "ended", "failed"].includes(status) ? "call_cancel" : null;
}
