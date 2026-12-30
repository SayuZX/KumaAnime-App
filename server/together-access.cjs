'use strict';

const {fail} = require('./nova-access-common.cjs');
const {currentMembership} = require('../functions/lib/src/payments/membership.js');
const {asMillis} = require('../functions/lib/src/core/values.js');

// Only the billing projection is authoritative. Cancellation stops renewal;
// refunds and revocations invalidate access immediately, including lifetime.
async function requirePremium(ctx, now) {
  const grant = await ctx.data(`entitlements/${ctx.uid}`);
  const period = currentMembership(grant, now) ??
    (grant?.status === 'grace' && asMillis(grant.graceUntil) > now ? grant : null);
  const premium = (period?.entitlement ?? period?.subscriberRole ?? period?.tierId) === 'premium';
  if (!premium || !period.tierId || period.sandbox || grant.sandbox ||
      (grant.uid != null && grant.uid !== ctx.uid) ||
      [grant, period].some(row => row.revokedAt || row.refundedAt ||
        ['revoked', 'refunded', 'suspended'].includes(row.status))) {
    fail('permission-denied', 'premium_required');
  }
  return period;
}

module.exports = {requirePremium};
