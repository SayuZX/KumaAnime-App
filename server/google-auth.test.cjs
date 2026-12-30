'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {createRequire} = require('node:module');
const {once} = require('node:events');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join, resolve} = require('node:path');
const {generateKeyPairSync, randomBytes, randomUUID, sign} = require('node:crypto');
const {setTimeout: delay} = require('node:timers/promises');
const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
const {OAuth2Client} = require('google-auth-library');
const {privateKey, publicKey} = generateKeyPairSync('rsa', {modulusLength: 2048});
const audience = '123456-nova-fixture.apps.googleusercontent.com';
const encode = data => Buffer.from(JSON.stringify(data)).toString('base64url');
const host = process.env.FIREBASE_AUTH_EMULATOR_HOST;
const isolated = /^127\.0\.0\.1:\d+$/.test(host) && process.env.GCLOUD_PROJECT === 'demo-nova-nchat';
const dir = mkdtempSync(join(tmpdir(), 'nova-google-'));
process.env.NOVA_DATABASE = join(dir, 'test.sqlite');
process.env.NOVA_GOOGLE_CLIENT_ID = audience;
process.env.NOVA_REGISTRATION_SECRET = randomBytes(32).toString('hex');
delete process.env.NOVA_MAIL_PROVIDER;
delete process.env.NOVA_REGISTRATION_DIRECT;
delete process.env.NOVA_REGISTRATION_MAIL_KEY;
delete process.env.NOVA_SMTP_HOST;
const {googleVerifier} = require('./google-auth.cjs');
const {db, auth} = sdk('./lib/src/core/firebase.js');
const {gateway} = require('./nchat.cjs');
const {createRegistration} = require('./registration.cjs');
const actor = () => ({sub: randomUUID(), email: `${randomUUID()}@gmail.com`, email_verified: true,
  name: 'Ayu Nova', picture: 'https://lh3.googleusercontent.com/a/test'});

function token(fields) {
  const now = Math.floor(Date.now() / 1000);
  const body = `${encode({alg: 'RS256', kid: 'fixture'})}.${encode({iss: 'https://accounts.google.com',
    aud: audience, iat: now, exp: now + 1800, ...fields})}`;
  return `${body}.${sign('RSA-SHA256', Buffer.from(body), privateKey).toString('base64url')}`;
}

// Use the real Google verifier with a local public certificate instead of external accounts or keys.
test.before(() => {
  test.mock.method(OAuth2Client.prototype, 'getFederatedSignonCertsAsync', async () => ({
    certs: {fixture: publicKey.export({type: 'spki', format: 'pem'})},
  }));
});
test.after(async () => {
  test.mock.restoreAll();
  await db.terminate();
  rmSync(dir, {recursive: true, force: true});
});

test('Google ID verification binds signature, audience, issuer, expiry and subject, not email alone', async () => {
  const google = actor();
  const verify = googleVerifier();
  const original = token(google);
  const parts = original.split('.');
  parts[2] = `${parts[2][0] === 'A' ? 'B' : 'A'}${parts[2].slice(1)}`;
  for (const invalid of [parts.join('.'), token({...google, sub: ''}), token({...google, aud: 'another-app'}),
    token({...google, iss: 'https://example.test'}), token({...google, exp: Math.floor(Date.now() / 1000) - 1})]) {
    await assert.rejects(verify(invalid), {code: 'unauthenticated', message: 'invalid_google_token'});
  }
  await assert.rejects(googleVerifier('')(original), {code: 'unavailable'});
  assert.equal((await verify(original)).authoritative, true);
  for (const [extra, expected] of [[{email_verified: false}, false], [{email: 'reader@example.test'}, false],
    [{email: 'reader@example.test', hd: 'example.test'}, true], [{email: 'reader@example.test', hd: 'example.test', email_verified: false}, false]]) {
    assert.equal((await verify(token({...google, ...extra}))).authoritative, expected);
  }
  const privateProfile = await verify(token({...google, name: google.email, picture: 'https://example.test/avatar'}));
  assert.equal(privateProfile.name, '');
  assert.equal(privateProfile.photo, '');
});

