import {sha256} from "../core/hash";
import {asBool, asList, asMap, asNonNegInt, asString, asStringList} from "../core/values";

/**
 * Server-managed benefits granted by an active subscription tier.
 *
 * `watchQuotaLimit` is an absolute daily limit. `null` means that the tier
 * does not define one; `0` is the established unlimited-quota sentinel.
 * `watchQuotaBonus` is added to the free quota and is never allowed to reduce
 * it. The other IDs are deliberately machine-readable: UI copy in `benefits`
 * must not be used to authorize a user.
 */
export interface TierGrants {
  watchQuotaBonus: number;
  watchQuotaLimit: number | null;
  subscriberRole: string | null;
  badgeIds: string[];
  featureIds: string[];
}

const GRANT_ID = /^[A-Za-z0-9][A-Za-z0-9_.:-]{0,63}$/;

function optionalNonNegativeInt(value: unknown): number | null {
  if (value === null || value === undefined || value === "") return null;
  const raw = typeof value === "number" ? value : typeof value === "string" ? Number(value) : NaN;
  return Number.isFinite(raw) && Number.isInteger(raw) && raw >= 0 ? raw : null;
}

function normalizedGrantId(value: string, lowerCase: boolean): string | null {
  const trimmed = value.trim();
  if (!GRANT_ID.test(trimmed)) return null;
  return lowerCase ? trimmed.toLowerCase() : trimmed;
}

function grantIds(value: unknown, lowerCase: boolean): string[] {
  const seen = new Set<string>();
  const out: string[] = [];
  for (const raw of asStringList(value)) {
    const id = normalizedGrantId(raw, lowerCase);
    if (id === null) continue;
    const dedupeKey = id.toLowerCase();
    if (seen.has(dedupeKey)) continue;
    seen.add(dedupeKey);
    out.push(id);
  }
  return out;
}

/** Parses only structured grants; legacy display strings intentionally grant nothing. */
export function parseTierGrants(raw: unknown): TierGrants {
  const m = asMap(raw);
  const role = normalizedGrantId(asString(m.subscriberRole), true);
  const allowedRole = role !== null && ["supporter", "premium", "early_access"].includes(role) ? role : null;
  return {
    watchQuotaBonus: asNonNegInt(m.watchQuotaBonus, 0),
    watchQuotaLimit: optionalNonNegativeInt(m.watchQuotaLimit),
    subscriberRole: allowedRole,
    // Preserve badge casing so existing profile badge IDs remain compatible.
    badgeIds: grantIds(m.badgeIds, false),
    featureIds: grantIds(m.featureIds, true),
  };
}

export interface SubscriptionTier {
  id: string;
  name: string;
  description: string;
  price: number;
  period: string;
  durationDays: number;
  benefits: string[];
  entitlement: string;
  /** Always present for parsed catalog entries; optional for legacy snapshots. */
  grants?: TierGrants;
  active: boolean;
  highlight?: boolean;
  sort: number;
}

// Explicit order keeps the token stable when Firestore reorders snapshot keys.
export function tierQuoteId(tier: SubscriptionTier): string {
  const g = tier.grants;
  return sha256(JSON.stringify([
    tier.id, tier.name, tier.price, tier.period, tier.durationDays, tier.entitlement, tier.benefits,
    g?.watchQuotaLimit ?? null, g?.watchQuotaBonus ?? 0, g?.subscriberRole || null, g?.badgeIds ?? [], g?.featureIds ?? [],
  ]));
}

export interface SubscriptionCatalog {
  currency: string;
  gateway: string;
  checkoutTtlMinutes: number;
  tiers: SubscriptionTier[];
}

export function parseCatalog(raw: unknown): SubscriptionCatalog {
  const m = asMap(raw);
  const gateway = asString(m.gateway);
  const parsedTiers = asList(m.tiers)
    .map((t, index): SubscriptionTier | null => {
      const tm = asMap(t);
      const id = asString(tm.id).trim();
      if (!/^[a-zA-Z0-9_-]{1,40}$/.test(id)) return null;
      const price = tm.price;
      const days = tm.durationDays === undefined ? 30 : tm.durationDays;
      if (typeof price !== "number" || !Number.isSafeInteger(price) || price <= 0 || price > 10_000_000 ||
          typeof days !== "number" || !Number.isSafeInteger(days) || days < 0 || days > 3650 ||
          ((days === 0) !== (tm.period === "lifetime"))) return null;
      return {
        id,
        name: asString(tm.name, id),
        description: asString(tm.description),
        price,
        period: asString(tm.period, "monthly"),
        durationDays: days,
        benefits: asStringList(tm.benefits),
        entitlement: asString(tm.entitlement, id),
        grants: parseTierGrants(tm.grants),
        active: asBool(tm.active, true),
        highlight: tm.highlight === true,
        sort: asNonNegInt(tm.sort, index),
      };
    })
    .filter((t): t is SubscriptionTier => t !== null)
    .sort((a, b) => a.sort - b.sort);
  const ids = new Set<string>();
  const duplicates = new Set<string>();
  for (const {id} of parsedTiers) {
    if (ids.has(id)) duplicates.add(id);
    ids.add(id);
  }
  return {
    currency: asString(m.currency, "IDR"), gateway,
    checkoutTtlMinutes: Math.max(5, Math.min(1440, asNonNegInt(m.checkoutTtlMinutes, 15))),
    tiers: duplicates.size ? parsedTiers.filter(t => !duplicates.has(t.id)) : parsedTiers,
  };
}

export type PaymentStatus = "pending" | "paid" | "failed" | "expired";

export function paymentTransition(from: string, to: PaymentStatus): boolean {
  if (from === to) return false;
  return from === "pending" || (from === "expired" && to === "paid");
}

export interface AccessFlags {
  enabled: boolean;
  testerIds: string[];
  testerRoles: string[];
}

export function hasSubscriptionAccess(flags: AccessFlags, uid: string, email: string | null, role: string): {visible: boolean; tester: boolean} {
  const tester = flags.testerIds.includes(uid)
    || (email !== null && flags.testerIds.some((id) => id.toLowerCase() === email.toLowerCase()))
    || flags.testerRoles.map((r) => r.toLowerCase()).includes(role.toLowerCase());
  return {visible: flags.enabled || tester, tester};
}

export function parseJsonList(raw: string | undefined): string[] {
  if (!raw) return [];
  try {
    return asStringList(JSON.parse(raw));
  } catch {
    return raw.split(",").map((v) => v.trim()).filter((v) => v.length > 0);
  }
}
