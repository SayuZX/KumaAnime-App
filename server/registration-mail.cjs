'use strict';

const {createPrivateKey, createPublicKey, randomUUID} = require('node:crypto');
const {Resolver} = require('node:dns/promises');
const {readFileSync} = require('node:fs');
const {isIPv4} = require('node:net');
const {join} = require('node:path');
const {registrationEmail} = require('./registration-email.cjs');
const {transactionalEmail} = require('./transactional-email.cjs');

const domain = /^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]{0,61}[a-z0-9]$/i;
const localPart = /^[a-z0-9.!#$%&'*+/=?^_`{|}~-]{1,64}$/i;
const selector = 'nova1';
const senderDomain = /^(?:[a-z0-9-]+\.)*axiomcreative\.xyz$/i;
const novaSender = 'noreply@mail.nova.axiomcreative.xyz';

function mailbox(value) {
  if (typeof value !== 'string' || value.length > 254 || /[\s\x00-\x1f\x7f]/.test(value)) return false;
  const [name, host, extra] = value.split('@');
  return extra === undefined && !!host && domain.test(host) && localPart.test(name) &&
    !name.startsWith('.') && !name.endsWith('.') && !name.includes('..');
}

// Gmail aliases share one delivery limit, never an identity, challenge or recovery proof.
function deliveryBucket(email) {
  const [local, host] = email.split('@');
  if (host !== 'gmail.com' && host !== 'googlemail.com') return email;
  return `${local.split('+', 1)[0].replaceAll('.', '')}@gmail.com`;
}

function publicAddress(address) {
  return isIPv4(address) && require('ipaddr.js').parse(address).range() === 'unicast';
}

function senderRecords({host, address, privateKey}) {
  if (!domain.test(host) || host.length > 230 || !publicAddress(address)) throw new Error('invalid_sender_identity');
  const key = createPrivateKey(privateKey);
  if (key.asymmetricKeyType !== 'rsa' || key.asymmetricKeyDetails.modulusLength < 2048) throw new Error('invalid_sender_key');
  const publicKey = createPublicKey(key).export({type: 'spki', format: 'der'}).toString('base64');
  return {
    host, address, spf: `v=spf1 ip4:${address} -all`, dkimHost: `${selector}._domainkey.${host}`,
    dkim: `v=DKIM1; k=rsa; p=${publicKey}`, dmarc: 'v=DMARC1; p=none; adkim=s; aspf=s',
  };
}

async function senderReady(dns, records) {
  const {host, address, spf, dkimHost, dkim} = records;
  const [forward, reverse, policy, keys, reports] = await Promise.all([
    dns.resolve4(host), dns.reverse(address), dns.resolveTxt(host), dns.resolveTxt(dkimHost),
    dns.resolveTxt(`_dmarc.${host}`),
  ]);
  const dmarc = reports.map(parts => parts.join('')).filter(text => /^v=DMARC1\s*;/i.test(text));
  const policies = policy.map(parts => parts.join('')).filter(text => /^v=spf1\b/i.test(text));
  return forward.includes(address) && reverse.some(name => name.toLowerCase().replace(/\.$/, '') === host) &&
    policies.length === 1 && policies[0] === spf && keys.some(parts => parts.join('') === dkim) &&
    dmarc.length === 1 && /;\s*p=(?:none|quarantine|reject)\s*(?:;|$)/i.test(dmarc[0]);
}

async function destinations(dns, recipientDomain, ownAddress) {
  let records;
  try {
    records = await dns.resolveMx(recipientDomain);
  } catch (error) {
    if (error.code !== 'ENODATA') throw error;
    records = [];
  }
  // RFC 7505 null MX explicitly opts out of mail. Only a missing MX permits implicit A delivery.
  if (records.some(r => !r.exchange || r.exchange === '.')) return [];
  if (!records.length) records.push({exchange: recipientDomain, priority: 0});
  const targets = records.sort((a, b) => a.priority - b.priority).slice(0, 3);
  const hosts = await Promise.all(targets.map(async ({exchange}) => {
    const mx = exchange.toLowerCase().replace(/\.$/, '');
    if (mx.length > 253 || !domain.test(mx)) return [];
    const ips = await dns.resolve4(mx).catch(() => []);
    // Pin a public address, not a hostname subject to a second lookup at connect time.
    return ips.filter(ip => ip !== ownAddress && publicAddress(ip)).slice(0, 2).map(ip => ({mx, ip}));
  }));
  return hosts.flat();
}

function mailer(probe, deliver, {readyMs = 900_000, timeoutMs = 9000} = {}) {
  let pending, validUntil = 0, available = false, inFlight = 0;
  function verify() {
    if (Date.now() < validUntil) return Promise.resolve(available);
    return pending ??= probe().catch(() => false).then(ok => {
      available = ok;
      validUntil = Date.now() + (ok ? readyMs : 60_000);
      pending = null;
      return ok;
    });
  }
  async function sendMessage(email, message, id = randomUUID()) {
    if (!mailbox(email) || inFlight >= 4) throw new Error('delivery_unavailable');
    inFlight++;
    try {
      const remaining = await deliver(email, message, id, AbortSignal.timeout(timeoutMs));
      if (remaining === 0) {
        available = false;
        validUntil = Date.now() + 60_000;
      }
    } catch (error) {
      validUntil = 0;
      throw error;
    } finally {
      inFlight--;
    }
  }
  async function send(email, code, locale, id, token) {
    await sendMessage(email, registrationEmail(code, locale, token), id);
  }
  return {verify, send, sendMessage};
}

function envelope(email, from, id) {
  return {from: {name: 'Nova', address: from}, to: {address: email},
    envelope: {from, to: [email]}, messageId: `<${id}@${from.split('@')[1]}>`};
}

const limits = {
  connectionTimeout: 2600, greetingTimeout: 2300, socketTimeout: 4000,
  disableFileAccess: true, disableUrlAccess: true, maxRecipients: 1, logger: false, debug: false,
};

function directMailer(config, {dns = new Resolver({timeout: 1200, tries: 1}), connect = require('nodemailer').createTransport} = {}) {
  const records = senderRecords(config);
  const {host, address, privateKey} = config;
  const from = `noreply@${host}`;
  function transport({mx, ip}) {
    return connect({
      host: ip, port: 25, name: host, secure: false, requireTLS: true,
      tls: {servername: mx, minVersion: 'TLSv1.2', rejectUnauthorized: true},
      dkim: {domainName: host, keySelector: selector, privateKey},
      ...limits,
    });
  }
  async function probe() {
    if (!await senderReady(dns, records)) return false;
    // EHLO and STARTTLS only. No address or message is supplied to the health probe.
    const probes = ['gmail.com', 'outlook.com'].map(async name => {
      const [target] = await destinations(dns, name, address);
      if (!target) throw new Error('no_mx');
      return transport(target).verify();
    });
    return Promise.any(probes);
  }
  return mailer(probe, async (email, content, id, signal) => {
    const targets = await destinations(dns, email.split('@')[1], address);
    const message = {...envelope(email, from, id), ...content, signal};
    for (const target of targets.slice(0, 3)) {
      if (signal.aborted) break;
      try {
        const result = await transport(target).sendMail(message);
        if (result.accepted.length === 1 && !result.rejected.length) return;
        break;
      } catch (error) {
        // Never replay a possibly accepted DATA transaction on a backup MX.
        if (error.command !== 'CONN') break;
      }
    }
    throw new Error('delivery_unavailable');
  });
}

function relayMailer(env, provider) {
  const from = provider === 'resend' ? novaSender : env.NOVA_REGISTRATION_FROM;
  if (!mailbox(from) || !senderDomain.test(from.split('@')[1])) throw new Error('invalid_sender');
  if (provider === 'smtp') {
    const host = env.NOVA_SMTP_HOST;
    const port = Number(env.NOVA_SMTP_PORT ?? 465);
    const user = env.NOVA_SMTP_USER;
    const pass = env.NOVA_SMTP_PASSWORD;
    if (!host || !domain.test(host) || ![465, 587].includes(port) || !user || !pass) throw new Error('invalid_smtp');
    const transport = require('nodemailer').createTransport({
      ...limits, host, port, secure: port === 465, requireTLS: true, auth: {user, pass},
      tls: {servername: host, minVersion: 'TLSv1.2', rejectUnauthorized: true},
    });
    return mailer(async () => transport.verify(), async (email, content, id, signal) => {
      const result = await transport.sendMail({...envelope(email, from, id), ...content, signal});
      if (result.accepted.length !== 1 || result.rejected.length) throw new Error('delivery_unavailable');
    });
  }
  if (provider !== 'resend') throw new Error('invalid_mail_configuration');
  const key = env.CREDENTIALS_DIRECTORY
    ? JSON.parse(readFileSync(join(env.CREDENTIALS_DIRECTORY, 'resend-mail.json'), 'utf8')).key
    : env.NOVA_REGISTRATION_MAIL_KEY;
  if (typeof key !== 'string' || !key || /\s/.test(key)) throw new Error('invalid_mail_configuration');
  async function probe() {
    const signal = AbortSignal.timeout(4000);
    const sender = from.split('@')[1].toLowerCase();
    const url = new URL('https://api.resend.com/domains?limit=100');
    for (;;) {
      const response = await fetch(url, {redirect: 'error', headers: {Authorization: `Bearer ${key}`}, signal});
      const payload = await response.json();
      // Resend authenticates sending-only keys but forbids domain listing. It checks their sender permission on POST.
      if (!response.ok) return response.status === 401 && payload.name === 'restricted_api_key';
      const domain = payload.data.find(item => item.name === sender);
      if (domain) return domain.status === 'verified' && domain.capabilities?.sending !== 'disabled' &&
        !domain.click_tracking && !domain.open_tracking;
      if (!payload.has_more || !payload.data.length) return false;
      url.searchParams.set('after', payload.data.at(-1).id);
    }
  }
  return mailer(probe, async (email, {subject, text, html}, id, signal) => {
    const response = await fetch('https://api.resend.com/emails', {
      method: 'POST', redirect: 'error', signal,
      headers: {Authorization: `Bearer ${key}`, 'Content-Type': 'application/json', 'Idempotency-Key': id},
      body: JSON.stringify({from: `Nova <${from}>`, to: [email], subject, text, html}),
    });
    if (!response.ok) {
      await response.body?.cancel();
      throw new Error('delivery_unavailable');
    }
    const receipt = await response.json();
    if (typeof receipt?.id !== 'string' || !receipt.id) throw new Error('delivery_unavailable');
  });
}

let installed;
function registrationConfig() {
  if (installed) return installed;
  const env = process.env;
  const provider = env.NOVA_MAIL_PROVIDER ?? (env.NOVA_REGISTRATION_DIRECT === '1' ? 'direct' :
    env.NOVA_SMTP_HOST ? 'smtp' : env.NOVA_REGISTRATION_MAIL_KEY ? 'resend' : null);
  const secret = env.NOVA_REGISTRATION_SECRET;
  if (!provider) return {secret, mailer: null};
  try {
    if (provider === 'resend' && env.CREDENTIALS_DIRECTORY) {
      const config = JSON.parse(readFileSync(join(env.CREDENTIALS_DIRECTORY, 'registration.json'), 'utf8'));
      if (typeof config.secret !== 'string' || Buffer.byteLength(config.secret) < 32) throw new Error('invalid_secret');
      installed = {secret: config.secret, mailer: relayMailer(env, provider)};
      return installed;
    }
    if (provider === 'apps-script') {
      installed = require('./apps-script-mail.cjs').appsScriptConfig(env.CREDENTIALS_DIRECTORY, mailbox, mailer);
      return installed;
    }
    if (provider === 'cloudflare') {
      installed = require('./cloudflare-mail.cjs').cloudflareConfig(env.CREDENTIALS_DIRECTORY, mailbox, mailer);
      return installed;
    }
    if (provider === 'direct') {
      const config = JSON.parse(readFileSync(join(env.CREDENTIALS_DIRECTORY, 'registration.json'), 'utf8'));
      if (typeof config.secret !== 'string' || Buffer.byteLength(config.secret) < 32) throw new Error('invalid_secret');
      if (!senderDomain.test(config.host)) throw new Error('invalid_sender');
      installed = {secret: config.secret, mailer: directMailer(config)};
    } else {
      installed = {secret, mailer: relayMailer(env, provider)};
    }
  } catch {
    // JSON error messages may quote credentials. Other gateway routes must stay usable.
    console.error('registration_configuration_unavailable');
    installed = {secret, mailer: null};
  }
  return installed;
}

async function notifyAccount(email, kind, locale = 'en') {
  try {
    const {mailer} = registrationConfig();
    if (!mailbox(email) || !await mailer?.verify()) return false;
    await mailer.sendMessage(email, transactionalEmail(kind, locale));
    return true;
  } catch {
    console.error('nova_account_notification_unavailable');
    return false;
  }
}

module.exports = {mailbox, deliveryBucket, directMailer, registrationConfig, senderRecords, notifyAccount};
