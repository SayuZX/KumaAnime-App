import {test} from "node:test";
import assert from "node:assert/strict";
import {isEventActive, isRedemptionOpen, parseEventConfig, quoteRedemption} from "../src/referral/eventConfig";
import {AccountFacts, ClaimFacts, evaluateClaim, evaluateRelease, isUniformSeries} from "../src/referral/fraud";
import {LedgerError, nextWallet} from "../src/orbs/walletMath";
import {checkRedemption, redemptionTransition} from "../src/redemption/rules";
import {hasSubscriptionAccess, parseCatalog, parseJsonList, paymentTransition, tierQuoteId} from "../src/payments/catalog";
import {deriveGrantsForEntitlement, extendEntitlement} from "../src/payments/entitlements";

const HOUR = 3600_000;
const DAY = 24 * HOUR;
const NOW = Date.UTC(2026, 8, 13, 12);

const baseConfig = parseEventConfig({
  enabled: true,
  eventId: "promo1",
  startAt: NOW - DAY,
  endAt: NOW + 10 * DAY,
  rewards: {signup: {orbs: 100, referredOrbs: 10}, first_watch: {orbs: 20}},
  eligibility: {referrer: {excludedRoles: ["guest"]}, referred: {claimWindowHours: 48}},
  limits: {maxValidPerDay: 3, maxValidPerWeek: 10, holdHours: 24},
  fraud: {burstWindowMinutes: 60, burstThreshold: 3, uniformTimingSamples: 4, uniformTimingToleranceSeconds: 5},
  redemption: {
    enabled: true,
    minOrbs: 500,
    rate: {orbs: 100, amount: 1000},
    currency: "IDR",
    maxPerMonth: 2,
    methods: [{id: "dana", label: "DANA", pattern: "^08[0-9]{8,12}$"}],
  },
});

function account(uid: string, overrides: Partial<AccountFacts> = {}): AccountFacts {
  return {uid, createdAtMs: NOW - 30 * DAY, role: "member", anonymous: false, emailVerified: true, disabled: false, blocked: false, ...overrides};
}

function facts(overrides: Partial<ClaimFacts> = {}): ClaimFacts {
  return {
    nowMs: NOW,
    config: baseConfig,
    referrer: account("alice"),
    referred: account("bob", {createdAtMs: NOW - HOUR}),
    alreadyReferred: false,
    device: {key: "dev1", physical: true, knownUids: [], claimUids: []},
    referredIpHash: "ipB",
    referrerIpHashes: ["ipA"],
    history: {recentCreatedAtMs: [], recentSignupDelaysMs: []},
    ...overrides,
  };
}

test("config parses defaults and ignores invalid reward keys", () => {
  const c = parseEventConfig({rewards: {"Bad Key": {orbs: 5}, ok: {orbs: -3}}});
  assert.equal(c.enabled, false);
  assert.deepEqual(Object.keys(c.rewards), ["ok"]);
  assert.equal(c.rewards.ok.orbs, 0);
  assert.equal(c.redemption.rateOrbs, 1);
});

test("event window respects start and end", () => {
  assert.equal(isEventActive(baseConfig, NOW), true);
  assert.equal(isEventActive(baseConfig, NOW - 2 * DAY), false);
  assert.equal(isEventActive(baseConfig, NOW + 10 * DAY), false);
  assert.equal(isRedemptionOpen(baseConfig, NOW + 11 * DAY), false);
});

test("clean claim is held as pending", () => {
  const v = evaluateClaim(facts());
  assert.equal(v.outcome, "pending");
  assert.deepEqual(v.flags, []);
});

test("self referral and repeat referral are rejected", () => {
  assert.equal(evaluateClaim(facts({referred: account("alice")})).reasons[0], "self_referral");
  assert.equal(evaluateClaim(facts({alreadyReferred: true})).reasons[0], "already_referred");
});

test("shared devices are held for review, not automatically punished", () => {
  const same = evaluateClaim(facts({device: {key: "d", physical: true, knownUids: ["alice"], claimUids: []}}));
  assert.equal(same.outcome, "flagged");
  assert.ok(same.flags.includes("same_device_as_referrer"));
  const reused = evaluateClaim(facts({device: {key: "d", physical: true, knownUids: ["carol"], claimUids: ["carol"]}}));
  assert.equal(reused.outcome, "flagged");
  assert.ok(reused.flags.includes("device_claim_limit"));
});

test("old accounts cannot claim after the window", () => {
  assert.equal(evaluateClaim(facts({referred: account("bob", {createdAtMs: NOW - 3 * DAY})})).reasons[0], "claim_window_expired");
});

test("rate limits reject over-quota referrals", () => {
  const recent = [NOW - 5 * HOUR, NOW - 8 * HOUR, NOW - 12 * HOUR];
  assert.equal(evaluateClaim(facts({history: {recentCreatedAtMs: recent, recentSignupDelaysMs: []}})).reasons[0], "rate_limit_daily");
});

