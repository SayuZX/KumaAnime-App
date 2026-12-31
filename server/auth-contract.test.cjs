'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {createHash, generateKeyPairSync, randomBytes, randomUUID, sign} = require('node:crypto');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join, resolve} = require('node:path');
const {once} = require('node:events');
const {createRequire} = require('node:module');
const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
const {OAuth2Client} = require('google-auth-library');
const folder = mkdtempSync(join(tmpdir(), 'nova-auth-contract-'));
const audience = '123456-nova-contract.apps.googleusercontent.com';
Object.assign(process.env, {NOVA_DATABASE: join(folder, 'auth.sqlite'), NOVA_GOOGLE_CLIENT_ID: audience,
  NOVA_REGISTRATION_SECRET: randomBytes(32).toString('hex'), NOVA_MAIL_PROVIDER: 'resend',
  NOVA_REGISTRATION_MAIL_KEY: randomUUID(), NOVA_REGISTRATION_FROM: 'noreply@mail.nova.axiomcreative.xyz'});
delete process.env.NOVA_MEDIA_DIR;
const {db, auth} = sdk('./lib/src/core/firebase.js');
const {gateway} = require('./nchat.cjs');
const {sessionState} = require('./nchat-security.cjs');
const {mailer} = require('./registration-mail.cjs').registrationConfig();
const digest = value => createHash('sha256').update(value).digest('hex');
const deviceKey = () => randomBytes(32).toString('base64url') + '=';
const device = {model: 'Phone', platform: 'android', os: 'Android', version: '1'};
const user = (uid, email) => ({uid, email, emailVerified: !!email, providerData: email ? [{providerId: 'password', uid: email}] : [],
  metadata: {creationTime: '2020-01-01'}, tokensValidAfterTime: '2020-01-01'});
const guest = uid => ({uid, firebase: {sign_in_provider: 'anonymous'}});
const login = (account, key = deviceKey()) => ({uid: account.uid, email: account.email, email_verified: true,
  auth_time: Math.floor(Date.now() / 1000) - 10, firebase: {sign_in_provider: 'password'}, key});
const missing = () => { throw Object.assign(new Error('account missing'), {code: 'auth/user-not-found'}); };

// Exercise the actual gateway and SQLite transactions with narrow test doubles only
// at the external identity/mail boundaries. No emulator, network identities or real mail.
let active;
let endpoint;
const credentials = new Map();
async function start() {
  active = gateway({mode: 'active'});
  active.server.listen(0, '127.0.0.1');
  await once(active.server, 'listening');
  endpoint = `http://127.0.0.1:${active.server.address().port}/v2/`;
}
async function stop() {
  active.stopLive();
  await new Promise(resolve => active.server.close(resolve));
}
test.before(start);
test.after(async () => {
  await stop();
  await db.terminate();
  rmSync(folder, {recursive: true, force: true});
});
test.beforeEach(t => {
  t.mock.method(auth, 'verifyIdToken', async token => {
    const entry = credentials.get(token);
    if (!entry) missing();
    const {key, ...claims} = entry;
    return claims;
  });
  t.mock.method(mailer, 'verify', async () => true);
});
async function request(actor, path, body, expected = 200) {
  const headers = {'Content-Type': 'application/json'};
  if (actor) {
    const credential = randomUUID();
    credentials.set(credential, actor);
    headers.Authorization = `Bearer ${credential}`;
    if (actor.key) headers['X-Nova-Session'] = actor.key;
  }
  const res = await fetch(endpoint + path, {method: 'POST', body: JSON.stringify(body), headers, redirect: 'error'});
  const payload = await res.json();
  if (expected) assert.equal(res.status, expected, `${path}: ${payload.error?.message ?? res.status}`);
  return payload.result ?? payload.error;
}
const security = (who, action, params = {}, status) => request(who, 'nchatSecurity', {action, owner: who.uid, ...params}, status);

function signedIdentity(t) {
  const {privateKey, publicKey} = generateKeyPairSync('rsa', {modulusLength: 2048});
  t.mock.method(OAuth2Client.prototype, 'getFederatedSignonCertsAsync', async () => ({certs: {
    contract: publicKey.export({type: 'spki', format: 'pem'}),
  }}));
  return google => {
    const iat = Math.floor(Date.now() / 1000);
    const encoded = [{alg: 'RS256', kid: 'contract'}, {iss: 'https://accounts.google.com', aud: audience,
      iat, exp: iat + 3600, email_verified: true, ...google}].map(v => Buffer.from(JSON.stringify(v)).toString('base64url')).join('.');
    return {idToken: `${encoded}.${sign('RSA-SHA256', Buffer.from(encoded), privateKey).toString('base64url')}`, locale: 'en'};
  };
}

