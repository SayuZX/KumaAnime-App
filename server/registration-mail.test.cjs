'use strict';

const {test} = require('node:test');
const assert = require('node:assert/strict');
const {execFileSync} = require('node:child_process');
const {randomBytes, randomUUID} = require('node:crypto');
const {once} = require('node:events');
const {mkdtempSync, readFileSync, rmSync, statSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join, resolve} = require('node:path');
const {createRequire} = require('node:module');
const {SMTPServer} = require('smtp-server');
const nodemailer = require('nodemailer');
const {registrationEmail} = require('./registration-email.cjs');
const {transactionalEmail} = require('./transactional-email.cjs');
const {directMailer, senderRecords} = require('./registration-mail.cjs');
const {createRegistration, mountRegistration} = require('./registration.cjs');
const {openStore} = require('./nova-store.cjs');
const express = createRequire(resolve(__dirname, '../functions/package.json'))('express');
const email = 'reader+nova@example.test';
const verificationToken = randomBytes(32).toString('base64url');
const guest = {uid: 'guest-1', firebase: {sign_in_provider: 'anonymous'}};
const input = {action: 'send', email, owner: guest.uid, locale: 'id'};
const host = 'mail.nova.test';
const address = '93.184.216.34';
const mx = 'mx.example.test';
const publicTarget = '74.125.140.26';
const setup = resolve(__dirname, '../tool/updates/configure-registration.cjs');

