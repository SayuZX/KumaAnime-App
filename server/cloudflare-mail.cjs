'use strict';

const {readFileSync} = require('node:fs');
const {join} = require('node:path');

const endpoint = 'https://api.cloudflare.com/client/v4';
const sender = 'mail.nova.axiomcreative.xyz';
const identifier = /^[0-9a-f]{32}$/i;
const unavailable = () => new Error('delivery_unavailable');

// Free mode never changes the account plan, sender DNS or verified destinations.
function cloudflareSender({accountId, zoneId, token, recipient}, validateMailbox, request = fetch) {
  if (typeof accountId !== 'string' || !identifier.test(accountId) || typeof zoneId !== 'string' || !identifier.test(zoneId) ||
      typeof token !== 'string' ||
      !/^[\x21-\x7e]{20,512}$/.test(token) || !validateMailbox(recipient)) throw Error('invalid_cloudflare_configuration');
  const inbox = recipient.toLowerCase();
  const accepts = address => typeof address === 'string' && address.toLowerCase() === inbox;
  const account = `${endpoint}/accounts/${accountId}/email/sending`;
  const domains = `${endpoint}/zones/${zoneId}/email/sending/subdomains`;
  const headers = {Authorization: `Bearer ${token}`, 'Content-Type': 'application/json'};

  async function api(url, signal, body) {
    const response = await request(url, {method: body ? 'POST' : 'GET', headers, redirect: 'error', signal,
      body: body && JSON.stringify(body)});
    if (!response.ok) {
      await response.body?.cancel();
      throw Object.assign(unavailable(), {status: response.status});
    }
    const payload = await response.json();
    if (payload?.success !== true || payload.errors?.length || !payload.result) throw unavailable();
    return payload;
  }

  async function inspect() {
    const signal = AbortSignal.timeout(4500);
    const {result} = await api(`${account}/limits`, signal);
    // Verified addresses are exempt from the general daily quota. Never silently switch to billable delivery.
    if (result.recipient_mode !== 'verified_only') return 'plan_not_verified_only';
    for (let page = 1; page <= 30; page++) {
      const reply = await api(`${domains}?page=${page}`, signal);
      const entry = reply.result.find(domain => domain.name === sender);
      if (entry) {
        if (entry.enabled !== true) return 'domain_disabled';
        if (entry.preview_enabled !== false) return 'disable_email_preview';
        if (!identifier.test(entry.tag)) return 'domain_missing';
        const dns = await api(`${domains}/${entry.tag}/dns/status`, signal);
        if (!dns.result.records?.length || dns.result.errors?.length) return 'domain_dns_pending';
        return 'ready';
      }
      if (!reply.result.length || !(page < reply.result_info?.total_pages)) break;
    }
    return 'domain_missing';
  }

  async function deliver(email, {subject, text, html}, _id, signal) {
    if (!accepts(email)) throw unavailable();
    try {
      // Do not retry an ambiguous POST. The API may already have queued this code.
      const {result} = await api(`${account}/send`, signal, {
        from: {name: 'Nova', address: `noreply@${sender}`}, to: [inbox], subject, text, html,
      });
      const {message_id: messageId, delivered, queued, permanent_bounces: bounced, suppressed_recipients: suppressed} = result;
      if (typeof messageId !== 'string' || !messageId.trim() || !Array.isArray(delivered) || !Array.isArray(queued) ||
          !Array.isArray(bounced) || bounced.length || !Array.isArray(suppressed) || suppressed.length ||
          delivered.length + queued.length !== 1 || !accepts(delivered[0] ?? queued[0])) throw unavailable();
    } catch {
      // Provider bodies and HTTP errors can include addresses and the authorization header.
      throw unavailable();
    }
  }
  return {accepts, inspect, probe: async () => await inspect() === 'ready', deliver};
}

function cloudflareConfig(dir, validateMailbox, mailer) {
  const {secret} = JSON.parse(readFileSync(join(dir, 'registration.json'), 'utf8'));
  if (typeof secret !== 'string' || Buffer.byteLength(secret) < 32) throw Error('invalid_secret');
  const config = JSON.parse(readFileSync(join(dir, 'cloudflare-mail.json'), 'utf8'));
  const {accepts, probe, deliver} = cloudflareSender(config, validateMailbox);
  return {secret, accepts, mailer: mailer(probe, deliver)};
}

module.exports = {cloudflareConfig, cloudflareSender};
