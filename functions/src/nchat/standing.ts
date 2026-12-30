import type {DocumentData} from "firebase-admin/firestore";

export const standingLevels = ["all_good", "limited", "very_limited", "at_risk", "suspended"] as const;
export type Standing = typeof standingLevels[number];
const thresholds = {watch: 1, media: 1, calls: 2, spaces: 2, messages: 3, nchat: 4} as const;
export type Restriction = keyof typeof thresholds;
const features = Object.keys(thresholds) as Restriction[];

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
  return !level || standingLevels.indexOf(level) >= thresholds[feature];
}

export function restrictions(level: Standing): Restriction[] {
  const rank = standingLevels.indexOf(level);
  return features.filter(feature => rank >= thresholds[feature]);
}