test('Google registration survives restart, reuses subject despite a changed email and refuses a duplicate', async t => {
  const jwt = signedIdentity(t);
  const identity = {sub: randomUUID(), email: `${randomUUID()}@gmail.com`, name: 'Ayu Nova', picture: 'https://lh3.googleusercontent.com/test'};
  const account = user(randomUUID());
  const actor = guest(account.uid);
  const path = `users/${actor.uid}`;
  const notices = [];
  t.mock.method(mailer, 'sendMessage', async (_, message) => notices.push(message.subject));
  t.mock.method(auth, 'getUser', async uid => uid === account.uid ? account : missing());
  t.mock.method(auth, 'getUserByEmail', async email => email === account.email ? account : missing());
  t.mock.method(auth, 'getUserByProviderUid', async (provider, sub) =>
    account.providerData.some(p => p.providerId === provider && p.uid === sub) ? account : missing());
  const link = t.mock.method(auth, 'updateUser', async (uid, patch) => {
    assert.equal(uid, account.uid);
    assert.equal(patch.providerToLink.uid, identity.sub);
    return Object.assign(account, {email: patch.email, emailVerified: patch.emailVerified, providerData: [patch.providerToLink]});
  });
  await db.doc(path).create({uid: actor.uid, anonymous: true, role: 'guest', nchatSetupHandle: 'unused', nchatSetup: 'linking'});
  const other = guest(randomUUID());
  const startGoogle = (who, fields) => request(who, 'auth/google', jwt(fields));
  const unproven = {...identity, email: 'reader@example.test'};
  assert.deepEqual(await startGoogle(actor, unproven), {status: 'verify', email: unproven.email});
  assert.equal(link.mock.callCount(), 0);
  await request(actor, 'auth/google', {...jwt(identity), uid: other.uid}, 400);
  assert.deepEqual(await startGoogle(actor, identity), {status: 'ready', uid: actor.uid, needsProfile: true});
  assert.ok(account.emailVerified);
  const signedIn = {...login(account), firebase: {sign_in_provider: 'google.com', identities: {'google.com': [identity.sub]}}};
  const profile = (await request(signedIn, 'data', {path})).docs[0].data;
  assert.equal(profile.nchatSetup, 'profile');
  assert.equal(profile.nchatSetupHandle, undefined);
  assert.equal(profile.username, '');
  assert.equal(profile.displayName, identity.name);
  assert.equal(profile.avatarUrl, identity.picture);
  assert.equal(profile.googlePhotoUrl, identity.picture);
  assert.equal((await db.doc(`${path}/nchatSettings/account`).get()).get('values').avatarPrivacy, 'friends');
  assert.deepEqual(notices, ['Welcome to Nova']);
  await security(signedIn, 'register', device);
  await request(signedIn, 'auth/google/unlink', {locale: 'en'}, 412);
  await request({...signedIn, firebase: {...signedIn.firebase, identities: {'google.com': [randomUUID()]}}}, 'data', {path}, 401);
  await db.doc(path).update({displayName: 'Edited', username: 'ayu', nchatSetup: 'profile', subscriptionLifetime: true,
    avatar: '', avatarUrl: '', photoURL: ''});
  await stop();
  await start();
  assert.deepEqual(await startGoogle(other, {...identity, email: 'changed@example.test'}),
    {status: 'ready', uid: actor.uid, needsProfile: false});
  assert.equal((await startGoogle(other, {...identity, sub: randomUUID()})).status, 'link');
  assert.equal(link.mock.callCount(), 1);
  const saved = (await db.doc(path).get()).data();
  assert.equal(saved.displayName, 'Edited');
  assert.equal(saved.nchatSetup, 'profile');
  assert.equal(saved.avatarUrl, '');
  assert.equal(saved.googlePhotoUrl, identity.picture);
  assert.equal(saved.subscriptionLifetime, true);
  assert.ok(!JSON.stringify(saved).includes(identity.sub));
});

