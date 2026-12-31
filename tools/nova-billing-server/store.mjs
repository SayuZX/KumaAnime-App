import { createHash, randomBytes } from "node:crypto";
import { readFileSync, statSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import { OrderRejected } from "./axiomClient.mjs";

const DAY_MS = 86_400_000;
const LOCK_MS = 60_000;
const CHECK_INTERVAL_MS = 8_000;
const LATE_WINDOW_MS = 2 * DAY_MS;
const JAKARTA_OFFSET_MS = 7 * 3600_000;
const DEFAULT_GUEST_QUOTA = 3;
const DEFAULT_LOGGED_IN_QUOTA = 6;
const XP_PER_EPISODE = 5;
const ORBS_PER_EPISODE = 5;

const TRANSITIONS = {
  pending: ["paid", "failed", "expired", "cancelled"],
  expired: ["paid"],
  cancelled: ["paid"],
  failed: ["paid"],
};

export class ApiError extends Error {
  constructor(code, reason, status = 400) {
    super(reason);
    this.code = code;
    this.reason = reason;
    this.status = status;
  }
}

function sha256(value) {
  return createHash("sha256").update(value).digest("hex");
}

function asNonNegInt(value, fallback = 0) {
  return typeof value === "number" && Number.isSafeInteger(value) && value >= 0 ? value : fallback;
}

function asStringList(value) {
  if (!Array.isArray(value)) return [];
  return value.filter((x) => typeof x === "string" && x.trim().length > 0).map((x) => x.trim());
}

function paymentTransition(from, to) {
  return from !== to && (TRANSITIONS[from] ?? []).includes(to);
}

// Use explicit field order: a stored snapshot may have been reserialized.
function tierQuoteId(tier) {
  const g = tier.grants ?? {};
  return sha256(JSON.stringify([
    tier.id, tier.name, tier.price, tier.period, tier.durationDays, tier.entitlement, tier.benefits,
    g.watchQuotaLimit ?? null, g.watchQuotaBonus ?? 0, g.subscriberRole || null, g.badgeIds ?? [], g.featureIds ?? [],
  ]));
}

function invoiceQuoteId(row) {
  const tier = JSON.parse(row.tier_snapshot_json);
  return tier.quoteId ?? tierQuoteId(tier);
}

function parseCatalog(raw) {
  if (!raw || typeof raw !== "object") {
    return { gateway: "axiom", currency: "IDR", checkoutTtlMinutes: 15, headline: "Nova Premium", freeBenefits: [], tiers: [] };
  }
  const gateway = raw.gateway === "axiom" ? "axiom" : "";
  const currency = raw.currency === "IDR" ? "IDR" : "";
  const ttl = Number.isSafeInteger(raw.checkoutTtlMinutes) && raw.checkoutTtlMinutes >= 5 && raw.checkoutTtlMinutes <= 120
    ? raw.checkoutTtlMinutes : 15;
  const seen = new Set();
  const duplicates = new Set();
  const tiers = [];
  for (const item of Array.isArray(raw.tiers) ? raw.tiers : []) {
    if (!item || typeof item !== "object") continue;
    const id = typeof item.id === "string" ? item.id.trim() : "";
    if (!/^[A-Za-z0-9_-]{1,40}$/.test(id)) continue;
    const price = item.price;
    const period = typeof item.period === "string" ? item.period : "monthly";
    const durationDays = item.durationDays;
    if (!Number.isSafeInteger(price) || price < 1 || price > 10_000_000) continue;
    const validDur = period === "lifetime" ? durationDays === 0 : (Number.isSafeInteger(durationDays) && durationDays >= 1 && durationDays <= 3650);
    if (!validDur) continue;
    if (seen.has(id)) {
      duplicates.add(id);
      continue;
    }
    seen.add(id);
    const grants = item.grants && typeof item.grants === "object" ? item.grants : {};
    const limit = typeof grants.watchQuotaLimit === "number" && Number.isSafeInteger(grants.watchQuotaLimit) && grants.watchQuotaLimit >= 0
      ? grants.watchQuotaLimit : null;
    const tier = {
      id,
      name: typeof item.name === "string" ? item.name.trim() : id,
      description: typeof item.description === "string" ? item.description.trim() : "",
      price,
      period,
      durationDays,
      entitlement: typeof item.entitlement === "string" ? item.entitlement.trim() : id,
      active: item.active !== false,
      sort: Number.isSafeInteger(item.sort) ? item.sort : 100,
      highlight: item.highlight === true,
      benefits: asStringList(item.benefits),
      grants: {
        watchQuotaLimit: limit,
        watchQuotaBonus: asNonNegInt(grants.watchQuotaBonus, 0),
        subscriberRole: typeof grants.subscriberRole === "string" ? grants.subscriberRole.trim() : "",
        badgeIds: asStringList(grants.badgeIds),
        featureIds: asStringList(grants.featureIds),
      },
    };
    tier.quoteId = tierQuoteId(tier);
    tiers.push(tier);
  }
  tiers.sort((a, b) => a.sort - b.sort || a.price - b.price);
  return {
    gateway,
    currency,
    checkoutTtlMinutes: ttl,
    headline: typeof raw.headline === "string" ? raw.headline.trim() : "Nova Premium",
    freeBenefits: asStringList(raw.freeBenefits),
    tiers: duplicates.size ? tiers.filter((tier) => !duplicates.has(tier.id)) : tiers,
  };
}

function jakartaDayKey(nowMs) {
  const shifted = new Date(nowMs + JAKARTA_OFFSET_MS);
  const y = shifted.getUTCFullYear();
  const m = String(shifted.getUTCMonth() + 1).padStart(2, "0");
  const d = String(shifted.getUTCDate()).padStart(2, "0");
  return `${y}-${m}-${d}`;
}

function jakartaDayResetMs(nowMs) {
  const shifted = nowMs + JAKARTA_OFFSET_MS;
  const nextMidnight = (Math.floor(shifted / DAY_MS) + 1) * DAY_MS;
  return nextMidnight - JAKARTA_OFFSET_MS;
}

function deviceQuotaLimit(userLimit) {
  return userLimit === 0 ? 0 : Math.max(userLimit, 6);
}

function isUsableDeviceHash(hash) {
  return typeof hash === "string" && /^[a-fA-F0-9_-]{16,128}$/.test(hash);
}

function resolveMembership(row, now) {
  if (!row?.tierId || row.sandbox) return null;
  if (row.lifetime === true || (typeof row.activeUntil === "number" && row.activeUntil > now)) return row;
  const next = row.next;
  if (next?.tierId && !next.sandbox && (next.lifetime === true || (typeof next.activeUntil === "number" && next.activeUntil > now))) {
    return next;
  }
  return null;
}

function membershipView(row, now) {
  const active = resolveMembership(row, now);
  return {
    active: !!active,
    tierId: active?.tierId ?? "",
    tierName: active?.tierName ?? "",
    activeUntil: active?.activeUntil ?? null,
    lifetime: active?.lifetime === true,
    subscriberRole: active?.subscriberRole ?? null,
    badgeIds: Array.isArray(active?.badgeIds) ? active.badgeIds : [],
    featureIds: Array.isArray(active?.featureIds) ? active.featureIds : [],
    watchQuotaLimit: typeof active?.watchQuotaLimit === "number" ? active.watchQuotaLimit : DEFAULT_LOGGED_IN_QUOTA,
    nextTierName: active?.next?.tierName ?? "",
    nextActiveUntil: active?.next?.activeUntil ?? null,
    supporter: row?.supporter === true,
    totalDonated: asNonNegInt(row?.totalDonated, 0),
  };
}

function axiomInvoice(row) {
  return row.gateway === "axiom" && row.method === "qris" && row.kind === "subscription" && row.currency === "IDR";
}

function invoiceView(row, showInstructions, now) {
  const payload = row.payload_json ? JSON.parse(row.payload_json) : {};
  const visible =
    showInstructions && axiomInvoice(row) &&
    row.status === "pending" && !row.issue &&
    row.expires_at > now &&
    typeof payload?.qrString === "string";
  return {
    id: row.id,
    kind: row.kind,
    tierId: row.tier_id,
    ...(axiomInvoice(row) && { quoteId: invoiceQuoteId(row) }),
    label: row.label,
    amount: row.amount,
    fee: 0,
    currency: row.currency,
    gateway: row.gateway,
    method: row.method,
    status: row.status,
    entitlementApplied: row.entitlement_applied === 1,
    requestId: row.request_id ?? null,
    createdAt: row.created_at,
    paidAt: row.paid_at ?? null,
    expiresAt: row.expires_at,
    history: row.history_json ? JSON.parse(row.history_json) : [],
    activeFrom: row.active_from ?? null,
    activeUntil: row.active_until ?? null,
    lifetime: row.lifetime === 1,
    ...(row.issue && {issue: row.issue}),
    payload: visible ? { qrString: payload.qrString, merchantName: payload.merchantName } : {},
  };
}

export function createBillingStore({ dbPath, catalogPath, axiom, logger = console }) {
  const db = new DatabaseSync(dbPath);
  db.exec(`
    PRAGMA journal_mode = WAL;
    PRAGMA synchronous = NORMAL;
    PRAGMA foreign_keys = ON;
    PRAGMA busy_timeout = 5000;

    CREATE TABLE IF NOT EXISTS entitlements (
      uid TEXT PRIMARY KEY,
      data_json TEXT NOT NULL,
      transition_at INTEGER,
      updated_at INTEGER NOT NULL
    );
    CREATE INDEX IF NOT EXISTS idx_entitlements_transition ON entitlements(transition_at) WHERE transition_at IS NOT NULL;

    CREATE TABLE IF NOT EXISTS billing_accounts (
      uid TEXT PRIMARY KEY,
      open_tx_id TEXT,
      attempts_json TEXT NOT NULL DEFAULT '[]',
      updated_at INTEGER NOT NULL
    );

    CREATE TABLE IF NOT EXISTS payment_transactions (
      id TEXT PRIMARY KEY,
      uid TEXT NOT NULL,
      request_id TEXT NOT NULL,
      kind TEXT NOT NULL,
      tier_id TEXT NOT NULL,
      tier_snapshot_json TEXT NOT NULL,
      label TEXT NOT NULL,
      amount INTEGER NOT NULL,
      currency TEXT NOT NULL,
      period TEXT NOT NULL,
      duration_days INTEGER NOT NULL,
      entitlement TEXT NOT NULL,
      method TEXT NOT NULL,
      gateway TEXT NOT NULL,
      status TEXT NOT NULL,
      entitlement_applied INTEGER NOT NULL DEFAULT 0,
      provider_ref TEXT,
      provider_order_id TEXT,
      payload_json TEXT,
      history_json TEXT NOT NULL,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL,
      paid_at INTEGER,
      expires_at INTEGER NOT NULL,
      active_from INTEGER,
      active_until INTEGER,
      lifetime INTEGER NOT NULL DEFAULT 0,
      next_check_at INTEGER,
      failures INTEGER NOT NULL DEFAULT 0
    );
    CREATE INDEX IF NOT EXISTS idx_tx_uid_created ON payment_transactions(uid, created_at DESC, id DESC);
    CREATE INDEX IF NOT EXISTS idx_tx_next_check ON payment_transactions(next_check_at) WHERE next_check_at IS NOT NULL;
    CREATE INDEX IF NOT EXISTS idx_tx_ref ON payment_transactions(gateway, provider_ref) WHERE provider_ref IS NOT NULL;
    CREATE INDEX IF NOT EXISTS idx_tx_order ON payment_transactions(gateway, provider_order_id) WHERE provider_order_id IS NOT NULL;

    CREATE TABLE IF NOT EXISTS payment_claims (
      claim_key TEXT PRIMARY KEY,
      transaction_id TEXT NOT NULL UNIQUE,
      uid TEXT NOT NULL,
      provider_ref TEXT NOT NULL,
      created_at INTEGER NOT NULL,
      receipt_key TEXT
    );

    CREATE TABLE IF NOT EXISTS audit_log (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      category TEXT NOT NULL,
      action TEXT NOT NULL,
      actor_uid TEXT,
      subject_uid TEXT,
      ref_id TEXT,
      from_status TEXT,
      to_status TEXT,
      metadata_json TEXT,
      created_at INTEGER NOT NULL
    );

    CREATE TABLE IF NOT EXISTS rate_limits (
      bucket_key TEXT PRIMARY KEY,
      hits INTEGER NOT NULL,
      expires_at INTEGER NOT NULL
    );

    CREATE TABLE IF NOT EXISTS watch_daily_usage (
      doc_id TEXT PRIMARY KEY,
      used INTEGER NOT NULL DEFAULT 0,
      updated_at INTEGER NOT NULL
    );

    CREATE TABLE IF NOT EXISTS watch_sessions (
      id TEXT PRIMARY KEY,
      uid TEXT NOT NULL,
      content_id TEXT NOT NULL,
      content_kind TEXT NOT NULL,
      episode_index INTEGER NOT NULL,
      total_duration_ms INTEGER NOT NULL,
      played_ms INTEGER NOT NULL DEFAULT 0,
      last_position_ms INTEGER NOT NULL DEFAULT 0,
      last_heartbeat_at INTEGER NOT NULL,
      completed INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL
    );

    CREATE TABLE IF NOT EXISTS watch_rewards (
      doc_id TEXT PRIMARY KEY,
      uid TEXT NOT NULL,
      created_at INTEGER NOT NULL
    );
    CREATE TABLE IF NOT EXISTS watch_evidence (
      doc_id TEXT PRIMARY KEY REFERENCES watch_rewards(doc_id),
      kind TEXT NOT NULL CHECK (kind IN ('anime', 'movie'))
    );
    CREATE TABLE IF NOT EXISTS watch_catalog (
      doc_id TEXT PRIMARY KEY REFERENCES watch_rewards(doc_id),
      catalog_hash TEXT NOT NULL,
      episode_index INTEGER NOT NULL
    );
  `);

  withImmediateTx(() => {
    const columns = new Set(db.prepare("PRAGMA table_info(payment_transactions)").all().map((column) => column.name));
    if (!columns.has("issue")) db.exec("ALTER TABLE payment_transactions ADD COLUMN issue TEXT");
    if (!columns.has("replaced_by")) db.exec("ALTER TABLE payment_transactions ADD COLUMN replaced_by TEXT");
    if (!columns.has("payment_observed")) {
      db.exec("ALTER TABLE payment_transactions ADD COLUMN payment_observed INTEGER NOT NULL DEFAULT 0");
    }
    // Existing claims predate receipt IDs; retain their QR claim keys unchanged.
    if (!db.prepare("PRAGMA table_info(payment_claims)").all().some((column) => column.name === "receipt_key")) {
      db.exec("ALTER TABLE payment_claims ADD COLUMN receipt_key TEXT");
    }
    db.exec("CREATE UNIQUE INDEX IF NOT EXISTS idx_claim_receipt ON payment_claims(receipt_key) WHERE receipt_key IS NOT NULL");
  });

  let cachedCatalog = null;
  let cachedCatalogMtime = -1;

  function loadCatalog() {
    const st = statSync(catalogPath);
    if (!cachedCatalog || st.mtimeMs !== cachedCatalogMtime) {
      cachedCatalog = parseCatalog(JSON.parse(readFileSync(catalogPath, "utf8")));
      cachedCatalogMtime = st.mtimeMs;
    }
    return cachedCatalog;
  }

  function withImmediateTx(fn) {
    db.exec("BEGIN IMMEDIATE");
    try {
      const result = fn();
      db.exec("COMMIT");
      return result;
    } catch (err) {
      try {
        db.exec("ROLLBACK");
      } catch {}
      throw err;
    }
  }

  function writeAudit(entry) {
    db.prepare(
      `INSERT INTO audit_log(category, action, actor_uid, subject_uid, ref_id, from_status, to_status, metadata_json, created_at)
       VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?)`
    ).run(
      entry.category,
      entry.action,
      entry.actorUid ?? null,
      entry.subjectUid ?? null,
      entry.refId ?? null,
      entry.fromStatus ?? null,
      entry.toStatus ?? null,
      entry.metadata ? JSON.stringify(entry.metadata) : null,
      Date.now()
    );
  }

  function checkRateLimit(uid, action, maxHits, windowSec) {
    const now = Date.now();
    const bucket = Math.floor(now / (windowSec * 1000));
    const key = sha256(`${uid}:${action}:${bucket}`);
    const hits = withImmediateTx(() => {
      db.prepare("DELETE FROM rate_limits WHERE expires_at < ?").run(now);
      const existing = db.prepare("SELECT hits FROM rate_limits WHERE bucket_key = ?").get(key);
      const next = (existing?.hits ?? 0) + 1;
      db.prepare(
        "INSERT INTO rate_limits(bucket_key, hits, expires_at) VALUES(?, ?, ?) ON CONFLICT(bucket_key) DO UPDATE SET hits = excluded.hits"
      ).run(key, next, now + windowSec * 2000);
      return next;
    });
    if (hits > maxHits) {
      throw new ApiError("resource-exhausted", "rate_limited", 429);
    }
  }

  function readEntitlementRow(uid) {
    const row = db.prepare("SELECT data_json FROM entitlements WHERE uid = ?").get(uid);
    return row ? JSON.parse(row.data_json) : undefined;
  }

  function ownerInvoiceRow(uid, id) {
    if (typeof id !== "string" || !/^[A-Za-z0-9_-]{8,100}$/.test(id)) {
      throw new ApiError("invalid-argument", "invalid_transaction", 400);
    }
    const row = db.prepare("SELECT * FROM payment_transactions WHERE id = ?").get(id);
    if (!row || row.uid !== uid) {
      throw new ApiError("not-found", "transaction_missing", 404);
    }
    return row;
  }

  function historyPage(uid, after) {
    let rows;
    if (after) {
      const anchor = ownerInvoiceRow(uid, after);
      rows = db
        .prepare(
          `SELECT * FROM payment_transactions
           WHERE uid = ? AND (created_at < ? OR (created_at = ? AND id < ?))
           ORDER BY created_at DESC, id DESC LIMIT 51`
        )
        .all(uid, anchor.created_at, anchor.created_at, anchor.id);
    } else {
      rows = db
        .prepare("SELECT * FROM payment_transactions WHERE uid = ? ORDER BY created_at DESC, id DESC LIMIT 51")
        .all(uid);
    }
    const now = Date.now();
    return {
      transactions: rows.slice(0, 50).map((r) => invoiceView(r, true, now)),
      hasMore: rows.length > 50,
    };
  }

  function applyPeriodInTx(uid, txId, tier, currentRow, now) {
    const active = resolveMembership(currentRow, now);
    if (active?.autoRenewEnabled || active?.lifetime || active?.next) {
      throw new Error("membership_conflict");
    }
    const start = typeof active?.activeUntil === "number" ? active.activeUntil : now;
    const lifetime = tier.period === "lifetime";
    const activeUntil = lifetime ? null : start + tier.durationDays * DAY_MS;
    const g = tier.grants ?? {};
    const effectiveLimit = g.watchQuotaLimit === 0 ? 0 : Math.max(
      asNonNegInt(g.watchQuotaLimit), DEFAULT_LOGGED_IN_QUOTA + asNonNegInt(g.watchQuotaBonus)
    );
    const period = {
      tierId: tier.id,
      tierName: tier.name,
      entitlement: tier.entitlement,
      activeUntil,
      lifetime,
      subscriberRole: g.subscriberRole || null,
      badgeIds: Array.isArray(g.badgeIds) ? g.badgeIds : [],
      featureIds: Array.isArray(g.featureIds) ? g.featureIds : [],
      watchQuotaLimit: effectiveLimit,
      lastTransactionId: txId,
      autoRenewEnabled: false,
    };
    const schedule =
      active &&
      (active.tierId !== tier.id ||
        active.watchQuotaLimit !== period.watchQuotaLimit ||
        active.subscriberRole !== period.subscriberRole ||
        JSON.stringify(active.featureIds) !== JSON.stringify(period.featureIds) ||
        JSON.stringify(active.badgeIds) !== JSON.stringify(period.badgeIds));
    const effective = schedule ? active : period;
    const nextData = {
      ...effective,
      uid,
      next: schedule ? period : null,
      supporter: currentRow?.supporter === true,
      totalDonated: asNonNegInt(currentRow?.totalDonated, 0),
      since: currentRow?.since ?? now,
    };
    db.prepare(
      `INSERT INTO entitlements(uid, data_json, transition_at, updated_at) VALUES(?, ?, ?, ?)
       ON CONFLICT(uid) DO UPDATE SET data_json = excluded.data_json, transition_at = excluded.transition_at, updated_at = excluded.updated_at`
    ).run(uid, JSON.stringify(nextData), effective.activeUntil ?? null, now);
    return { activeFrom: start, activeUntil: period.activeUntil, lifetime: period.lifetime };
  }

  function transitionMembership(uid) {
    return withImmediateTx(() => {
      const now = Date.now();
      const row = db.prepare("SELECT data_json, transition_at FROM entitlements WHERE uid = ?").get(uid);
      const data = row ? JSON.parse(row.data_json) : undefined;
      const active = resolveMembership(data, now);
      if (row && typeof row.transition_at === "number" && row.transition_at <= now) {
        const nextData = active
          ? { ...active, uid, next: null, supporter: data?.supporter === true, totalDonated: asNonNegInt(data?.totalDonated, 0), since: data?.since ?? now }
          : {
              uid,
              tierId: null,
              tierName: null,
              entitlement: null,
              lifetime: false,
              activeUntil: null,
              subscriberRole: null,
              badgeIds: [],
              featureIds: [],
              watchQuotaLimit: DEFAULT_LOGGED_IN_QUOTA,
              autoRenewEnabled: false,
              next: null,
              supporter: data?.supporter === true,
              totalDonated: asNonNegInt(data?.totalDonated, 0),
              since: data?.since ?? now,
            };
        db.prepare("UPDATE entitlements SET data_json = ?, transition_at = ?, updated_at = ? WHERE uid = ?").run(
          JSON.stringify(nextData),
          active?.activeUntil ?? null,
          now,
          uid
        );
      }
      return {
        uid, active: !!active, tierId: active?.tierId ?? "",
        lifetime: active?.lifetime === true, activeUntil: active?.activeUntil ?? null,
        serverTimeMs: now,
      };
    });
  }

  function reserveInvoice(uid, choice, id, unavailable) {
    return withImmediateTx(() => {
      const existing = db.prepare("SELECT * FROM payment_transactions WHERE id = ?").get(id);
      if (existing) {
        if (
          existing.uid !== uid ||
          !axiomInvoice(existing) ||
          existing.tier_id !== choice.tierId ||
          existing.amount !== choice.expectedPrice ||
          (choice.expectedQuoteId && choice.expectedQuoteId !== invoiceQuoteId(existing))
        ) {
          throw new ApiError("already-exists", "idempotency_conflict", 409);
        }
        return { id, fresh: false };
      }

      const sourceId = choice.replacesTransactionId;
      if (sourceId) {
        const source = ownerInvoiceRow(uid, sourceId);
        if (!axiomInvoice(source) || source.tier_id !== choice.tierId || source.amount !== choice.expectedPrice ||
            invoiceQuoteId(source) !== choice.expectedQuoteId) {
          throw new ApiError('failed-precondition', 'price_changed', 409);
        }
        if (source.status === 'paid') return {id: sourceId, fresh: false};
        if (source.status !== 'expired' || source.payment_observed) {
          throw new ApiError('failed-precondition', 'payment_unverified', 409);
        }
        if (source.replaced_by) return {id: source.replaced_by, fresh: false};
      }
      const catalog = loadCatalog();
      const tier = catalog.tiers.find((t) => t.id === choice.tierId);
      if (!tier?.active) throw new ApiError("invalid-argument", "unknown_tier", 400);
      if (tier.price !== choice.expectedPrice || (choice.expectedQuoteId && choice.expectedQuoteId !== tier.quoteId)) {
        throw new ApiError("failed-precondition", "price_changed", 409);
      }
      if (catalog.gateway !== "axiom" || catalog.currency !== "IDR" || !axiom.configured || unavailable) {
        throw new ApiError("failed-precondition", unavailable || "gateway_unavailable", 503);
      }

      const now = Date.now();
      const active = resolveMembership(readEntitlementRow(uid), now);
      if (active?.lifetime || active?.next || active?.autoRenewEnabled) {
        throw new ApiError("failed-precondition", "plan_change_unavailable", 409);
      }

      const account = db.prepare("SELECT open_tx_id, attempts_json FROM billing_accounts WHERE uid = ?").get(uid);
      if (account?.open_tx_id) {
        const prior = db.prepare("SELECT status FROM payment_transactions WHERE id = ?").get(account.open_tx_id);
        if (prior?.status === "pending") {
          throw new ApiError("failed-precondition", "payment_in_progress", 409);
        }
      }
      const attempts = (account?.attempts_json ? JSON.parse(account.attempts_json) : []).filter((t) => t > now - 3600_000);
      if (attempts.length >= 10) {
        throw new ApiError("resource-exhausted", "checkout_rate_limited", 429);
      }
      attempts.push(now);

      if (sourceId) {
        db.prepare('UPDATE payment_transactions SET replaced_by = ? WHERE id = ?').run(id, sourceId);
      }
      const expiresAt = now + catalog.checkoutTtlMinutes * 60_000;
      db.prepare(
        `INSERT INTO billing_accounts(uid, open_tx_id, attempts_json, updated_at) VALUES(?, ?, ?, ?)
         ON CONFLICT(uid) DO UPDATE SET open_tx_id = excluded.open_tx_id, attempts_json = excluded.attempts_json, updated_at = excluded.updated_at`
      ).run(uid, id, JSON.stringify(attempts), now);

      db.prepare(
        `INSERT INTO payment_transactions(
          id, uid, request_id, kind, tier_id, tier_snapshot_json, label, amount, currency,
          period, duration_days, entitlement, method, gateway, status, entitlement_applied,
          history_json, created_at, updated_at, expires_at, next_check_at, failures
        ) VALUES(?, ?, ?, 'subscription', ?, ?, ?, ?, 'IDR', ?, ?, ?, 'qris', 'axiom', 'pending', 0, ?, ?, ?, ?, ?, 0)`
      ).run(
        id,
        uid,
        choice.requestId,
        tier.id,
        JSON.stringify(tier),
        tier.name,
        tier.price,
        tier.period,
        tier.durationDays,
        tier.entitlement,
        JSON.stringify([{ status: "pending", at: now, actorType: "user", actorUid: uid }]),
        now,
        now,
        expiresAt,
        now + LOCK_MS
      );

      writeAudit({
        category: "payment",
        action: "checkout_reserved",
        actorUid: uid,
        subjectUid: uid,
        refId: id,
        toStatus: "pending",
        metadata: { tierId: tier.id, gateway: "axiom" },
      });
      return { id, fresh: true };
    });
  }

  function commitObservation(id, result, cancelledBy = null) {
    return withImmediateTx(() => {
      const row = db.prepare("SELECT * FROM payment_transactions WHERE id = ?").get(id);
      if (!row || !Object.hasOwn(TRANSITIONS, row.status)) return;
      if (!result && (row.provider_ref || row.status !== "pending")) return;
      const now = Date.now();
      const expires = result ? Math.min(result.expiresAtMs, row.expires_at) : row.expires_at;
      const status = result?.status ?? "failed";
      if (
        result &&
        ((row.provider_ref && row.provider_ref !== result.providerRef) ||
          (row.provider_order_id && row.provider_order_id !== result.providerOrderId))
      ) {
        throw new Error("binding_changed");
      }
      if (result && (!row.provider_ref || status === "paid")) {
        const taken = db.prepare(
          `SELECT 1 FROM payment_transactions WHERE gateway = 'axiom' AND id <> ?
           AND (provider_ref = ? OR provider_order_id = ?) LIMIT 1`
        ).get(id, result.providerRef, result.providerOrderId);
        if (taken) throw new Error("duplicate_provider_binding");
      }
      const changed = paymentTransition(row.status, status);
      const nextStatus = changed ? status : row.status;
      const terminal = nextStatus !== "pending";
      let nextCheckAt = terminal ? null : Math.min(now + CHECK_INTERVAL_MS, expires > now ? expires : Infinity);
      let providerRef = row.provider_ref;
      let providerOrderId = row.provider_order_id;
      let payloadJson = row.payload_json;
      if (result) {
        providerRef = result.providerRef;
        providerOrderId = result.providerOrderId;
        if (!terminal && result.payload) {
          const prevPayload = payloadJson ? JSON.parse(payloadJson) : {};
          payloadJson = JSON.stringify({ ...prevPayload, ...result.payload });
        }
        if (terminal && status !== "paid" && now < expires + LATE_WINDOW_MS) {
          nextCheckAt = now + (changed ? 60_000 : 3600_000);
        }
      }
      if (terminal || row.payment_observed) payloadJson = null;

      const history = row.history_json ? JSON.parse(row.history_json) : [];
      let entitlementApplied = row.entitlement_applied;
      let paidAt = row.paid_at;
      let activeFrom = row.active_from;
      let activeUntil = row.active_until;
      let lifetime = row.lifetime;

      if (changed) {
        if (status === "paid" && result) {
          if (row.entitlement_applied || !result.providerTransactionId) throw new Error("invalid_payment_claim");
          const claimKey = sha256(JSON.stringify(["axiom", false, result.providerRef]));
          const receiptKey = sha256(JSON.stringify(["axiom", result.providerTransactionId]));
          const claim = db.prepare(
            `INSERT INTO payment_claims(claim_key, transaction_id, uid, provider_ref, created_at, receipt_key)
             VALUES(?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING`
          ).run(claimKey, id, row.uid, result.providerRef, now, receiptKey);
          if (!claim.changes) throw new Error("duplicate_payment_claim");
          const period = applyPeriodInTx(row.uid, id, JSON.parse(row.tier_snapshot_json), readEntitlementRow(row.uid), now);
          entitlementApplied = 1;
          paidAt = now;
          activeFrom = period.activeFrom;
          activeUntil = period.activeUntil;
          lifetime = period.lifetime ? 1 : 0;
        }
        const byOwner = status === 'cancelled' && cancelledBy === row.uid;
        const actorUid = byOwner ? cancelledBy : 'axiom';
        history.push({ status, at: now, actorType: byOwner ? 'user' : 'system', actorUid });
        writeAudit({
          category: "payment",
          action: "payment_status_changed",
          actorUid,
          subjectUid: row.uid,
          refId: id,
          fromStatus: row.status,
          toStatus: status,
          metadata: { providerRef },
        });
      }

      if (terminal) {
        db.prepare("UPDATE billing_accounts SET open_tx_id = NULL, updated_at = ? WHERE uid = ? AND open_tx_id = ?").run(
          now,
          row.uid,
          id
        );
      }

      db.prepare(
        `UPDATE payment_transactions
         SET status = ?, entitlement_applied = ?, provider_ref = ?, provider_order_id = ?,
             payload_json = ?, history_json = ?, updated_at = ?, paid_at = ?, expires_at = ?,
             active_from = ?, active_until = ?, lifetime = ?, next_check_at = ?, failures = 0, issue = ?
         WHERE id = ?`
      ).run(
        nextStatus,
        entitlementApplied,
        providerRef,
        providerOrderId,
        payloadJson,
        JSON.stringify(history),
        now,
        paidAt,
        expires,
        activeFrom,
        activeUntil,
        lifetime,
        nextCheckAt,
        !terminal && row.payment_observed ? 'payment_unverified' : null,
        id
      );
    });
  }

  function deferCheck(id, code, paymentObserved = false) {
    withImmediateTx(() => {
      const row = db.prepare("SELECT status, failures, expires_at FROM payment_transactions WHERE id = ?").get(id);
      if (!row || !Object.hasOwn(TRANSITIONS, row.status)) return;
      const now = Date.now();
      const failures = row.failures + 1;
      const delay = Math.min(3600_000, CHECK_INTERVAL_MS * 2 ** Math.min(failures, 9));
      const nextCheckAt = row.status !== 'pending' && now >= row.expires_at + LATE_WINDOW_MS && !paymentObserved
        ? null : now + delay;
      const issue = code === 'gateway_unavailable' || code === 'payment_rejected' ? 'gateway_unavailable' : 'payment_unverified';
      // A verified transfer can outlive a failed local commit. Never invite another payment during retry.
      db.prepare(`UPDATE payment_transactions SET failures = ?, next_check_at = ?, updated_at = ?,
        issue = CASE WHEN status = 'pending' THEN ? ELSE NULL END,
        payment_observed = payment_observed OR ?, payload_json = CASE WHEN ? THEN NULL ELSE payload_json END WHERE id = ?`).run(
        failures, nextCheckAt, now, issue, Number(paymentObserved), Number(paymentObserved), id
      );
      logger.warn?.(`billing_reconciliation_deferred code=${issue} failures=${failures}`);
    });
  }

  function orderFromRow(row) {
    return {
      id: row.id,
      amount: row.amount,
      expiresAtMs: row.expires_at,
      providerRef: row.provider_ref ?? undefined,
      providerOrderId: row.provider_order_id ?? undefined,
      recoverInstructions: row.status === 'pending' && !row.payment_observed && !row.payload_json,
    };
  }

  async function issueInvoice(id) {
    const row = db.prepare("SELECT * FROM payment_transactions WHERE id = ?").get(id);
    if (!row || row.status !== "pending" || row.provider_ref) return;
    try {
      const result = await axiom.createOrder(orderFromRow(row));
      // Only a separate authenticated status check can settle a reservation.
      commitObservation(id, { ...result, status: 'pending' });
    } catch (error) {
      if (error instanceof OrderRejected) commitObservation(id, null);
      else deferCheck(id, error instanceof Error ? error.message : "issue_failed");
    }
  }

  async function reconcileInvoice(id) {
    const claimed = withImmediateTx(() => {
      const row = db.prepare("SELECT * FROM payment_transactions WHERE id = ?").get(id);
      const now = Date.now();
      if (!row || row.next_check_at === null || row.next_check_at > now) return null;
      if (!axiomInvoice(row) || !Object.hasOwn(TRANSITIONS, row.status)) {
        db.prepare("UPDATE payment_transactions SET next_check_at = NULL WHERE id = ?").run(id);
        return null;
      }
      db.prepare("UPDATE payment_transactions SET next_check_at = ? WHERE id = ?").run(now + LOCK_MS, id);
      return row;
    });
    if (!claimed) return;
    let result;
    try {
      result = await axiom.checkOrder(orderFromRow(claimed));
      commitObservation(id, result);
    } catch (error) {
      if (error instanceof OrderRejected && !claimed.provider_ref && Date.now() >= claimed.expires_at + 300_000) {
        commitObservation(id, null);
      } else {
        deferCheck(id, error instanceof Error ? error.message : "reconcile_failed", result?.status === "paid");
      }
    }
  }

  // Signed callbacks are hints. AXIOM must independently confirm the order,
  // QR reference, payer transaction and amount before the atomic ledger claim.
  const settling = new Map();
  async function receiveSettlement(tx) {
    const row = db.prepare(`SELECT * FROM payment_transactions WHERE gateway = 'axiom' AND provider_order_id = ?`).get(tx.order_id);
    // The merchant also processes non-Nova sales. Unbound Nova reservations
    // are recovered by request ID, never matched on price or payer identity.
    if (!row || !axiomInvoice(row)) return;
    if (row.amount !== tx.amount) throw new ApiError('invalid-argument', 'amount_mismatch', 409);
    const receipt = sha256(JSON.stringify(['axiom', tx.id]));
    if (row.status === 'paid') {
      const claim = db.prepare('SELECT receipt_key FROM payment_claims WHERE transaction_id = ?').get(row.id);
      if (!claim || (claim.receipt_key && claim.receipt_key !== receipt)) {
        throw new ApiError('already-exists', 'receipt_mismatch', 409);
      }
      return;
    }
    if (!Object.hasOwn(TRANSITIONS, row.status)) return;
    const pending = settling.get(row.id);
    if (pending) {
      if (pending.receipt !== receipt) throw new ApiError('already-exists', 'receipt_mismatch', 409);
      return pending.promise;
    }
    const promise = verifySettlement(row, tx).finally(() => settling.delete(row.id));
    settling.set(row.id, {receipt, promise});
    return promise;
  }

  async function verifySettlement(row, tx) {
    db.prepare(`UPDATE payment_transactions SET issue='payment_unverified', payment_observed=1, payload_json=NULL,
      next_check_at=? WHERE id=? AND status <> 'paid'`).run(Date.now() + LOCK_MS, row.id);
    try {
      const result = await axiom.checkOrder({...orderFromRow(row), recoverInstructions: false});
      if (result.status !== 'paid' || result.providerTransactionId !== tx.id) throw new Error('payment_unverified');
      commitObservation(row.id, result);
    } catch (error) {
      deferCheck(row.id, error.message, true);
      throw new ApiError('unavailable', 'payment_unverified', 503);
    }
  }

  const cancelling = new Map();
  async function cancelInvoice(caller, data) {
    checkRateLimit(caller.uid, 'cancel', 10, 60);
    const id = data?.transactionId;
    const row = ownerInvoiceRow(caller.uid, id);
    if (!axiomInvoice(row)) throw new ApiError('invalid-argument', 'invalid_transaction');
    if (row.status === 'pending') {
      if (settling.has(id)) await settling.get(id).promise;
      else if (cancelling.has(id)) await cancelling.get(id);
      else {
        const attempt = cancelPending(row).finally(() => cancelling.delete(id));
        cancelling.set(id, attempt);
        await attempt;
      }
    }
    const serverTimeMs = Date.now();
    return {transaction: invoiceView(ownerInvoiceRow(caller.uid, id), true, serverTimeMs), serverTimeMs};
  }

  async function cancelPending(row) {
    if (!row.provider_ref || !row.provider_order_id) {
      await reconcileInvoice(row.id);
      row = ownerInvoiceRow(row.uid, row.id);
      if (row.status !== 'pending') return;
      if (!row.provider_ref || !row.provider_order_id) throw new ApiError('unavailable', 'payment_unverified', 503);
    }
    db.prepare(`UPDATE payment_transactions SET issue='payment_unverified', next_check_at=?
      WHERE id=? AND status='pending'`).run(Date.now() + LOCK_MS, row.id);
    let result;
    try {
      result = await axiom.cancelOrder(orderFromRow(row));
      commitObservation(row.id, result, row.uid);
    } catch (error) {
      if (ownerInvoiceRow(row.uid, row.id).status === 'paid') return;
      deferCheck(row.id, error.message, result?.status === 'paid');
      throw new ApiError('unavailable', 'payment_unverified', 503);
    }
  }

  async function reconcileBatch() {
    const now = Date.now();
    const expiredMemberships = db
      .prepare("SELECT uid FROM entitlements WHERE transition_at IS NOT NULL AND transition_at <= ? ORDER BY transition_at LIMIT 100")
      .all(now);
    for (const m of expiredMemberships) {
      try {
        transitionMembership(m.uid);
      } catch (e) {
        logger.error?.(`transition_failed uid=${m.uid} err=${e?.message}`);
      }
    }
    const dueInvoices = db
      .prepare("SELECT id FROM payment_transactions WHERE next_check_at IS NOT NULL AND next_check_at <= ? ORDER BY next_check_at LIMIT 60")
      .all(now);
    for (const inv of dueInvoices) {
      try {
        await reconcileInvoice(inv.id);
      } catch (e) {
        logger.error?.(`reconcile_failed id=${inv.id} err=${e?.message}`);
      }
    }
    return { memberships: expiredMemberships.length, invoices: dueInvoices.length };
  }

  function quotaFor(caller, now) {
    if (caller.anonymous) return { limit: DEFAULT_GUEST_QUOTA, membership: null };
    const active = resolveMembership(readEntitlementRow(caller.uid), now);
    const limit = active && typeof active.watchQuotaLimit === "number" ? active.watchQuotaLimit : DEFAULT_LOGGED_IN_QUOTA;
    return { limit, membership: active };
  }

  return {
    close() {
      db.close();
    },

    receiveSettlement,
    cancelInvoice,
    async getState(caller) {
      checkRateLimit(caller.uid, "state", 60, 60);
      const catalog = loadCatalog();
      const unavailable = catalog.gateway === 'axiom' && catalog.currency === 'IDR' && axiom.configured
        ? await axiom.availability() : 'gateway_unavailable';
      const serverTimeMs = Date.now();
      const entitlement = membershipView(readEntitlementRow(caller.uid), serverTimeMs);
      const page = historyPage(caller.uid);
      return {
        serverTimeMs,
        access: { visible: true, tester: false },
        ...page,
        entitlement,
        catalog: {
          currency: catalog.currency,
          gateway: "axiom",
          methods: unavailable ? [] : ['qris'],
          ...(unavailable && {unavailableReason: unavailable}),
          freeBenefits: catalog.freeBenefits,
          headline: catalog.headline,
          tiers: catalog.tiers.filter((t) => t.active),
        },
      };
    },

    async checkout(caller, data) {
      checkRateLimit(caller.uid, "checkout", 20, 60);
      const allowedKeys = new Set(["kind", "requestId", "expectedGateway", "expectedPrice", "expectedQuoteId", "replacesTransactionId", "tierId", "method"]);
      if (
        !data ||
        typeof data !== "object" ||
        data.kind !== "subscription" ||
        typeof data.requestId !== "string" ||
        !/^[a-zA-Z0-9_-]{16,80}$/.test(data.requestId) ||
        typeof data.tierId !== "string" ||
        !/^[A-Za-z0-9_-]{1,40}$/.test(data.tierId) ||
        data.method !== "qris" ||
        data.expectedGateway !== "axiom" ||
        typeof data.expectedPrice !== "number" ||
        !Number.isSafeInteger(data.expectedPrice) ||
        data.expectedPrice <= 0 ||
        (data.expectedQuoteId !== undefined && (typeof data.expectedQuoteId !== 'string' || !/^[a-f0-9]{64}$/.test(data.expectedQuoteId))) ||
        (data.replacesTransactionId !== undefined && (!data.expectedQuoteId || typeof data.replacesTransactionId !== 'string' ||
          !/^[a-f0-9]{40}$/.test(data.replacesTransactionId))) ||
        Object.keys(data).some((k) => !allowedKeys.has(k))
      ) {
        throw new ApiError("invalid-argument", "invalid_checkout", 400);
      }
      const id = sha256(JSON.stringify([caller.uid, data.requestId])).slice(0, 40);
      const existing = db.prepare('SELECT 1 FROM payment_transactions WHERE id = ?').get(id);
      const reservation = reserveInvoice(caller.uid, data, id, existing ? null : await axiom.availability());
      if (reservation.fresh) await issueInvoice(reservation.id);
      const row = ownerInvoiceRow(caller.uid, reservation.id);
      return {
        transactionId: reservation.id,
        tierId: row.tier_id,
        quoteId: invoiceQuoteId(row),
        entitlementApplied: row.entitlement_applied === 1,
        gateway: row.gateway,
        method: row.method,
        kind: row.kind,
        amount: row.amount,
        currency: row.currency,
        status: row.status,
        expiresAtMs: row.expires_at,
        serverTimeMs: Date.now(),
      };
    },

    async getInvoice(caller, data) {
      checkRateLimit(caller.uid, "invoice", 120, 60);
      const id = typeof data?.transactionId === "string" ? data.transactionId : "";
      let row = ownerInvoiceRow(caller.uid, id);
      if (row.next_check_at !== null && row.next_check_at <= Date.now()) {
        await reconcileInvoice(id);
        row = ownerInvoiceRow(caller.uid, id);
      }
      const serverTimeMs = Date.now();
      return { transaction: invoiceView(row, true, serverTimeMs), serverTimeMs };
    },

    getHistory(caller, data) {
      checkRateLimit(caller.uid, "history", 60, 60);
      const after = typeof data?.after === "string" && data.after ? data.after : undefined;
      return historyPage(caller.uid, after);
    },

    async syncAccess(caller, data) {
      checkRateLimit(caller.uid, "sync", 30, 60);
      // Explicit restore checks a due order. Native access checks stay ledger-only.
      if (data?.reconcile === true) {
        const due = db.prepare(
          `SELECT id FROM payment_transactions WHERE uid = ? AND next_check_at <= ?
           AND status IN ('pending', 'expired', 'cancelled', 'failed') ORDER BY status = 'pending' DESC, next_check_at LIMIT 1`
        ).get(caller.uid, Date.now());
        if (due) await reconcileInvoice(due.id);
      }
      return transitionMembership(caller.uid);
    },

    watchGetQuota(caller, data) {
      const deviceHash = typeof data?.deviceHash === "string" ? data.deviceHash.trim() : "";
      const now = Date.now();
      const dayKey = jakartaDayKey(now);
      const resetsAtMs = jakartaDayResetMs(now);
      const { limit } = quotaFor(caller, now);
      const deviceTracked = isUsableDeviceHash(deviceHash);
      const devLimit = deviceQuotaLimit(limit);

      const userRow = db.prepare("SELECT used FROM watch_daily_usage WHERE doc_id = ?").get(`${dayKey}_${caller.uid}`);
      const devRow = deviceTracked
        ? db.prepare("SELECT used FROM watch_daily_usage WHERE doc_id = ?").get(`${dayKey}_dev_${deviceHash}`)
        : null;
      const used = userRow?.used ?? 0;
      const deviceUsed = devRow?.used ?? 0;
      const remaining = limit === 0 ? 0 : Math.max(0, limit - used);
      const deviceRemaining = limit === 0 ? 0 : deviceTracked ? Math.max(0, devLimit - deviceUsed) : remaining;
      return {
        limit,
        used,
        remaining,
        unlimited: limit === 0,
        resetsAtMs,
        isGuest: caller.anonymous,
        deviceTracked,
        deviceLimit: devLimit,
        deviceUsed,
        deviceRemaining,
      };
    },

    watchStartSession(caller, data) {
      const contentId = typeof data?.contentId === "string" ? data.contentId.trim() : "";
      const contentKind = typeof data?.contentKind === "string" ? data.contentKind.trim() : "anime";
      const episodeIndex = asNonNegInt(data?.episodeIndex, 0);
      const totalDurationMs = asNonNegInt(data?.totalDurationMs, 0);
      const deviceHash = typeof data?.deviceHash === "string" ? data.deviceHash.trim() : "";
      if (!contentId || contentId.length > 200) {
        throw new ApiError("invalid-argument", "invalid_content", 400);
      }
      const now = Date.now();
      const dayKey = jakartaDayKey(now);
      const resetsAtMs = jakartaDayResetMs(now);
      const { limit } = quotaFor(caller, now);
      const deviceTracked = isUsableDeviceHash(deviceHash);
      const devLimit = deviceQuotaLimit(limit);

      return withImmediateTx(() => {
        const userDocId = `${dayKey}_${caller.uid}`;
        const devDocId = `${dayKey}_dev_${deviceHash}`;
        const userRow = db.prepare("SELECT used FROM watch_daily_usage WHERE doc_id = ?").get(userDocId);
        const devRow = deviceTracked ? db.prepare("SELECT used FROM watch_daily_usage WHERE doc_id = ?").get(devDocId) : null;
        const used = userRow?.used ?? 0;
        const deviceUsed = devRow?.used ?? 0;
        if (limit > 0 && used >= limit) {
          throw new ApiError("resource-exhausted", "daily_quota_exhausted", 429);
        }
        if (limit > 0 && deviceTracked && deviceUsed >= devLimit) {
          throw new ApiError("resource-exhausted", "device_quota_exhausted", 429);
        }
        const nextUsed = used + 1;
        db.prepare(
          "INSERT INTO watch_daily_usage(doc_id, used, updated_at) VALUES(?, ?, ?) ON CONFLICT(doc_id) DO UPDATE SET used = excluded.used, updated_at = excluded.updated_at"
        ).run(userDocId, nextUsed, now);
        if (deviceTracked) {
          db.prepare(
            "INSERT INTO watch_daily_usage(doc_id, used, updated_at) VALUES(?, ?, ?) ON CONFLICT(doc_id) DO UPDATE SET used = excluded.used, updated_at = excluded.updated_at"
          ).run(devDocId, deviceUsed + 1, now);
        }
        const sessionId = randomBytes(16).toString("hex");
        db.prepare(
          `INSERT INTO watch_sessions(id, uid, content_id, content_kind, episode_index, total_duration_ms, played_ms, last_position_ms, last_heartbeat_at, completed, created_at)
           VALUES(?, ?, ?, ?, ?, ?, 0, 0, ?, 0, ?)`
        ).run(sessionId, caller.uid, contentId, contentKind, episodeIndex, totalDurationMs, now, now);
        return {
          sessionId,
          limit,
          used: nextUsed,
          remaining: limit === 0 ? 0 : Math.max(0, limit - nextUsed),
          resetsAtMs,
        };
      });
    },

    watchHeartbeat(caller, data) {
      const sessionId = typeof data?.sessionId === "string" ? data.sessionId : "";
      const currentPositionMs = asNonNegInt(data?.currentPositionMs, 0);
      const isPlaying = data?.isPlaying !== false;
      const speed = typeof data?.speed === "number" && Number.isFinite(data.speed) ? Math.min(10, Math.max(0.25, data.speed)) : 1.0;
      const now = Date.now();
      return withImmediateTx(() => {
        const s = db.prepare("SELECT * FROM watch_sessions WHERE id = ? AND uid = ?").get(sessionId, caller.uid);
        if (!s || s.completed === 1) throw new ApiError("not-found", "session_not_found", 404);
        const elapsed = Math.max(0, now - s.last_heartbeat_at);
        const ceiling = Math.ceil(elapsed * speed * 1.35) + 5000;
        let played = s.played_ms;
        if (isPlaying && currentPositionMs > s.last_position_ms) {
          played += Math.min(currentPositionMs - s.last_position_ms, ceiling);
        }
        if (s.total_duration_ms > 0) played = Math.min(played, s.total_duration_ms);
        db.prepare("UPDATE watch_sessions SET played_ms = ?, last_position_ms = ?, last_heartbeat_at = ? WHERE id = ?").run(
          played,
          currentPositionMs,
          now,
          sessionId
        );
        return { ok: true, playedMs: played };
      });
    },

    watchCompleteSession(caller, data) {
      const sessionId = typeof data?.sessionId === "string" ? data.sessionId : "";
      const finalPositionMs = asNonNegInt(data?.finalPositionMs, 0);
      const speed = typeof data?.speed === "number" && Number.isFinite(data.speed) ? Math.min(10, Math.max(0.25, data.speed)) : 1.0;
      const now = Date.now();
      return withImmediateTx(() => {
        const s = db.prepare("SELECT * FROM watch_sessions WHERE id = ? AND uid = ?").get(sessionId, caller.uid);
        if (!s) throw new ApiError("not-found", "session_not_found", 404);
        if (s.completed === 1) return { awarded: false, reason: "already_completed" };
        const elapsed = Math.max(0, now - s.last_heartbeat_at);
        const ceiling = Math.ceil(elapsed * speed * 1.35) + 5000;
        let played = s.played_ms;
        if (finalPositionMs > s.last_position_ms) {
          played += Math.min(finalPositionMs - s.last_position_ms, ceiling);
        }
        if (s.total_duration_ms > 0) played = Math.min(played, s.total_duration_ms);
        db.prepare("UPDATE watch_sessions SET played_ms = ?, last_position_ms = ?, completed = 1 WHERE id = ?").run(
          played,
          finalPositionMs,
          sessionId
        );
        if (caller.anonymous) return { awarded: false, reason: "guest_not_eligible" };
        const eligible = s.total_duration_ms > 0 && played / s.total_duration_ms >= 0.85;
        if (!eligible) return { awarded: false, reason: "threshold_not_met" };
        const rewardId = sha256(`${caller.uid}:${s.content_id}:${s.episode_index}`);
        const existing = db.prepare("SELECT doc_id FROM watch_rewards WHERE doc_id = ?").get(rewardId);
        if (existing) return { awarded: false, reason: "already_rewarded" };
        db.prepare("INSERT INTO watch_rewards(doc_id, uid, created_at) VALUES(?, ?, ?)").run(rewardId, caller.uid, now);
        // The historical receipt has no trustworthy genre. Only classify new,
        // paced completions, never short clips or instantaneous seek-to-end.
        if ((s.content_kind === "anime" || s.content_kind === "movie") && s.total_duration_ms >= 60000 &&
            now - s.created_at >= Math.max(30000, played / 3)) {
          if (s.content_kind === "anime" || s.episode_index === 0) {
            db.prepare("INSERT INTO watch_evidence(doc_id, kind) VALUES(?, ?)").run(rewardId, s.content_kind);
          }
          // Series playback uses the movie transport. An index above zero
          // requires an independently observed catalog series before credit.
          if (s.content_id.includes(":")) {
            db.prepare("INSERT INTO watch_catalog(doc_id, catalog_hash, episode_index) VALUES(?, ?, ?)")
              .run(rewardId, sha256(s.content_id), s.episode_index);
          }
        }
        return { awarded: true, xpAwarded: XP_PER_EPISODE, orbsAwarded: ORBS_PER_EPISODE };
      });
    },

    reconcileBatch,
  };
}
