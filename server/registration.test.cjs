'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {randomBytes, randomUUID} = require('node:crypto');
const {once} = require('node:events');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join, resolve} = require('node:path');
const {createRequire} = require('node:module');
const {openStore} = require('./nova-store.cjs');
const {createRegistration, assertRegistrationProven, mountRegistration} = require('./registration.cjs');
const {readData} = require('./nova-access.cjs');
const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
const guest = uid => ({uid, firebase: {sign_in_provider: 'anonymous'}});
const member = (uid, email) => ({uid, email, firebase: {sign_in_provider: 'password'}});
const email = 'reader@example.test';
const secret = randomBytes(32).toString('hex');
const providerMissing = () => { throw Object.assign(new Error(), {code: 'auth/user-not-found'}); };

function setup(t, {deliver, other, auth} = {}) {
  const directory = mkdtempSync(join(tmpdir(), 'nova-registration-'));
  const db = openStore(join(directory, 'test.sqlite'));
  t.after(async () => {
    await db.terminate();
    rmSync(directory, {recursive: true, force: true});
  });
  let time = Date.now();
  const mail = [];
  const account = {uid: 'owner', email, emailVerified: false};
  const options = {db, secret, config: {mailer: null}, now: () => time,
    deliver: deliver ?? (async (to, code, locale, id, token) => mail.push({to, code, locale, token})),
    auth: auth ?? {
      getUserByEmail: async () => other ?? providerMissing(),
      getUser: async uid => ({...account, uid}),
      updateUser: async (uid, patch) => { assert.equal(uid, account.uid); Object.assign(account, patch); },
    }};
  const client = createRegistration(options);
  const run = (action, data = {}, token = guest('owner')) => client.run(token,
    {owner: token.uid, action, email, ...(action === 'send' && {locale: 'id'}), ...data}, '127.0.0.1');
  return {mail, account, db, options, run, client, advance(ms) {time += ms;}};
}

test('server proof is private, single use and survives an anonymous link, restart and confirmation retry', async t => {
  const {mail, db, options, run, account} = setup(t);
  assert.deepEqual(await run('send', {email: ' READER@EXAMPLE.TEST '}), {retryAfter: 60});
  assert.equal(mail[0].to, email);
  const {code} = mail[0];
  assert.match(code, /^\d{6}$/);
  const rows = (await db.collection('registration_challenges').get()).docs;
  for (const doc of rows) {
    assert.doesNotMatch(JSON.stringify(doc.data()), /@example|"code"|"email"/);
    assert.ok(!JSON.stringify(doc.data()).includes(mail[0].token));
    await assert.rejects(readData(db, guest('owner'), {path: doc.ref.path}), {code: 'permission-denied'});
  }
  await assert.rejects(run('confirm', {}, member('owner', email)), {message: 'verification_required'});
  await assert.rejects(run('verify', {code}, guest('other')), {message: 'expired'});
  await assert.rejects(run('verify', {code, owner: 'owner'}, guest('other')), {message: 'account_changed'});
  const both = await Promise.allSettled([run('verify', {code}), run('verify', {code})]);
  assert.equal(both.filter(r => r.status === 'fulfilled').length, 1);
  await assert.rejects(clientLink(options, mail[0].token), {message: 'expired'});
  assert.equal((await run('proven')).verified, true);
  assert.equal((await run('proven', {email: 'different@example.test'})).verified, false);
  assert.equal((await run('proven', {}, guest('other'))).verified, false);
  const previous = process.env.NOVA_REGISTRATION_SECRET;
  process.env.NOVA_REGISTRATION_SECRET = secret;
  try {
    const check = claims => db.runTransaction(tx => assertRegistrationProven({db, tx, uid: claims.uid, claims}));
    await check(member('owner', email));
    await assert.rejects(check(member('owner', 'different@example.test')), {message: 'verification_required'});
  } finally {
    if (previous === undefined) delete process.env.NOVA_REGISTRATION_SECRET;
    else process.env.NOVA_REGISTRATION_SECRET = previous;
  }
  await assert.rejects(run('confirm'), {message: 'account_changed'});
  await assert.rejects(run('confirm', {}, member('owner', 'other@example.test')), {message: 'account_changed'});
  const resumed = createRegistration(options);
  assert.deepEqual(await resumed.run(member('owner', email), {action: 'confirm', email, owner: 'owner'}), {confirmed: true});
  assert.equal(account.emailVerified, true);
  assert.equal((await run('proven')).verified, false);
  assert.deepEqual(await run('confirm', {}, member('owner', email)), {confirmed: true});
});