test("suspicious signals flag for manual review", () => {
  const v = evaluateClaim(facts({
    device: {key: "d", physical: false, knownUids: ["carol"], claimUids: []},
    referredIpHash: "ipA",
    history: {recentCreatedAtMs: [NOW - 20 * 60_000, NOW - 40 * 60_000], recentSignupDelaysMs: []},
  }));
  assert.equal(v.outcome, "flagged");
  assert.ok(v.flags.includes("emulator_device"));
  assert.ok(v.flags.includes("device_multi_account"));
  assert.ok(v.flags.includes("shared_network_with_referrer"));
  assert.ok(v.flags.includes("burst_activity"));
});

test("evenly spaced claims are flagged", () => {
  const relaxed = {...baseConfig, limits: {...baseConfig.limits, maxValidPerDay: 50}, fraud: {...baseConfig.fraud, burstThreshold: 0}};
  const spaced = [NOW - 3 * 7 * 60_000, NOW - 2 * 7 * 60_000, NOW - 7 * 60_000];
  const v = evaluateClaim(facts({config: relaxed, history: {recentCreatedAtMs: spaced, recentSignupDelaysMs: []}}));
  assert.equal(v.outcome, "flagged");
  assert.ok(v.flags.includes("uniform_claim_timing"));
});

test("uniform series detection needs enough samples", () => {
  assert.equal(isUniformSeries([0, 1000, 2000], 4, 10), false);
  assert.equal(isUniformSeries([0, 60_000, 120_000, 180_000], 4, 1000), true);
  assert.equal(isUniformSeries([0, 60_000, 400_000, 410_000], 4, 1000), false);
});


test("release waits for verification and base approval", () => {
  const unverified = account("bob", {emailVerified: false});
  assert.equal(evaluateRelease({nowMs: NOW, config: baseConfig, action: "signup", referred: unverified, referrerBlocked: false, baseStatus: "approved"}).decision, "wait");
  assert.equal(evaluateRelease({nowMs: NOW, config: baseConfig, action: "signup", referred: account("bob"), referrerBlocked: false, baseStatus: "approved"}).decision, "approve");
  assert.equal(evaluateRelease({nowMs: NOW, config: baseConfig, action: "first_watch", referred: account("bob"), referrerBlocked: false, baseStatus: "flagged"}).decision, "wait");
  assert.equal(evaluateRelease({nowMs: NOW, config: baseConfig, action: "first_watch", referred: account("bob"), referrerBlocked: false, baseStatus: "rejected"}).decision, "reject");
  assert.equal(evaluateRelease({nowMs: NOW, config: baseConfig, action: "signup", referred: null, referrerBlocked: false, baseStatus: "approved"}).decision, "reject");
});

test("wallet math never goes negative and tracks lifetime totals", () => {
  const start = {balance: 0, locked: 0, lifetimeEarned: 0, lifetimeRedeemed: 0};
  const earned = nextWallet(start, {amount: 600, lockedDelta: 0, kind: "referral_reward"});
  const held = nextWallet(earned, {amount: -500, lockedDelta: 500, kind: "redemption_hold"});
  const paid = nextWallet(held, {amount: 0, lockedDelta: -500, kind: "redemption_paid"});
  assert.deepEqual(paid, {balance: 100, locked: 0, lifetimeEarned: 600, lifetimeRedeemed: 500});
  assert.throws(() => nextWallet(start, {amount: -1, lockedDelta: 0, kind: "admin_adjustment"}), LedgerError);
  assert.throws(() => nextWallet(start, {amount: 1.5, lockedDelta: 0, kind: "referral_reward"}), LedgerError);
});

test("redemption quote and checks", () => {
  assert.deepEqual(quoteRedemption(baseConfig, 750), {orbs: 700, amount: 7000, currency: "IDR"});
  const input = {orbs: 500, methodId: "dana", accountName: "Budi", accountNumber: "081234567890"};
  const f = {nowMs: NOW, config: baseConfig, balance: 800, accountCreatedAtMs: NOW - 40 * DAY, openRequests: 0, requestsThisMonth: 0, flaggedReferrals: 0};
  assert.deepEqual(checkRedemption(input, f), {ok: true, orbs: 500, amount: 5000, currency: "IDR", flags: []});
  assert.deepEqual(checkRedemption({...input, orbs: 550}, f), {ok: false, reason: "amount_not_multiple_of_rate"});
  assert.deepEqual(checkRedemption({...input, orbs: 400}, f), {ok: false, reason: "below_minimum"});
  assert.deepEqual(checkRedemption({...input, orbs: 900}, f), {ok: false, reason: "insufficient_balance"});
  assert.deepEqual(checkRedemption({...input, accountNumber: "12"}, f), {ok: false, reason: "invalid_account_number"});
  assert.deepEqual(checkRedemption(input, {...f, openRequests: 1}), {ok: false, reason: "open_request_exists"});
  assert.deepEqual(checkRedemption(input, {...f, requestsThisMonth: 2}), {ok: false, reason: "monthly_limit"});
  const flagged = checkRedemption(input, {...f, flaggedReferrals: 1});
  assert.ok(flagged.ok && flagged.flags.includes("referrals_under_review"));
});