test('gateway binds Google to one Firebase UID, preserves privacy, requires reauthentication and revokes on unlink',
  {skip: !isolated, timeout: 20000}, async t => {
    const accounts = new Set();
    const active = gateway({mode: 'active'});
    active.server.listen(0, '127.0.0.1');
    await once(active.server, 'listening');
    t.after(async () => {
      active.stopLive();
      await new Promise(resolve => active.server.close(resolve));
      for (const uid of accounts) await auth.deleteUser(uid);
    });
    async function firebase(action, data) {
      const res = await fetch(`http://${host}/identitytoolkit.googleapis.com/v1/accounts:${action}?key=demo`, {
        method: 'POST', headers: {'Content-Type': 'application/json'}, redirect: 'error',
        body: JSON.stringify({...data, returnSecureToken: true}),
      });
      const reply = await res.json();
      assert.equal(res.status, 200, `${action}: ${reply.error?.message ?? res.status}`);
      accounts.add(reply.localId);
      return {uid: reply.localId, token: reply.idToken, device: randomBytes(32).toString('base64url') + '='};
    }
    const login = fields => firebase('signInWithIdp', {requestUri: 'http://127.0.0.1/',
      postBody: new URLSearchParams({providerId: 'google.com', id_token: token(fields)}).toString()});
    async function post(account, path, data, expected = 200) {
      const response = await fetch(`http://127.0.0.1:${active.server.address().port}/v2/${path}`, {
        method: 'POST', redirect: 'error', headers: {'Content-Type': 'application/json',
          Authorization: `Bearer ${account.token}`, 'X-Nova-Session': account.device}, body: JSON.stringify(data),
      });
      const reply = await response.json();
      assert.equal(response.status, expected, `${path}: ${reply.error?.message ?? response.status}`);
      return reply.result ?? reply.error;
    }
    const start = (guest, fields) => post(guest, 'auth/google', {idToken: token(fields), locale: 'id'});
    const security = (who, action, body = {}, status) => post(who, 'nchatSecurity', {owner: who.uid, action, ...body}, status);
    const device = {model: 'Phone', os: 'Android', platform: 'android', version: '1'};
    const guest = await firebase('signUp', {});
    const google = actor();
    const profile = db.doc(`users/${guest.uid}`);
    await profile.create({uid: guest.uid, role: 'guest', anonymous: true, nchatSetup: 'linking', nchatSetupHandle: 'not_active'});
    await post(guest, 'auth/google', {email: google.email, idToken: token(google), locale: 'en'}, 400);
    const registered = await start(guest, google);
    assert.deepEqual(registered, {status: 'ready', uid: guest.uid, needsProfile: true});
    const primary = await login(google);
    assert.equal(primary.uid, guest.uid);
    assert.equal((await auth.getUserByProviderUid('google.com', google.sub)).uid, primary.uid);
    assert.equal((await auth.getUser(primary.uid)).emailVerified, true);
    const member = (await post(primary, 'data', {path: profile.path})).docs[0].data;
    assert.equal(member.username, '');
    assert.equal(member.nchatSetup, 'profile');
    assert.equal(member.nchatSetupHandle, undefined);
    assert.equal(member.avatarUrl, google.picture);
    assert.equal(member.displayName, google.name);
    assert.equal((await db.doc(`${profile.path}/nchatSettings/account`).get()).get('values').avatarPrivacy, 'friends');
    await security(primary, 'register', device);
    await post(primary, 'auth/google/unlink', {locale: 'id'}, 412);
    assert.ok((await auth.getUser(primary.uid)).providerData.some(p => p.providerId === 'google.com'));
    await profile.update({username: 'reader', displayName: 'Edited', nchatSetup: 'complete', subscriptionLifetime: true});
    const other = await firebase('signUp', {});
    assert.deepEqual(await start(other, {...google, email: `${randomUUID()}@gmail.com`}),
      {status: 'ready', uid: primary.uid, needsProfile: false});
    assert.equal((await profile.get()).get('displayName'), 'Edited');
    assert.equal((await profile.get()).get('subscriptionLifetime'), true);
    const second = await login(google);
    assert.equal((await security(second, 'register', {...device, model: 'Tablet'})).rows.length, 2);
    const collision = {...google, sub: randomUUID()};
    assert.equal((await start(other, collision)).status, 'link');
    assert.equal((await auth.getUserByEmail(google.email)).uid, guest.uid);

    const untrusted = {...actor(), email: `${randomUUID()}@example.test`};
    assert.deepEqual(await start(other, untrusted), {status: 'verify', email: untrusted.email});
    await assert.rejects(auth.getUserByEmail(untrusted.email), {code: 'auth/user-not-found'});
    let otp;
    const challenge = createRegistration({auth, db, deliver: async (_, code) => { otp = code; }});
    const claims = await auth.verifyIdToken(other.token);
    const verify = (action, fields) => challenge.run(claims, {owner: other.uid, email: untrusted.email, action, ...fields}, '127.0.0.1');
    await verify('send', {locale: 'en'});
    await verify('verify', {code: otp});
    assert.equal((await start(other, untrusted)).uid, other.uid);

    const linkGoogle = actor();
    const password = {email: linkGoogle.email, password: randomUUID()};
    const owner = await firebase('signUp', password);
    await auth.updateUser(owner.uid, {emailVerified: true});
    await db.doc(`users/${owner.uid}`).create({uid: owner.uid, anonymous: false, provider: 'password', username: 'nova_reader'});
    owner.token = (await firebase('signInWithPassword', password)).token;
    const fresh = await firebase('signUp', {});
    assert.equal((await start(fresh, linkGoogle)).status, 'link');
    const bind = (fields, status) => post(owner, 'auth/google/link', {idToken: token(fields), locale: 'en'}, status);
    await security(owner, 'register', device);
    await bind(linkGoogle, 412);
    const reauth = async () => {
      const {proof, retryAfterMs} = await security(owner, 'begin', {credentials: true});
      await security(owner, 'resume', {proof}, 412);
      await delay(retryAfterMs);
      owner.token = (await firebase('signInWithPassword', password)).token;
      await security(owner, 'resume', {proof});
    };
    await reauth();
    await bind(google, 412);
    assert.equal((await bind(linkGoogle)).linked, true);
    assert.equal((await start(fresh, linkGoogle)).uid, owner.uid);
    const linked = await login(linkGoogle);
    assert.equal(linked.uid, owner.uid);
    await security(linked, 'register', {...device, model: 'Tablet'});
    await post(owner, 'auth/google/unlink', {locale: 'en'}, 412);
    await reauth();
    assert.equal((await post(owner, 'auth/google/unlink', {locale: 'en'})).unlinked, true);
    assert.deepEqual((await auth.getUser(owner.uid)).providerData.map(entry => entry.providerId), ['password']);
    await security(linked, 'register', device, 401);
    assert.equal((await start(fresh, linkGoogle)).status, 'link');
    assert.equal((await firebase('signInWithPassword', password)).uid, owner.uid);
  });
