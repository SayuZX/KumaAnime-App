import type {SubscriptionTier, TierGrants} from "./catalog";

const DAY_MS = 24 * 60 * 60 * 1000;

/** The single-tier state shape currently persisted by the payment callable. */
export interface EntitlementState {
  tierId: string | null;
  activeUntilMs: number | null;
  lifetime: boolean;
}

export type EntitlementLifecycleStatus = "none" | "active" | "expired" | "lifetime";

export interface EffectiveEntitlementGrants {
  /** Sum of all active additive daily-watch grants. */
  watchQuotaBonus: number;
  /** Strongest configured absolute limit; null means no tier specified one. */
  watchQuotaLimit: number | null;
  /** Effective quota after applying base quota, bonuses, and absolute limits. Zero means unlimited. */
  effectiveWatchQuotaLimit: number;
  /** Highest-priority configured subscriber role, separate from staff roles. */
  subscriberRole: string | null;
  badgeIds: string[];
  featureIds: string[];
}

export const EMPTY_ENTITLEMENT_STATE: Readonly<EntitlementState> = Object.freeze({
  tierId: null,
  activeUntilMs: null,
  lifetime: false,
});

function validMillis(value: unknown): number | null {
  return typeof value === "number" && Number.isFinite(value) ? Math.trunc(value) : null;
}

function safeNonNegativeInt(value: unknown): number {
  return typeof value === "number" && Number.isFinite(value) && value > 0
    ? Math.min(Number.MAX_SAFE_INTEGER, Math.trunc(value))
    : 0;
}

function safeAdd(a: number, b: number): number {
  return Math.min(Number.MAX_SAFE_INTEGER, a + b);
}

function emptyGrants(): TierGrants {
  return {
    watchQuotaBonus: 0,
    watchQuotaLimit: null,
    subscriberRole: null,
    badgeIds: [],
    featureIds: [],
  };
}

/** Defensively normalizes persisted state before any lifecycle decision. */
export function normalizeEntitlementState(value: Partial<EntitlementState> | null | undefined): EntitlementState {
  const tierId = typeof value?.tierId === "string" && value.tierId.trim().length > 0
    ? value.tierId.trim()
    : null;
  const lifetime = value?.lifetime === true && tierId !== null;
  const activeUntilMs = lifetime ? null : validMillis(value?.activeUntilMs);
  return {tierId, activeUntilMs, lifetime};
}

export function entitlementLifecycleStatus(state: Partial<EntitlementState> | null | undefined, nowMs = Date.now()): EntitlementLifecycleStatus {
  const normalized = normalizeEntitlementState(state);
  if (normalized.tierId === null) return "none";
  if (normalized.lifetime) return "lifetime";
  const now = validMillis(nowMs) ?? Date.now();
  return normalized.activeUntilMs !== null && normalized.activeUntilMs > now ? "active" : "expired";
}

export function isEntitlementActive(state: Partial<EntitlementState> | null | undefined, nowMs = Date.now()): boolean {
  const status = entitlementLifecycleStatus(state, nowMs);
  return status === "active" || status === "lifetime";
}

/** Clears only an already-expired entitlement; active and lifetime grants survive unchanged. */
export function expireEntitlement(state: Partial<EntitlementState> | null | undefined, nowMs = Date.now()): EntitlementState {
  const normalized = normalizeEntitlementState(state);
  return entitlementLifecycleStatus(normalized, nowMs) === "expired"
    ? {...EMPTY_ENTITLEMENT_STATE}
    : normalized;
}

/**
 * Single-tier compatibility lifecycle helper. Renewals of the same active tier
 * stack from its existing expiry. Multi-product reconciliation should use the
 * provider purchase records rather than overwrite this compact state.
 */
export function extendEntitlement(current: EntitlementState, tier: SubscriptionTier, nowMs: number): EntitlementState {
  const state = normalizeEntitlementState(current);
  const now = validMillis(nowMs) ?? Date.now();
  const durationDays = safeNonNegativeInt(tier.durationDays);
  if (durationDays === 0) return {tierId: tier.id, activeUntilMs: null, lifetime: true};
  if (state.lifetime && state.tierId === tier.id) return state;
  const sameTierActive = state.tierId === tier.id && state.activeUntilMs !== null && state.activeUntilMs > now;
  const base = sameTierActive ? state.activeUntilMs! : now;
  const durationMs = Math.min(Number.MAX_SAFE_INTEGER, durationDays * DAY_MS);
  return {
    tierId: tier.id,
    activeUntilMs: safeAdd(base, durationMs),
    lifetime: false,
  };
}

function addUnique(target: string[], seen: Set<string>, ids: readonly string[]): void {
  for (const id of ids) {
    const key = id.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    target.push(id);
  }
}

/**
 * Combines grants from already-active tiers. The most permissive watch quota
 * wins: bonuses add to the free quota, absolute limits act as a floor, and a
 * zero limit represents unlimited access. The highest `tier.sort` supplies
 * the visible subscriber role; staff authorization must not consume it.
 */
export function deriveEffectiveEntitlementGrants(
  baseWatchQuotaLimit: number,
  activeTiers: readonly SubscriptionTier[],
): EffectiveEntitlementGrants {
  const baseQuota = safeNonNegativeInt(baseWatchQuotaLimit);
  const ordered = [...activeTiers].sort((a, b) => b.sort - a.sort || a.id.localeCompare(b.id));
  let watchQuotaBonus = 0;
  let watchQuotaLimit: number | null = null;
  let subscriberRole: string | null = null;
  const badgeIds: string[] = [];
  const featureIds: string[] = [];
  const badgesSeen = new Set<string>();
  const featuresSeen = new Set<string>();

  for (const tier of ordered) {
    const grants = tier.grants ?? emptyGrants();
    watchQuotaBonus = safeAdd(watchQuotaBonus, safeNonNegativeInt(grants.watchQuotaBonus));
    if (grants.watchQuotaLimit !== null) {
      if (grants.watchQuotaLimit === 0 || watchQuotaLimit === null) {
        watchQuotaLimit = grants.watchQuotaLimit;
      } else if (watchQuotaLimit !== 0) {
        watchQuotaLimit = Math.max(watchQuotaLimit, safeNonNegativeInt(grants.watchQuotaLimit));
      }
    }
    if (subscriberRole === null && grants.subscriberRole !== null) subscriberRole = grants.subscriberRole;
    addUnique(badgeIds, badgesSeen, grants.badgeIds);
    addUnique(featureIds, featuresSeen, grants.featureIds);
  }

  const withBonus = baseQuota === 0 ? 0 : safeAdd(baseQuota, watchQuotaBonus);
  const effectiveWatchQuotaLimit = baseQuota === 0 || watchQuotaLimit === 0
    ? 0
    : Math.max(withBonus, watchQuotaLimit ?? 0);

  return {
    watchQuotaBonus,
    watchQuotaLimit,
    effectiveWatchQuotaLimit,
    subscriberRole,
    badgeIds,
    featureIds,
  };
}

/** Applies grants only when the compact entitlement state is currently active. */
export function deriveGrantsForEntitlement(
  baseWatchQuotaLimit: number,
  state: Partial<EntitlementState> | null | undefined,
  tier: SubscriptionTier | null | undefined,
  nowMs = Date.now(),
): EffectiveEntitlementGrants {
  return tier !== null && tier !== undefined && isEntitlementActive(state, nowMs)
    ? deriveEffectiveEntitlementGrants(baseWatchQuotaLimit, [tier])
    : deriveEffectiveEntitlementGrants(baseWatchQuotaLimit, []);
}
