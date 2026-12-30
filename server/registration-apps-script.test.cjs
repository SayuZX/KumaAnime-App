'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {createHmac, randomBytes, randomUUID} = require('node:crypto');
const {mkdtempSync, readFileSync, rmSync, writeFileSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const {runInNewContext} = require('node:vm');
const {appsScriptSender} = require('./apps-script-mail.cjs');
const {mailbox, registrationConfig, notifyAccount} = require('./registration-mail.cjs');
const {createRegistration} = require('./registration.cjs');
const {openStore} = require('./nova-store.cjs');

const deployment = `AKfycb${randomBytes(40).toString('base64url')}`;
const key = randomBytes(32).toString('hex');
const url = `https://script.google.com/macros/s/${deployment}/exec?nova_mail=v1`;
const responseUrl = 'https://script.googleusercontent.com/macros/echo?user_content_key=test';
const recipient = 'new+member@example.test';
const message = {subject: 'Kode verifikasi Nova', text: 'Nova', html: '<b>Nova</b>'};

// Run the real Google handler. Only the Google platform APIs and final mailbox are local fixtures.
function project() {
  const props = new Map();
  const state = {quota: 10, sent: [], busy: false, props, key, endpoints: []};
  const services = {
    MailApp: {
      getRemainingDailyQuota: () => state.quota,
      sendEmail(message) {
        state.sent.push(message);
        state.quota--;
        if (state.uncertain) throw Error('lost reply');
      },
    },
    PropertiesService: {
      getScriptProperties: () => ({getProperty: name => name === 'NOVA_MAIL_HMAC_V1' ? state.key : null}),
      getUserProperties: () => ({getProperty: name => props.get(name), setProperty: (name, value) => props.set(name, value)}),
    },
    Utilities: {Charset: {UTF_8: 'utf8'}, computeHmacSha256Signature: (value, signingKey, encoding) =>
      new Int8Array(createHmac('sha256', signingKey).update(value, encoding).digest())},
    LockService: {getUserLock: () => ({tryLock: () => !state.busy, releaseLock() {}})},
    ContentService: {MimeType: {JSON: 'application/json'}, createTextOutput: text => ({setMimeType: () => text})},
  };
  const handler = runInNewContext(readFileSync(join(__dirname, '../tools/nova_mail.gs'), 'utf8') + '\nnovaMail_', services);
  const responses = new Map();
  state.request = async (target, init) => {
    state.endpoints.push(init.method);
    if (init.method === 'GET') {
      assert.equal(init.redirect, 'error');
      assert.equal(init.body, undefined);
      assert.equal(init.headers, undefined);
      const data = responses.get(String(target));
      assert.ok(data);
      responses.delete(String(target));
      return Response.json(JSON.parse(data));
    }
    assert.equal(target, url);
    assert.equal(init.redirect, 'manual');
    const location = responseUrl + randomUUID();
    responses.set(location, handler({postData: {contents: init.body}}));
    return Response.redirect(location, 302);
  };
  state.send = input => {
    const payload = JSON.stringify(input);
    const mac = createHmac('sha256', key).update(payload).digest('hex');
    return JSON.parse(handler({postData: {contents: JSON.stringify({payload, mac})}}));
  };
  state.sender = appsScriptSender({deployment, key}, mailbox, state.request);
  return state;
}

test('Apps Script sends Nova OTP to a new address, consumes it once and closes the public gate when quota runs out', async t => {
  const dir = mkdtempSync(join(tmpdir(), 'nova-google-mail-'));
  const db = openStore(':memory:');
  const env = {...process.env};
  t.after(async () => {
    await db.terminate();
    for (const name of ['NOVA_MAIL_PROVIDER', 'CREDENTIALS_DIRECTORY']) {
      if (env[name] == null) delete process.env[name]; else process.env[name] = env[name];
    }
    rmSync(dir, {recursive: true, force: true});
  });
  const secret = randomBytes(32).toString('hex');
  writeFileSync(join(dir, 'registration.json'), JSON.stringify({secret}), {mode: 0o600});
  writeFileSync(join(dir, 'apps-script-mail.json'), JSON.stringify({deployment, key}), {mode: 0o600});
  Object.assign(process.env, {NOVA_MAIL_PROVIDER: 'apps-script', CREDENTIALS_DIRECTORY: dir});
  const app = project();
  t.mock.method(globalThis, 'fetch', app.request);
  const config = registrationConfig();
  assert.equal(config.secret, secret);
  const guest = {uid: 'guest-on-original-device', firebase: {sign_in_provider: 'anonymous'}};
  const auth = {getUserByEmail: async () => { throw Object.assign(Error(), {code: 'auth/user-not-found'}); }};
  const service = createRegistration({db, auth, config});
  const run = input => service.run(guest, {owner: guest.uid, email: recipient, ...input}, '192.0.2.1');
  assert.deepEqual(await Promise.all([service.isReady(), service.isReady(recipient)]), [true, true]);
  assert.deepEqual(app.endpoints, ['POST', 'GET']);
  assert.equal(app.sent.length, 0);
  assert.deepEqual(await run({action: 'send', locale: 'id'}), {retryAfter: 60});
  const first = app.sent[0];
  assert.equal(first.to, recipient);
  assert.equal(first.name, 'Nova');
  const code = /\b(\d{6})\b/.exec(first.body)[1];
  assert.ok(first.htmlBody.includes(code));
  assert.ok(first.htmlBody.includes('https://nova.axiomcreative.xyz/verify-email#token='));
  assert.deepEqual(await run({action: 'verify', code}), {verified: true});
  await assert.rejects(run({action: 'verify', code}), {message: 'expired'});
  assert.ok(![...app.props.values()].join('').includes(recipient));
  app.quota = 1;
  assert.equal(await notifyAccount('other@example.test', 'passwordChanged', 'en'), true);
  assert.equal(app.sent[1].subject, 'Your Nova password changed');
  assert.equal(await service.isReady(), false);
  await assert.rejects(run({action: 'send', email: 'more@example.test', locale: 'en'}), {message: 'delivery_unavailable'});
  assert.equal(app.sent.length, 2);
});

test('Google rejects stale, unauthorized, duplicate, multi-recipient and over-quota submissions', async () => {
  const app = project();
  const job = {version: 1, action: 'send', time: Date.now(), id: randomUUID(), to: recipient, ...message};
  app.key = randomBytes(32).toString('hex');
  assert.equal(await app.sender.probe(), false);
  assert.equal(app.send(job).status, 'invalid');
  app.key = key;
  for (const change of [{time: Date.now() - 100000}, {version: 2}, {to: 'a@a.test,b@b.test'},
    {to: recipient + '\r\nBcc:x@example.test'}, {subject: 'Nova\r\nCc: victim'}, {action: 'other'}]) {
    assert.equal(app.send({...job, ...change}).status, 'invalid');
  }
  app.busy = true;
  assert.equal(app.send(job).status, 'busy');
  app.busy = false;
  app.quota = 0;
  assert.equal(await app.sender.probe(), false);
  await assert.rejects(app.sender.deliver(recipient, message, job.id, AbortSignal.timeout(1000)), {message: 'delivery_unavailable'});
  assert.equal(app.sent.length, 0);
  app.quota = 2;
  app.uncertain = true;
  await assert.rejects(app.sender.deliver(recipient, message, job.id, AbortSignal.timeout(1000)), {message: 'delivery_unavailable'});
  assert.equal(app.send(job).status, 'duplicate');
  assert.equal(app.sent.length, 1);
});

test('an ambiguous Google response never repeats the POST or forwards OTP data on redirects', async () => {
  for (const wrong of ['../mail', `${deployment}?key=test`, 'https://example.test']) {
    assert.throws(() => appsScriptSender({key, deployment: wrong}, mailbox), /invalid_apps_script_configuration/);
  }
  for (const response of [() => Response.redirect('https://accounts.google.com/login'),
    () => Response.redirect('https://script.googleusercontent.com.other.test/macros/echo'),
    () => Response.redirect(responseUrl, 307), () => new Response('quota', {status: 429}),
    () => new Response('not authorized', {status: 401}), () => { throw Error(key + recipient); }]) {
    let requests = 0;
    const sender = appsScriptSender({deployment, key}, mailbox, async () => { requests++; return response(); });
    await assert.rejects(sender.deliver(recipient, message, randomUUID(), AbortSignal.timeout(1000)), {message: 'delivery_unavailable'});
    assert.equal(requests, 1);
  }
  const sender = appsScriptSender({deployment, key}, mailbox, async (_, init) => init.method === 'POST'
    ? Response.redirect(responseUrl) : Response.json({status: 'sent', id: randomUUID(), remaining: 1}));
  await assert.rejects(sender.deliver(recipient, message, randomUUID(), AbortSignal.timeout(1000)), {message: 'delivery_unavailable'});
});