const key = () => randomBytes(32).toString('base64url');
const sealed = () => randomBytes(92).toString('base64url');

test('scoped credential envelopes survive process death, duplicate sends, resend and link verification only for the owner', async t => {
  const {run, options, mail, advance, db} = setup(t, {
    auth: {getUserByEmail: async () => providerMissing(), getUser: async uid => ({uid})},
  });
  const session = key(), envelope = sealed();
  const begin = () => run('begin', {session, envelope, locale: 'id'});
  await Promise.all([begin(), begin()]);
  assert.equal(mail.length, 1);
  assert.deepEqual(await run('resume', {session}), {state: 'awaiting', retryAfter: 60});
  assert.deepEqual(await run('resume', {session}, guest('another')), {state: 'missing'});
  assert.deepEqual(await run('resume', {session: key()}), {state: 'missing'});
  await assert.rejects(run('begin', {session, envelope, password: 'plaintext', locale: 'id'}), {code: 'invalid-argument'});
  await assert.rejects(run('verify', {session: key(), code: mail[0].code}), {message: 'expired'});
  await assert.rejects(run('verify', {code: mail[0].code}), {message: 'expired'});
  advance(60_000);
  await run('resend', {session, locale: 'id'});
  assert.equal(mail.length, 2);
  await assert.rejects(clientLink(options, mail[0].token), {message: 'expired'});
  await clientLink(options, mail[1].token);
  await run('resend', {session, locale: 'id'});
  assert.equal(mail.length, 2);
  const restored = createRegistration(options);
  assert.deepEqual(await restored.run(guest('owner'), {owner: 'owner', email, action: 'resume', session}),
    {state: 'verified', envelope});
  assert.deepEqual(await run('resume', {session, email: 'someone@example.test'}), {state: 'missing'});
  for (const row of (await db.collection('registration_challenges').get()).docs) {
    await assert.rejects(readData(db, guest('owner'), {path: row.ref.path}), {code: 'permission-denied'});
  }
  advance(900_000);
  assert.deepEqual(await run('resume', {session}), {state: 'expired'});
  await run('resend', {session, locale: 'id'});
  await run('verify', {session, code: mail.at(-1).code});
  assert.equal((await run('resume', {session})).envelope, envelope);
  advance(3_600_000);
  await restored.sweep();
  assert.deepEqual(await run('resume', {session}), {state: 'missing'});
  await assert.rejects(run('resend', {session, locale: 'id'}), {message: 'registration_expired'});
});

test('a transient Firebase owner lookup can resume without consuming another OTP or sending again', async t => {
  let offline = true;
  const {run, mail} = setup(t, {auth: {getUserByEmail: async () => {
    if (offline) throw Error('offline');
    return providerMissing();
  }}});
  const session = key(), envelope = sealed();
  await run('begin', {session, envelope, locale: 'id'});
  await assert.rejects(run('verify', {session, code: mail[0].code}), {message: 'identity_unavailable'});
  offline = false;
  assert.deepEqual(await run('resume', {session}), {state: 'verified', envelope});
  assert.equal(mail.length, 1);
});

function clientLink(options, token) {
  return createRegistration(options).verifyLink(token);
}

