'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {randomBytes, randomUUID} = require('node:crypto');
const {notifyAccount, registrationConfig} = require('./registration-mail.cjs');

// This file runs in a separate node:test process to isolate the process-wide mail configuration.
test('Resend validates the sender, fixes the request destination and keeps authorization and delivery failures private', async t => {
  const key = randomBytes(32).toString('hex');
  const domain = 'mail.nova.axiomcreative.xyz';
  const from = `noreply@${domain}`;
  const recipient = `${randomUUID()}@example.test`;
  Object.assign(process.env, {NOVA_MAIL_PROVIDER: 'resend', NOVA_REGISTRATION_FROM: from,
    NOVA_REGISTRATION_SECRET: randomBytes(32).toString('hex'), NOVA_REGISTRATION_MAIL_KEY: key});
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
  const {mailer} = registrationConfig();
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
  refuse = true;
  assert.equal(await notifyAccount(recipient, 'passwordChanged'), false);
  assert.equal(requests.length, 3);
  assert.ok(!JSON.stringify(logs).includes(key) && !JSON.stringify(logs).includes(recipient));
});
