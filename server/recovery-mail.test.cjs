'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {randomBytes, randomUUID} = require('node:crypto');
const {notifyAccount, registrationConfig} = require('./registration-mail.cjs');
const {transactionalEmail} = require('./transactional-email.cjs');
const {mkdtempSync, rmSync, writeFileSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');

// This file runs in a separate node:test process to isolate the process-wide mail configuration.
test('Resend validates the sender, fixes the request destination and keeps authorization and delivery failures private', async t => {
  const key = randomBytes(32).toString('hex');
  const domain = 'mail.nova.axiomcreative.xyz';
  const from = `noreply@${domain}`;
  const recipient = `${randomUUID()}@example.test`;
  const secret = randomBytes(32).toString('hex');
  const dir = mkdtempSync(join(tmpdir(), 'nova-sender-'));
  t.after(() => rmSync(dir, {recursive: true, force: true}));
  writeFileSync(join(dir, 'registration.json'), JSON.stringify({secret}), {mode: 0o600});
  writeFileSync(join(dir, 'resend-mail.json'), JSON.stringify({key}), {mode: 0o600});
  Object.assign(process.env, {NOVA_MAIL_PROVIDER: 'resend', NOVA_REGISTRATION_FROM: 'personal@example.test',
    CREDENTIALS_DIRECTORY: dir, NOVA_REGISTRATION_MAIL_KEY: 'obsolete', NOVA_REGISTRATION_DIRECT: '1'});
  const requests = [], logs = [];
  let refuse = false;
  t.mock.method(console, 'error', (...args) => logs.push(args));
  t.mock.method(globalThis, 'fetch', async (url, init) => {
    const request = new Request(url, init);
    requests.push(request);
    if (request.method === 'GET') return Response.json({data: [{name: domain, status: 'verified', click_tracking: false}]});
    if (refuse) return Response.json({message: `${recipient} ${key}`}, {status: 403});
    return Response.json({id: randomUUID()});
  });
  const config = registrationConfig();
  assert.equal(config.secret, secret);
  const {mailer} = config;
  assert.equal(await mailer.verify(), true);
  const token = randomBytes(32).toString('base64url');
  const id = randomUUID();
  await mailer.send(recipient, '012306', 'en', id, token);
  assert.equal(requests.length, 2);
  assert.equal(requests[0].url, 'https://api.resend.com/domains?limit=100');
  const request = requests[1];
  assert.equal(request.url, 'https://api.resend.com/emails');
  assert.equal(request.method, 'POST');
  assert.equal(request.redirect, 'error');
  assert.ok(request.headers.get('authorization') === `Bearer ${key}`);
  assert.equal(request.headers.get('idempotency-key'), id);
  const payload = await request.json();
  assert.equal(payload.from, `Nova <${from}>`);
  assert.deepEqual(payload.to, [recipient]);
  assert.ok(!JSON.stringify(payload).includes(key));
  for (const part of [payload.text, payload.html]) {
    assert.ok(part.includes(`https://nova.axiomcreative.xyz/verify-email#token=${token}`));
  }
  assert.equal(await notifyAccount(`${recipient}\r\nBcc: other@example.test`, 'welcome'), false);
  assert.equal(requests.length, 2);
  for (const locale of ['id', 'en']) {
    await mailer.sendMessage(recipient, transactionalEmail('reset', locale, token));
    await mailer.sendMessage(recipient, transactionalEmail('googleRecovery', locale));
    for (const kind of ['welcome', 'passwordChanged', 'newDevice', 'googleConnected', 'googleDisconnected', 'emailChanged', 'securityAlert']) {
      assert.equal(await notifyAccount(recipient, kind, locale), true);
    }
  }
  for (const entry of requests.slice(2)) {
    assert.equal(entry.url, 'https://api.resend.com/emails');
    const sent = await entry.json();
    assert.equal(sent.from, `Nova <${from}>`);
    assert.deepEqual(sent.to, [recipient]);
    assert.equal(sent.reply_to, undefined);
    assert.doesNotMatch(JSON.stringify(sent), /@gmail\.com|personal@example\.test|mailto:/i);
  }
  const beforeFailure = requests.length;
  refuse = true;
  assert.equal(await notifyAccount(recipient, 'passwordChanged'), false);
  assert.equal(requests.length, beforeFailure + 1);
  assert.ok(!JSON.stringify(logs).includes(key) && !JSON.stringify(logs).includes(recipient));
});
