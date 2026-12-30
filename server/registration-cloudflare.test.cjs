'use strict';

const {test} = require('node:test');
const assert = require('node:assert/strict');
const {randomBytes, randomUUID} = require('node:crypto');
const {once} = require('node:events');
const {mkdtempSync, rmSync, writeFileSync} = require('node:fs');
const {createRequire} = require('node:module');
const {tmpdir} = require('node:os');
const {join, resolve} = require('node:path');
const {mailbox, registrationConfig} = require('./registration-mail.cjs');
const {createRegistration, mountRegistration} = require('./registration.cjs');
const {cloudflareSender} = require('./cloudflare-mail.cjs');
const {openStore} = require('./nova-store.cjs');
const express = createRequire(resolve(__dirname, '../functions/package.json'))('express');

const domain = 'mail.nova.axiomcreative.xyz';
const recipient = 'nova+test@example.test';
const config = {accountId: randomBytes(16).toString('hex'), zoneId: randomBytes(16).toString('hex'),
  token: randomBytes(32).toString('base64url'), recipient};
const root = 'https://api.cloudflare.com/client/v4';
const base = `${root}/accounts/${config.accountId}/email/sending`;
const domains = `${root}/zones/${config.zoneId}/email/sending/subdomains`;
const sending = {name: domain, enabled: true, preview_enabled: false, tag: randomBytes(16).toString('hex')};
const dnsUrl = `${domains}/${sending.tag}/dns/status`;
const dns = {records: [{name: `cf-bounce.${domain}`, type: 'MX'}], errors: []};
const limits = {recipient_mode: 'verified_only', usage: {over_quota: true}};
const queued = {message_id: randomUUID(), queued: [recipient], delivered: [], suppressed_recipients: [], permanent_bounces: []};
const ok = result => Response.json({success: true, errors: [], result});
const error = status => Response.json({success: false, errors: [{message: config.token + recipient}]}, {status});
const message = {subject: 'Nova', html: '<p>Nova</p>', text: 'Nova'};

function cloud(handle) {
  const requests = [];
  const sender = cloudflareSender(config, mailbox, async (url, init) => {
    const request = new Request(url, init);
    requests.push(request);
    assert.equal(request.redirect, 'error');
    assert.equal(new URL(request.url).origin, 'https://api.cloudflare.com');
    assert.ok(request.headers.get('authorization') === `Bearer ${config.token}`);
    assert.ok(!url.includes(recipient) && !url.includes(config.token));
    return handle(request);
  });
  return {requests, sender};
}

test('Cloudflare verifies Workers Free and the exact sending domain without sending mail or mutating settings', async () => {
  const {requests, sender} = cloud(request => {
    if (request.url === `${base}/limits`) return ok(limits);
    if (request.url === `${domains}?page=1`) return Response.json({success: true, result: [{...sending, name: 'other.test'}], result_info: {total_pages: 2}});
    if (request.url === `${domains}?page=2`) return ok([sending]);
    if (request.url === dnsUrl) return ok(dns);
    assert.fail('Unexpected endpoint');
  });
  assert.equal(await sender.probe(), true);
  assert.deepEqual(requests.map(request => request.method), ['GET', 'GET', 'GET', 'GET']);
  assert.equal(sender.accepts(), false);
  assert.equal(sender.accepts(recipient.toUpperCase()), true);
  for (const address of ['someone@example.test', 'nova@example.test', `${recipient},x@nova.test`, `${recipient}\r\nCc:x@y.test`]) {
    await assert.rejects(sender.deliver(address, message, 'id', AbortSignal.timeout(1000)), {message: 'delivery_unavailable'});
  }
  assert.equal(requests.length, 4);
});

test('Cloudflare rejects unexpected plans, disabled domains, unrecognized configuration and OTP previews', async () => {
  for (const invalid of [{accountId: '../api'}, {zoneId: ''}, {token: 'wrong\nsecret'}, {recipient: 'a@b.test,b@c.test'}]) {
    assert.throws(() => cloudflareSender({...config, ...invalid}, mailbox), /invalid_cloudflare_configuration/);
  }
  for (const [plan, domainEntry, reason] of [
    [{recipient_mode: 'arbitrary'}, sending, 'plan_not_verified_only'],
    [{}, sending, 'plan_not_verified_only'],
    [limits, {...sending, enabled: false}, 'domain_disabled'],
    [limits, {...sending, name: `sub.${domain}`}, 'domain_missing'],
    [limits, {...sending, preview_enabled: true}, 'disable_email_preview'],
    [limits, {...sending, preview_enabled: undefined}, 'disable_email_preview'],
  ]) {
    const {sender} = cloud(request => request.url.endsWith('/limits') ? ok(plan) : ok([domainEntry]));
    assert.equal(await sender.inspect(), reason);
  }
  const {sender} = cloud(request => {
    if (request.url === dnsUrl) return ok({...dns, errors: [{code: 'dkim.missing'}]});
    return request.url.endsWith('/limits') ? ok(limits) : ok([sending]);
  });
  assert.equal(await sender.inspect(), 'domain_dns_pending');
});