test('link and OTP share one challenge through resend, changed email, expiry and competing verification', async t => {
  const auth = {getUserByEmail: async () => providerMissing(), getUser: async uid => ({uid})};
  const {run, options, client, mail, advance} = setup(t, {auth});
  await run('send');
  advance(60_000);
  const other = 'alternate@example.test';
  await run('send', {email: other});
  await assert.rejects(client.verifyLink(mail[0].token), {message: 'expired'});
  await assert.rejects(run('verify', {code: mail[0].code}), {message: 'expired'});
  advance(5 * 60_000);
  await assert.rejects(client.verifyLink(mail[1].token), {message: 'expired'});
  await run('send');
  const {token, code} = mail[2];
  const results = await Promise.allSettled([clientLink(options, token), run('verify', {code})]);
  assert.equal(results.filter(r => r.status === 'fulfilled').length, 1);
  await assert.rejects(client.verifyLink(token), {message: 'expired'});
  await assert.rejects(run('verify', {code}), {message: 'expired'});
  assert.deepEqual(await run('proven'), {verified: true});
  assert.deepEqual(await run('proven', {}, guest('elsewhere')), {verified: false});
  assert.deepEqual(await run('proven', {email: other}), {verified: false});
});

test('verification link rejects a conflicting, reassigned, disabled or missing identity and consumes both credentials', async t => {
  for (const user of [{uid: 'other', email}, {uid: 'owner', email: 'changed@example.test'},
    {uid: 'owner', email, disabled: true}, null]) {
    const auth = {getUserByEmail: async () => user?.email === email ? user : providerMissing(),
      getUser: async () => user ?? providerMissing()};
    const {run, client, mail} = setup(t, {auth});
    await run('send');
    await assert.rejects(client.verifyLink(mail[0].token), {message: user?.uid === 'other' ? 'email_already_in_use' : 'expired'});
    await assert.rejects(run('verify', {code: mail[0].code}), {message: 'expired'});
    assert.deepEqual(await run('proven'), {verified: false});
  }
});

test('wrong attempts commit, resend honors per-address and per-UID quotas, and expired records are swept', async t => {
  const {advance, run, client, mail, db} = setup(t);
  await run('send');
  const retry = {code: 'resource-exhausted', retryAfter: 60};
  await assert.rejects(run('send', {}, guest('other')), retry);
  await assert.rejects(run('send', {email: 'another@example.test'}), retry);
  const wrong = mail[0].code === '000000' ? '111111' : '000000';
  for (let i = 0; i < 5; i++) {
    await assert.rejects(run('verify', {code: wrong}), {message: i === 4 ? 'expired' : 'invalid_code'});
  }
  await assert.rejects(run('verify', {code: mail[0].code}), {message: 'expired'});
  await assert.rejects(client.verifyLink(mail[0].token), {message: 'expired'});
  advance(60_000);
  await run('send');
  advance(300_000);
  await assert.rejects(run('verify', {code: mail[1].code}), {message: 'expired'});
  for (let i = 0; i < 3; i++) {
    await run('send');
    advance(60_000);
  }
  await assert.rejects(run('send'), {code: 'resource-exhausted'});
  assert.equal(mail.length, 5);
  await run('verify', {code: mail.at(-1).code});
  advance(900_000);
  assert.equal((await run('proven')).verified, false);
  await assert.rejects(run('confirm', {}, member('owner', email)), {message: 'verification_required'});
  advance(3_600_000);
  await client.sweep();
  assert.equal((await db.collection('registration_challenges').get()).size, 0);
});

test('Gmail aliases share resend limits across guests but never share the delivery address or code', async t => {
  const {run, mail, advance} = setup(t);
  const target = 'nova.reader+one@gmail.com';
  await run('send', {email: target});
  assert.equal(mail[0].to, target);
  for (const address of ['novareader@gmail.com', 'nova.reader+two@googlemail.com']) {
    await assert.rejects(run('send', {email: address}, guest('another')), {code: 'resource-exhausted', retryAfter: 60});
    await assert.rejects(run('verify', {email: address, code: mail[0].code}), {message: 'expired'});
  }
  assert.equal(mail.length, 1);
  assert.deepEqual(await run('verify', {email: target, code: mail[0].code}), {verified: true});
  advance(60_000);
  await run('send', {email: 'novareader@gmail.com'}, guest('another'));
  assert.equal(mail[1].to, 'novareader@gmail.com');
  await run('send', {email: 'nova.reader@company.test'}, guest('one'));
  await run('send', {email: 'novareader@company.test'}, guest('two'));
  assert.deepEqual(mail.slice(2).map(row => row.to), ['nova.reader@company.test', 'novareader@company.test']);
});

