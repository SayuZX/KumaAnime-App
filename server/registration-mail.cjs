'use strict';

const {createPrivateKey, createPublicKey} = require('node:crypto');
const {Resolver} = require('node:dns/promises');
const {readFileSync} = require('node:fs');
const {isIPv4} = require('node:net');
const {join} = require('node:path');
const {registrationEmail} = require('./registration-email.cjs');

const domain = /^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]{0,61}[a-z0-9]$/i;
const localPart = /^[a-z0-9.!#$%&'*+/=?^_`{|}~-]{1,64}$/i;
const selector = 'nova1';

function mailbox(value) {
  if (typeof value !== 'string' || value.length > 254 || /[\s\x00-\x1f\x7f]/.test(value)) return false;
  const [name, host, extra] = value.split('@');
  return extra === undefined && !!host && domain.test(host) && localPart.test(name) &&
    !name.startsWith('.') && !name.endsWith('.') && !name.includes('..');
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
  const [forward, reverse, policy, keys] = await Promise.all([
    dns.resolve4(host), dns.reverse(address), dns.resolveTxt(host), dns.resolveTxt(dkimHost),
  ]);
  const policies = policy.map(parts => parts.join('')).filter(text => /^v=spf1\b/i.test(text));
  return forward.includes(address) && reverse.some(name => name.toLowerCase().replace(/\.$/, '') === host) &&
    policies.length === 1 && policies[0] === spf && keys.some(parts => parts.join('') === dkim);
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

function directMailer(config, {dns = new Resolver({timeout: 1200, tries: 1}), connect = require('nodemailer').createTransport} = {}) {
  const records = senderRecords(config);
  const {host, address, privateKey} = config;
  const from = `noreply@${host}`;
  function transport({mx, ip}) {
    return connect({
      host: ip, port: 25, name: host, secure: false, requireTLS: true,
      tls: {servername: mx, minVersion: 'TLSv1.2', rejectUnauthorized: true},
      dkim: {domainName: host, keySelector: selector, privateKey},
      connectionTimeout: 2600, greetingTimeout: 2300, socketTimeout: 4000,
      disableFileAccess: true, disableUrlAccess: true, maxRecipients: 1, logger: false, debug: false,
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
  let pending, validUntil = 0, available = false;
  function verify() {
    if (Date.now() < validUntil) return Promise.resolve(available);
    return pending ??= probe().catch(() => false).then(ok => {
      available = ok;
      validUntil = Date.now() + (ok ? 900_000 : 60_000);
      pending = null;
      return ok;
    });
  }
  let inFlight = 0;
  async function send(email, code, locale, id) {
    if (!mailbox(email) || inFlight >= 4) throw new Error('delivery_unavailable');
    inFlight++;
    const signal = AbortSignal.timeout(9000);
    try {
      const targets = await destinations(dns, email.split('@')[1], address);
      const message = {
        from: {name: 'Nova', address: from}, to: {address: email},
        envelope: {from, to: [email]}, messageId: `<${id}@${host}>`, ...registrationEmail(code, locale), signal,
      };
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
    } finally {
      inFlight--;
    }
  }
  return {verify, send};
}

let installed;
function registrationConfig() {
  const env = process.env;
  if (env.NOVA_REGISTRATION_DIRECT !== '1') return {secret: env.NOVA_REGISTRATION_SECRET, mailer: null};
  if (installed) return installed;
  try {
    const config = JSON.parse(readFileSync(join(env.CREDENTIALS_DIRECTORY, 'registration.json'), 'utf8'));
    if (typeof config.secret !== 'string' || Buffer.byteLength(config.secret) < 32) throw new Error('invalid_secret');
    installed = {secret: config.secret, mailer: directMailer(config)};
  } catch {
    // JSON error messages may quote credentials. Other gateway routes must stay usable.
    console.error('registration_configuration_unavailable');
    installed = {secret: null, mailer: null};
  }
  return installed;
}

module.exports = {mailbox, directMailer, registrationConfig, senderRecords};