function scratch(t) {
  const root = mkdtempSync(join(tmpdir(), 'nova-mail-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  return root;
}

function identity(t) {
  const file = join(scratch(t), 'identity.json');
  const args = [setup, 'init', file, host, address];
  const records = execFileSync(process.execPath, args, {encoding: 'utf8'});
  const config = JSON.parse(readFileSync(file));
  assert.equal(statSync(file).mode & 0o777, 0o600);
  assert.ok(!records.includes(config.secret) && !records.includes('PRIVATE KEY'));
  assert.ok(records.includes(`${host}. 300 IN A ${address}`));
  assert.ok(records.includes(`nova1._domainkey.${host}.`));
  assert.ok(records.includes(`_dmarc.${host}.`));
  assert.throws(() => execFileSync(process.execPath, args, {stdio: 'ignore'}));
  assert.equal(execFileSync(process.execPath, [setup, 'dns', file], {encoding: 'utf8'}), records);
  return config;
}

function resolver(config) {
  const {spf, dkim, dkimHost, dmarc} = senderRecords(config);
  return {
    resolveMx: async () => [{exchange: mx, priority: 10}],
    resolve4: async name => name === host ? [address] : [publicTarget],
    reverse: async () => [host],
    resolveTxt: async name => name === dkimHost ? [[dkim.slice(0, 220), dkim.slice(220)]] :
      name === `_dmarc.${host}` ? [[dmarc]] : [[spf]],
  };
}

async function listen(t, {disableTLS = false, reject = false} = {}) {
  const dir = scratch(t);
  execFileSync('openssl', ['req', '-new', '-newkey', 'rsa:2048', '-x509', '-nodes', '-days', '1',
    '-subj', `/CN=${mx}`, '-addext', `subjectAltName=DNS:${mx}`, '-keyout', 'key.pem', '-out', 'cert.pem'],
  {cwd: dir, stdio: 'ignore'});
  const key = readFileSync(join(dir, 'key.pem'));
  const cert = readFileSync(join(dir, 'cert.pem'));
  const mail = [], connections = [];
  const smtp = new SMTPServer({
    key, cert, logger: false, disableReverseLookup: true, disabledCommands: disableTLS ? ['AUTH', 'STARTTLS'] : ['AUTH'],
    onRcptTo(_, __, done) { done(reject ? new Error('recipient rejected') : null); },
    onData(stream, session, done) {
      let raw = '';
      stream.setEncoding('utf8');
      stream.on('data', data => { raw += data; });
      stream.on('end', () => {
        mail.push({raw, secure: session.secure, sender: session.envelope.mailFrom.address,
          helo: session.hostNameAppearsAs, to: session.envelope.rcptTo.map(r => r.address)});
        done();
      });
    },
  });
  const listener = smtp.listen(0, '127.0.0.1');
  t.after(() => new Promise(resolve => smtp.close(resolve)));
  await once(listener, 'listening');
  const connect = options => {
    connections.push({ip: options.host, port: options.port, auth: !!options.auth});
    // Route only our fixture MX to an isolated TLS listener. Preserve the real SNI, certificate verification and DKIM signer.
    return nodemailer.createTransport({...options, host: '127.0.0.1', port: smtp.server.address().port,
      tls: {...options.tls, ca: cert}});
  };
  const credentials = identity(t);
  const dns = resolver(credentials);
  const mailer = directMailer(credentials, {dns, connect});
  const db = openStore(':memory:');
  t.after(() => db.terminate());
  const config = {mailer, secret: credentials.secret};
  const auth = {getUserByEmail: async () => { throw Object.assign(new Error(), {code: 'auth/user-not-found'}); }};
  const service = createRegistration({db, auth, config});
  return {mail, connections, dns, db, auth, config, service, run: body => service.run(guest, body, '127.0.0.1')};
}

test('plain and HTML parts preserve leading zeros, one-use expiry, help and the Nova identity', () => {
  for (const lang of ['id', 'en']) {
    const {subject, text, html} = registrationEmail('012307', lang, verificationToken);
    assert.doesNotMatch(subject, /012307/);
    for (const part of [text, html]) {
      assert.equal(part.match(/012307/g).length, 1);
      assert.ok(part.includes(`https://nova.axiomcreative.xyz/verify-email#token=${verificationToken}`));
      assert.match(part, lang === 'id' ? /5 menit.*sekali/ : /5 minutes.*once/);
      assert.ok(part.includes(lang === 'id' ? '/id/#faq' : '/#faq'));
    }
    assert.match(html, /Nova/);
    assert.match(html, /NCHAT/);
    assert.doesNotMatch(html, /<script|<form|<iframe|\?code=/i);
    assert.doesNotMatch(html, /display:\s*none|mso-hide:|visibility:\s*hidden|mailto:/i);
    assert.match(html, />nova\.axiomcreative\.xyz<\/p>/);
    assert.equal(html.split(verificationToken).length, 2);
    assert.equal(text.split(verificationToken).length, 2);
    const support = `https://nova.axiomcreative.xyz/${lang === 'id' ? 'id/' : ''}support/`;
    assert.ok(text.includes(support) && html.includes(`href="${support}"`));
    assert.doesNotMatch(text + html, /undefined|null/);
  }
  assert.throws(() => registrationEmail('<b>x</b>', 'id'), /invalid_registration_message/);
  assert.throws(() => registrationEmail('123456', 'en', '<script>'), /invalid_mail_token/);
});

test('localized Nova account messages include matching text actions, no tracking query or reset secrets in other notices', () => {
  for (const locale of ['en', 'id']) {
    for (const kind of ['welcome', 'passwordChanged', 'newDevice', 'googleConnected', 'googleDisconnected',
      'emailChanged', 'securityAlert', 'googleRecovery', 'reset']) {
      const {subject, text, html} = transactionalEmail(kind, locale, verificationToken);
      assert.ok(subject.length > 0 && !subject.includes(verificationToken));
      assert.ok(html.includes(`lang="${locale}"`) && html.includes('prefers-color-scheme:dark'));
      assert.ok(text.includes(locale === 'id' ? 'Tim Nova' : 'The Nova team'));
      const link = html.match(/<a href="(https:[^"]+)"/)[1];
      assert.ok(text.includes(link));
      assert.equal(new URL(link).search, '');
      const destinations = [...html.matchAll(/<a href="([^"]+)"/g)].map(m => m[1]);
      assert.deepEqual(destinations, [...new Set(destinations)]);
      assert.ok(destinations.every(href => text.includes(href)));
      assert.ok(html.includes(`>${new URL(link).hostname}</p>`));
      if (kind === 'reset') {
        assert.equal(link, `https://nova.axiomcreative.xyz/reset-password#token=${verificationToken}`);
        assert.match(text, locale === 'id' ? /15 menit/ : /15 minutes/);
      } else {
        assert.ok(!text.includes(verificationToken) && !html.includes(verificationToken));
        if (kind === 'googleRecovery') assert.equal(link, 'https://accounts.google.com/signin/recovery');
      }
    }
  }
});

test('direct MX accepts exactly one signed multipart OTP over TLS without account credentials, and verifies it once', async t => {
  const {mail, connections, run, service} = await listen(t);
  assert.deepEqual(await Promise.all([service.isReady(), service.isReady()]), [true, true]);
  assert.equal(connections.length, 2);
  assert.equal(mail.length, 0);
  const attempts = await Promise.allSettled([run(input), run(input)]);
  assert.equal(attempts.filter(a => a.status === 'fulfilled').length, 1);
  assert.equal(attempts.find(a => a.status === 'rejected').reason.code, 'resource-exhausted');
  assert.deepEqual(connections.at(-1), {ip: publicTarget, port: 25, auth: false});
  assert.equal(mail.length, 1);
  const [{raw, sender, to, helo, secure}] = mail;
  assert.equal(secure, true);
  assert.equal(helo, host);
  assert.equal(sender, `noreply@${host}`);
  assert.deepEqual(to, [email]);
  assert.match(raw, /DKIM-Signature: v=1; a=rsa-sha256;/i);
  assert.match(raw, /d=mail\.nova\.test;/);
  assert.match(raw, /s=nova1;/);
  assert.match(raw, /Content-Type: multipart\/alternative/i);
  assert.match(raw, /Content-Type: text\/html/i);
  assert.match(raw, /Subject: Kode verifikasi Nova/);
  const code = /\r\n(\d{6})\r\n/.exec(raw)?.[1];
  assert.ok(code);
  const proof = {action: 'verify', owner: guest.uid, email, code};
  assert.deepEqual(await run(proof), {verified: true});
  await assert.rejects(run(proof), {message: 'expired'});
});

test('direct MX skips unsafe destinations, honors null MX and never contacts an internal address', async t => {
  const credentials = identity(t);
  const dns = resolver(credentials);
  const contacts = [];
  const config = {dns, connect: options => { contacts.push(options.host); throw Error('unexpected connection'); }};
  const mailer = directMailer(credentials, config);
  const check = () => assert.rejects(mailer.send(email, '000009', 'id', randomUUID(), verificationToken));
  dns.resolveMx = async () => [{priority: 0, exchange: '.'}];
  await check();
  dns.resolveMx = async () => [{priority: 0, exchange: mx}];
  dns.resolve4 = async () => ['127.0.0.1', '169.254.169.254', '10.0.0.1', '172.16.0.1', '192.168.1.1',
    '100.64.8.1', '224.0.0.1', '0.0.0.0', '::1', address];
  await check();
  await assert.rejects(mailer.send('a@example.test\r\nBcc:x@example.test', '000009', 'id', randomUUID(), verificationToken));
  assert.deepEqual(contacts, []);
});

test('direct MX refusal invalidates the pending challenge without trying the secondary or leaking provider errors', async t => {
  const {dns, connections, mail, db, run, service} = await listen(t, {reject: true});
  await service.isReady();
  dns.resolveMx = async () => [{priority: 20, exchange: 'backup.example.test'}, {priority: 10, exchange: mx}];
  await assert.rejects(run(input), {code: 'unavailable', message: 'delivery_unavailable'});
  assert.equal(mail.length, 0);
  assert.equal(connections.length, 3);
  const rows = await db.collection('registration_challenges').get();
  assert.ok(rows.docs.every(row => row.id.startsWith('limit_')));
  await assert.rejects(run(input), {code: 'resource-exhausted'});
});

test('direct MX TLS downgrade returns 503 with no challenge or email', async t => {
  const {mail, auth, db, config, run} = await listen(t, {disableTLS: true});
  const app = express();
  const stop = mountRegistration(app, {express, db, auth, config});
  const server = app.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => { stop(); server.close(); });
  const response = await fetch(`http://127.0.0.1:${server.address().port}/v2/registration`);
  assert.equal(response.status, 503);
  assert.deepEqual(await response.json(), {ready: false, protocol: 1});
  await assert.rejects(run(input), {message: 'delivery_unavailable'});
  assert.equal((await db.collection('registration_challenges').get()).size, 0);
  assert.equal(mail.length, 0);
});

test('direct MX rejects mismatched TLS names and unverified sender DNS without attempting delivery', async t => {
  const {dns, mail, service} = await listen(t);
  dns.resolveMx = async () => [{priority: 1, exchange: 'other.example.test'}];
  assert.equal(await service.isReady(), false);
  assert.equal(mail.length, 0);
  const credentials = identity(t);
  const valid = resolver(credentials);
  for (const invalid of [{reverse: async () => ['other.nova.test']}, {resolve4: async () => []},
    {resolveTxt: async name => name.startsWith('_dmarc.') ? [['v=DMARC1; p=invalid']] : valid.resolveTxt(name)},
    {resolveTxt: async () => [['v=spf1 -all']]}, {resolveTxt: async () => [['v=DKIM1; k=rsa; p=bad']]}]) {
    const contacts = [];
    const mailer = directMailer(credentials, {dns: {...resolver(credentials), ...invalid}, connect: () => contacts.push(mx)});
    assert.equal(await mailer.verify(), false);
    assert.deepEqual(contacts, []);
  }
});