test('Cloudflare accepts only the intended queued or delivered recipient and never retries an ambiguous POST', async () => {
  for (const result of [queued, {...queued, queued: [], delivered: [recipient.toUpperCase()]}]) {
    const {sender, requests} = cloud(() => ok(result));
    await sender.deliver(recipient, {...message, bcc: ['unintended@example.test']}, 'id', AbortSignal.timeout(1000));
    assert.equal(requests.length, 1);
    assert.equal(requests[0].method, 'POST');
    assert.equal(requests[0].url, `${base}/send`);
    assert.deepEqual(await requests[0].json(), {...message, from: {name: 'Nova', address: `noreply@${domain}`}, to: [recipient]});
  }
  for (const reply of [() => error(401), () => error(403), () => error(409), () => error(429), () => error(503),
    () => Response.json({success: false, result: queued}), () => new Response('invalid'),
    () => ok({...queued, message_id: ''}), () => ok({...queued, permanent_bounces: [recipient]}),
    () => ok({...queued, suppressed_recipients: [recipient]}), () => ok({...queued, queued: []}),
    () => ok({...queued, queued: ['someone@example.test']}), () => { throw Error(`${recipient} ${config.token}`); }]) {
    const {sender, requests} = cloud(reply);
    await assert.rejects(sender.deliver(recipient, message, 'id', AbortSignal.timeout(1000)), {message: 'delivery_unavailable'});
    assert.equal(requests.length, 1);
  }
});

test('Cloudflare Free protects the public gate, verifies a test OTP on the original UID and discards rejected challenges', async t => {
  const dir = mkdtempSync(join(tmpdir(), 'nova-cf-'));
  const secret = randomBytes(32).toString('hex');
  writeFileSync(join(dir, 'registration.json'), JSON.stringify({secret}), {mode: 0o600});
  writeFileSync(join(dir, 'cloudflare-mail.json'), JSON.stringify(config), {mode: 0o600});
  const env = {...process.env};
  Object.assign(process.env, {NOVA_MAIL_PROVIDER: 'cloudflare', NOVA_REGISTRATION_DIRECT: '1', CREDENTIALS_DIRECTORY: dir});
  const db = openStore(':memory:');
  t.after(async () => {
    await db.terminate();
    for (const name of ['NOVA_MAIL_PROVIDER', 'NOVA_REGISTRATION_DIRECT', 'CREDENTIALS_DIRECTORY']) {
      if (env[name] == null) delete process.env[name]; else process.env[name] = env[name];
    }
    rmSync(dir, {recursive: true, force: true});
  });
  const sent = [];
  const realFetch = globalThis.fetch;
  let failPost = false;
  t.mock.method(globalThis, 'fetch', async (url, init) => {
    if (url === `${base}/limits`) return ok(limits);
    if (url === `${domains}?page=1`) return ok([sending]);
    if (url === dnsUrl) return ok(dns);
    assert.equal(url, `${base}/send`);
    sent.push(JSON.parse(init.body));
    return failPost ? error(429) : ok(queued);
  });
  const settings = registrationConfig();
  assert.ok(settings.secret === secret);
  const guest = {uid: 'original', firebase: {sign_in_provider: 'anonymous'}};
  const auth = {getUserByEmail: async () => { throw Object.assign(new Error(), {code: 'auth/user-not-found'}); }};
  const app = express();
  const stop = mountRegistration(app, {express, db, auth, config: settings, authenticate: () => guest, allow: () => true});
  const server = app.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => {stop(); server.close();});
  const url = `http://127.0.0.1:${server.address().port}/v2/registration`;
  const publicState = await realFetch(url);
  assert.equal(publicState.status, 503);
  assert.deepEqual(await publicState.json(), {ready: false, protocol: 1});
  let time = Date.now();
  const service = createRegistration({db, auth, config: settings, now: () => time});
  const run = data => service.run(guest, {owner: guest.uid, email: recipient, ...data}, '127.0.0.1');
  await assert.rejects(run({action: 'send', email: 'other@example.test', locale: 'id'}), {message: 'delivery_unavailable'});
  assert.equal((await db.collection('registration_challenges').get()).size, 0);
  assert.deepEqual(await run({action: 'send', locale: 'id'}), {retryAfter: 60});
  assert.equal(sent.length, 1);
  const code = /\b(\d{6})\b/.exec(sent[0].text)?.[1];
  assert.ok(code && sent[0].html.includes(code));
  assert.deepEqual(await run({action: 'verify', code}), {verified: true});
  await assert.rejects(run({action: 'verify', code}), {message: 'expired'});
  time += 61_000;
  failPost = true;
  await assert.rejects(run({action: 'send', locale: 'en'}), {message: 'delivery_unavailable'});
  assert.equal(sent.length, 2);
  assert.deepEqual(await run({action: 'proven'}), {verified: false});
  assert.ok((await db.collection('registration_challenges').get()).docs.every(row => row.id.startsWith('limit_')));
});