test('linking a guest preserves the uploaded avatar and offers the verified Google photo only to its owner', async t => {
  const jwt = signedIdentity(t);
  const identity = {sub: randomUUID(), email: `${randomUUID()}@gmail.com`, picture: 'https://lh3.googleusercontent.com/profile'};
  const account = user(randomUUID());
  const profile = db.doc(`users/${account.uid}`);
  const existing = 'https://example.org/portrait.webp';
  await profile.create({uid: account.uid, role: 'guest', anonymous: true, avatar: existing, photoURL: ''});
  t.mock.method(mailer, 'sendMessage', async () => {});
  t.mock.method(auth, 'getUser', async uid => uid === account.uid ? account : missing());
  t.mock.method(auth, 'getUserByEmail', async () => missing());
  t.mock.method(auth, 'getUserByProviderUid', async () => missing());
  t.mock.method(auth, 'updateUser', async (_, patch) => Object.assign(account, {
    email: patch.email, emailVerified: patch.emailVerified, providerData: [patch.providerToLink],
  }));
  await request(guest(account.uid), 'auth/google', jwt(identity));
  const saved = (await profile.get()).data();
  assert.equal(saved.avatar, existing);
  assert.equal(saved.avatarUrl, existing);
  assert.equal(saved.photoURL, existing);
  assert.equal(saved.googlePhotoUrl, identity.picture);
});

test('an email collision requires a new password auth_time; unlink consumes a separate proof and revokes sessions', async t => {
  const jwt = signedIdentity(t);
  const identity = {sub: randomUUID(), email: `${randomUUID()}@gmail.com`, picture: 'https://lh3.googleusercontent.com/member'};
  const account = user(randomUUID(), identity.email);
  const owner = login(account);
  const path = `users/${owner.uid}`;
  await db.doc(path).create({uid: account.uid, username: 'member1', anonymous: false, provider: 'password', avatar: 'custom'});
  const notices = [];
  t.mock.method(mailer, 'sendMessage', async (_, message) => notices.push(message.subject));
  t.mock.method(auth, 'getUser', async uid => uid === account.uid ? account : missing());
  t.mock.method(auth, 'getUserByEmail', async () => account);
  t.mock.method(auth, 'getUserByProviderUid', async () => missing());
  const revoke = t.mock.method(auth, 'revokeRefreshTokens', async uid => assert.equal(uid, owner.uid));
  const update = t.mock.method(auth, 'updateUser', async (uid, patch) => {
    assert.equal(uid, owner.uid);
    if (patch.providerToLink) account.providerData.push(patch.providerToLink);
    else {
      assert.deepEqual(patch.providersToUnlink, ['google.com']);
      account.providerData = account.providerData.filter(p => p.providerId !== 'google.com');
    }
    return account;
  });
  assert.equal((await request(guest(randomUUID()), 'auth/google', jwt(identity))).status, 'link');
  await security(owner, 'register', device);
  const authenticate = async () => {
    const {proof} = await security(owner, 'begin', {credentials: true});
    await security(owner, 'resume', {proof}, 412);
    owner.auth_time = Math.max(owner.auth_time, Math.floor(Date.now() / 1000)) + 1;
    await security(owner, 'resume', {proof});
    await security(owner, 'resume', {proof}, 403);
  };
  await request(owner, 'auth/google/link', jwt(identity), 412);
  assert.equal(update.mock.callCount(), 0);
  await authenticate();
  await request(owner, 'auth/google/link', jwt({...identity, email: 'different@gmail.com'}), 412);
  assert.deepEqual(await request(owner, 'auth/google/link', jwt(identity)), {linked: true});
  assert.equal(account.providerData[1].uid, identity.sub);
  assert.equal((await db.doc(path).get()).get('avatar'), 'custom');
  assert.equal((await db.doc(path).get()).get('googlePhotoUrl'), identity.picture);
  await request(owner, 'auth/google/unlink', {locale: 'en'}, 412);
  await authenticate();
  assert.deepEqual(await request(owner, 'auth/google/unlink', {locale: 'en'}), {unlinked: true});
  assert.equal(revoke.mock.callCount(), 1);
  assert.deepEqual(account.providerData.map(p => p.providerId), ['password']);
  assert.deepEqual(notices, ['Google connected to Nova', 'Google disconnected from Nova']);
  assert.equal((await db.doc(`nchat_security/${owner.uid}`).get()).get('googleSubject'), undefined);
  assert.equal((await db.doc(path).get()).get('googlePhotoUrl'), undefined);
  await security(owner, 'register', device, 401);
});