test("redemption status machine", () => {
  assert.equal(redemptionTransition("pending_review", "approve"), "approved");
  assert.equal(redemptionTransition("approved", "mark_paid"), "paid");
  assert.equal(redemptionTransition("pending_review", "mark_paid"), null);
  assert.equal(redemptionTransition("paid", "reject"), null);
  assert.equal(redemptionTransition("approved", "cancel"), null);
});

test("catalog parsing drops invalid tiers and sorts", () => {
  const c = parseCatalog({
    tiers: [
      {id: "gold", name: "Gold", price: 50000, sort: 2},
      {id: "bad tier", price: 1},
      {id: "free", price: 0},
      {id: "silver", name: "Silver", price: 20000, sort: 1},
    ],
  });
  assert.deepEqual(c.tiers.map((t) => t.id), ["silver", "gold"]);
});

test("duplicate tier IDs cannot select an ambiguous price or duration", () => {
  const c = parseCatalog({gateway: "axiom", tiers: [
    {id: "weekly", price: 3000}, {id: "weekly", price: 5000}, {id: "monthly", price: 8000},
  ]});
  assert.deepEqual(c.tiers.map(t => t.id), ["monthly"]);
});

test("subscription quotes bind prepaid terms and grants independently of display order", () => {
  const parsed = parseCatalog({tiers: [
    {id: "week", price: 8000, durationDays: 7, grants: {watchQuotaBonus: 10}},
    {id: "zero", price: 8000, durationDays: 0},
    {id: "misleading", price: 8000, period: "lifetime", durationDays: 5},
  ]});
  assert.deepEqual(parsed.tiers.map(t => t.id), ["week"]);
  const tier = parsed.tiers[0];
  const quote = tierQuoteId(tier);
  assert.equal(tierQuoteId({...tier, sort: 42, highlight: true}), quote);
  assert.notEqual(tierQuoteId({...tier, durationDays: 3}), quote);
  assert.notEqual(tierQuoteId({...tier, grants: {...tier.grants!, watchQuotaBonus: 5}}), quote);
});

test("payment transitions are idempotent", () => {
  assert.equal(paymentTransition("pending", "paid"), true);
  assert.equal(paymentTransition("paid", "paid"), false);
  assert.equal(paymentTransition("expired", "paid"), true);
  assert.equal(paymentTransition("paid", "expired"), false);
  assert.equal(paymentTransition("refunded", "paid"), false);
});

test("entitlement extension stacks only for the same tier", () => {
  const tier = parseCatalog({tiers: [{id: "gold", price: 1, durationDays: 30}]}).tiers[0];
  const first = extendEntitlement({tierId: null, activeUntilMs: null, lifetime: false}, tier, NOW);
  assert.equal(first.activeUntilMs, NOW + 30 * DAY);
  const second = extendEntitlement(first, tier, NOW + DAY);
  assert.equal(second.activeUntilMs, NOW + 60 * DAY);
});

test("subscription access honors flag and testers", () => {
  const off = {enabled: false, testerIds: ["uid-me", "Me@Mail.com"], testerRoles: ["founder"]};
  assert.deepEqual(hasSubscriptionAccess(off, "someone", null, "member"), {visible: false, tester: false});
  assert.equal(hasSubscriptionAccess(off, "uid-me", null, "member").visible, true);
  assert.equal(hasSubscriptionAccess(off, "x", "me@mail.com", "member").tester, true);
  assert.equal(hasSubscriptionAccess(off, "x", null, "founder").tester, true);
  assert.equal(hasSubscriptionAccess({...off, enabled: true}, "someone", null, "member").visible, true);
  assert.deepEqual(parseJsonList("[\"a\", \" b \"]"), ["a", "b"]);
  assert.deepEqual(parseJsonList("a, b"), ["a", "b"]);
});

test("tier grants control quota and early access only while entitlement is active", () => {
  const tier = parseCatalog({tiers: [{
    id: "early", price: 10000, durationDays: 30,
    grants: {watchQuotaBonus: 4, subscriberRole: "early_access", badgeIds: ["EARLY_ACCESS"], featureIds: ["early_access"]},
  }]}).tiers[0];
  const active = deriveGrantsForEntitlement(6, {tierId: tier.id, activeUntilMs: NOW + DAY, lifetime: false}, tier, NOW);
  assert.equal(active.effectiveWatchQuotaLimit, 10);
  assert.equal(active.subscriberRole, "early_access");
  assert.deepEqual(active.badgeIds, ["EARLY_ACCESS"]);
  assert.deepEqual(active.featureIds, ["early_access"]);
  const expired = deriveGrantsForEntitlement(6, {tierId: tier.id, activeUntilMs: NOW - 1, lifetime: false}, tier, NOW);
  assert.equal(expired.effectiveWatchQuotaLimit, 6);
  assert.deepEqual(expired.featureIds, []);
});