test('existing-account routing requires control of the mailbox and does not set a new member proof', async t => {
  const {run, mail} = setup(t, {other: {uid: 'registered'}});
  assert.deepEqual(await run('send'), {retryAfter: 60});
  await assert.rejects(run('verify', {code: 'short'}), {message: 'invalid_code'});
  await assert.rejects(run('verify', {code: mail[0].code}), {message: 'email_already_in_use'});
  assert.equal((await run('proven')).verified, false);
});

test('malformed recipients, missing configuration and delivery failure never produce a usable challenge', async t => {
  const {run, options} = setup(t, {deliver: async () => { throw Error('provider details'); }});
  for (const bad of ['a\n@example.test', 'reader@example.test,other@example.test', 'bad', 'x@foo..bar']) {
    await assert.rejects(run('send', {email: bad}), {message: 'invalid_email'});
  }
  const disabled = createRegistration({...options, secret: ''});
  assert.equal(disabled.ready, false);
  await assert.rejects(disabled.run(guest('owner'), {action: 'send', owner: 'owner', email, locale: 'id'}), {message: 'registration_unavailable'});
  await assert.rejects(run('send'), {message: 'delivery_unavailable'});
  assert.equal((await run('proven')).verified, false);
});

const host = process.env.FIREBASE_AUTH_EMULATOR_HOST;
const isolated = /^127\.0\.0\.1:\d+$/.test(host) && process.env.GCLOUD_PROJECT === 'demo-nova-nchat';
test('Firebase emulator + real HTTP + SQLite: linking and confirming retain a single Nova UID', {skip: !isolated}, async t => {
  const {initializeApp, deleteApp} = sdk('firebase-admin/app');
  const {getAuth} = sdk('firebase-admin/auth');
  const app = initializeApp({projectId: 'demo-nova-nchat'}, randomUUID());
  const auth = getAuth(app);
  t.after(() => deleteApp(app));
  const {mail, options} = setup(t, {auth});
  const express = sdk('express');
  const api = express();
  const stop = mountRegistration(api, {express, ...options, allow: () => true,
    authenticate: req => auth.verifyIdToken(req.headers.authorization.slice(7))});
  api.use((error, req, res, next) => res.status(400).json({code: error.code}));
  const server = api.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => { stop(); server.close(); });
  const signup = async data => {
    const response = await fetch(`http://${host}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo`, {
      method: 'POST', headers: {'Content-Type': 'application/json'}, body: JSON.stringify({returnSecureToken: true, ...data}),
    });
    assert.equal(response.status, 200);
    return response.json();
  };
  const anonymous = await signup({});
  const address = `${randomUUID()}@example.test`;
  const endpoint = `http://127.0.0.1:${server.address().port}/v2/registration`;
  assert.deepEqual(await (await fetch(endpoint)).json(), {protocol: 1, ready: true});
  const post = async (token, action, data = {}) => {
    const response = await fetch(endpoint, {method: 'POST', headers: {'Content-Type': 'application/json', Authorization: `Bearer ${token}`},
      body: JSON.stringify({action, owner: anonymous.localId, email: address, ...data})});
    assert.equal(response.status, 200);
    return (await response.json()).result;
  };
  const session = key(), envelope = sealed();
  await post(anonymous.idToken, 'begin', {session, envelope, locale: 'en'});
  await post(anonymous.idToken, 'verify', {session, code: mail[0].code});
  assert.deepEqual(await post(anonymous.idToken, 'resume', {session}), {state: 'verified', envelope});
  const linked = await signup({idToken: anonymous.idToken, email: address, password: randomUUID()});
  assert.equal(anonymous.localId, linked.localId);
  assert.equal((await post(linked.idToken, 'confirm')).confirmed, true);
  const remaining = await options.db.collection('registration_challenges').get();
  assert.equal(remaining.docs.some(row => row.id.startsWith('draft_') || row.id.startsWith('proof_')), false);
  const account = await auth.getUserByEmail(address);
  assert.equal(account.uid, anonymous.localId);
  assert.equal(account.emailVerified, true);
  await auth.deleteUser(account.uid);
});