test('generic recovery, parallel single-use reset, expiry, audit, and remote revocation at the gateway', async t => {
  const account = user(randomUUID(), `${randomUUID()}@example.test`);
  const other = user(randomUUID(), `${randomUUID()}@example.test`);
  const googleOnly = user(randomUUID(), `${randomUUID()}@example.test`);
  googleOnly.providerData = [{providerId: 'google.com', uid: randomUUID()}];
  const users = [account, other, googleOnly];
  t.mock.method(auth, 'getUserByEmail', async email => users.find(user => user.email === email) ?? missing());
  t.mock.method(auth, 'getUser', async uid => users.find(user => user.uid === uid) ?? missing());
  const newPassword = randomUUID();
  const update = t.mock.method(auth, 'updateUser', async (uid, patch) => {
    assert.equal(uid, account.uid);
    assert.ok(patch.password === newPassword);
    return account;
  });
  const revoke = t.mock.method(auth, 'revokeRefreshTokens', async uid => assert.equal(uid, account.uid));
  const inbox = new Map();
  const sent = new Map(users.map(item => [item.email, Promise.withResolvers()]));
  t.mock.method(mailer, 'sendMessage', async (address, message) => {
    inbox.set(address, message);
    if (/Reset your Nova password|Sign in to Nova with Google/.test(message.subject)) sent.get(address)?.resolve();
  });
  const phone = login(account), tablet = login(account);
  await security(phone, 'register', device);
  assert.equal((await security(tablet, 'register', {...device, model: 'Tablet'})).rows.length, 2);
  assert.equal(inbox.get(account.email)?.subject, 'New sign-in to Nova');
  const forgot = (email, status) => request(null, 'auth/password/forgot', {email, locale: 'en'}, status);
  const unknown = await forgot(`${randomUUID()}@example.test`);
  const alias = randomUUID().replaceAll('-', '');
  assert.deepEqual(await forgot(`${alias}+one@gmail.com`), unknown);
  await forgot(`${alias.slice(0, 4)}.${alias.slice(4)}@gmail.com`, 429);
  for (const row of users) {
    assert.deepEqual(await forgot(row.email), unknown);
    await sent.get(row.email).promise;
  }
  assert.match(inbox.get(googleOnly.email).text, /accounts.google.com\/signin\/recovery/);
  assert.doesNotMatch(inbox.get(googleOnly.email).text, /#token=/);
  await forgot(account.email, 429);
  const token = who => inbox.get(who.email).text.match(/reset-password#token=([\w-]{43})/)[1];
  const valid = token(account);
  const reset = (value, expected) => request(null, 'auth/password/reset', {password: newPassword, token: value}, expected);
  await db.doc(`account_recovery/account_${other.uid}`).update({expiresAt: Date.now() - 1});
  assert.equal((await reset(token(other), 400)).message, 'expired');
  await stop();
  await start();
  const results = await Promise.all([reset(valid, null), reset(valid, null)]);
  assert.equal(results.filter(result => result.updated && result.uid === account.uid).length, 1);
  assert.equal(results.filter(result => result.message === 'expired').length, 1);
  assert.equal((await reset(valid, 400)).message, 'expired');
  assert.equal(update.mock.callCount(), 1);
  assert.equal(revoke.mock.callCount(), 1);
  assert.equal(inbox.get(account.email).subject, 'Your Nova password changed');
  for (const actor of [phone, tablet]) await security(actor, 'register', device, 401);
  const state = (await db.doc(`nchat_security/${account.uid}`).get()).data();
  assert.equal(state.rows.length, 0);
  assert.equal(state.activity[0].event, 'password_reset');
  assert.ok(!JSON.stringify(state).includes(newPassword) && !JSON.stringify(state).includes(valid));
});

test('fresh Google credentials are required before adding the first Nova password', async t => {
  const account = user(randomUUID(), `${randomUUID()}@example.test`);
  const subject = randomUUID();
  account.providerData = [{providerId: 'google.com', uid: subject}];
  const owner = {...login(account), firebase: {sign_in_provider: 'google.com', identities: {'google.com': [subject]}}};
  await db.doc(`nchat_security/${owner.uid}`).set(sessionState({googleSubject: digest(subject)}));
  t.mock.method(mailer, 'sendMessage', async (_, message) => assert.equal(message.subject, 'Your Nova password changed'));
  t.mock.method(auth, 'getUser', async () => account);
  const update = t.mock.method(auth, 'updateUser', async (uid, input) => {
    assert.equal(uid, owner.uid);
    assert.deepEqual(Object.keys(input), ['password']);
    return account;
  });
  t.mock.method(auth, 'revokeRefreshTokens', async uid => assert.equal(uid, owner.uid));
  const change = status => request(owner, 'auth/password/change', {password: randomUUID()}, status);
  await security(owner, 'register', device);
  await change(412);
  assert.equal(update.mock.callCount(), 0);
  const {proof} = await security(owner, 'begin', {credentials: true});
  owner.auth_time = Math.floor(Date.now() / 1000) + 1;
  await security(owner, 'resume', {proof});
  assert.equal((await change()).updated, true);
  assert.equal(update.mock.callCount(), 1);
});
