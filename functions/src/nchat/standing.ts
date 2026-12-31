import type {DocumentData} from "firebase-admin/firestore";

export const standingLevels = ["all_good", "limited", "very_limited", "at_risk", "suspended"] as const;
export type Standing = typeof standingLevels[number];
const thresholds = {watch: 1, media: 1, calls: 2, spaces: 2, messages: 3, nchat: 4} as const;
type LegacyRestriction = keyof typeof thresholds;
const features = Object.keys(thresholds) as LegacyRestriction[];
export const customRestrictions = ["messages", "images", "stickers", "voice", "calls", "friends", "createSpaces",
  "profile", "board", "community", "rooms", "together"] as const;
export type Restriction = LegacyRestriction | typeof customRestrictions[number];
const known = new Set<Restriction>([...features, ...customRestrictions]);
const inherited: Partial<Record<Restriction, LegacyRestriction>> = {
  images: "media", stickers: "media", voice: "media", createSpaces: "spaces", rooms: "spaces", together: "watch",
};

// A missing field is the original unrestricted account schema. A malformed
// field, in contrast, must never be silently promoted to good standing.
export function normalizeStanding(raw: unknown): Standing | null {
  if (raw === undefined) return "all_good";
  if (typeof raw !== "string") return null;
  switch (raw.trim().toLowerCase().replaceAll("-", "_")) {
    case "active": case "allgood": case "all_good": return "all_good";
    case "limited": return "limited";
    case "verylimited": case "very_limited": return "very_limited";
    case "atrisk": case "at_risk": return "at_risk";
    case "suspended": return "suspended";
    default: return null;
  }
}

export function standingBlocks(profile: DocumentData | undefined, feature: Restriction): boolean {
  const level = normalizeStanding(profile?.standing);
  if (!level || level === "suspended" || !known.has(feature)) return true;
  const legacy = inherited[feature];
  if (profile && Object.hasOwn(profile, "standingRestrictions")) {
    const selected = profile.standingRestrictions;
    if (!Array.isArray(selected) || selected.length > known.size) return true;
    for (let index = 0; index < selected.length; index++) {
      const entry = selected[index];
      if (!known.has(entry) || entry === "nchat" || entry === feature || entry === legacy || selected.indexOf(entry) !== index) return true;
    }
    return false;
  }
  const scope = legacy ?? feature;
  return Object.hasOwn(thresholds, scope) && standingLevels.indexOf(level) >= thresholds[scope as LegacyRestriction];
}

const gif = /\.gif(?:[?#]|$)/i;
const audio = /\.(?:mp3|m4a|ogg|opus|wav|aac|flac)(?:[?#]|$)/i;
const visual = /\.(?:jpe?g|png|webp|avif|heic|mp4|mkv|mov|webm)(?:[?#]|$)/i;

// Apply the same policy to reconstructed forwards, uploads and stored messages on edit.
export function attachmentBlocked(profile: DocumentData | undefined, item: DocumentData): boolean {
  const type = item.type ?? item.kind;
  if (item.subtype === "voice" && standingBlocks(profile, "voice")) return true;
  if (item.subtype === "video" && standingBlocks(profile, "images")) return true;
  if (type === "sticker" || type === "gif") return standingBlocks(profile, "stickers");
  if (type === "audio") return standingBlocks(profile, "voice");
  if ((type === "image" || type === "video") && standingBlocks(profile, "images")) return true;
  const contentType = item.mime ?? item.mimeType;
  const mime = typeof contentType === "string" ? contentType : "";
  const file = typeof item.fileName === "string" ? item.fileName : "";
  const url = typeof item.mediaUrl === "string" ? item.mediaUrl : "";
  if (item.share?.poster && item.share.kind !== "profile" && item.share.kind !== "community" && standingBlocks(profile, "images")) return true;
  if (!file && !url && !mime) return false;
  if ((/^image\/gif\b/i.test(mime) || gif.test(file) || gif.test(url)) && standingBlocks(profile, "stickers")) return true;
  if (type !== "file" && type !== "text") return false;
  if ((/^audio\//i.test(mime) || audio.test(file) || audio.test(url)) && standingBlocks(profile, "voice")) return true;
  return ((type === "text" && !!url) || /^(?:image|video)\//i.test(mime) || visual.test(file) || visual.test(url)) &&
    standingBlocks(profile, "images");
}

export function restrictions(level: Standing): Restriction[] {
  const rank = standingLevels.indexOf(level);
  return features.filter(feature => rank >= thresholds[feature]);
}
