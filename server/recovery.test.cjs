'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {execFileSync} = require('node:child_process');
const {createHash, randomBytes, randomUUID} = require('node:crypto');
const {EventEmitter, once} = require('node:events');
const {mkdtempSync, readFileSync, rmSync} = require('node:fs');
const {createRequire} = require('node:module');
const {tmpdir} = require('node:os');
const {join, resolve} = require('node:path');
const {DatabaseSync} = require('node:sqlite');
const {setTimeout: delay} = require('node:timers/promises');
const {SMTPServer} = require('smtp-server');
const nodemailer = require('nodemailer');

const project = 'demo-nova-nchat';
const emulator = process.env.FIREBASE_AUTH_EMULATOR_HOST;
const isolated = process.env.GCLOUD_PROJECT === project && /^127\.0\.0\.1:\d+$/.test(emulator);
const emailAddress = () => `${randomUUID()}@example.test`;
const session = () => `${randomBytes(32).toString('base64url')}=`;

async function account(action, body, status = 200) {
  const response = await fetch(`http://${emulator}/identitytoolkit.googleapis.com/v1/accounts:${action}?key=demo`, {
    method: 'POST', redirect: 'error', headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({...body, returnSecureToken: true}),
  });
  const data = await response.json();
  assert.equal(response.status, status, `${action}: ${data.error?.message ?? response.status}`);
  return data;
}

async function inbox(t, dir) {
  const host = 'smtp.example.test';
  const user = randomUUID(), pass = randomUUID();
  execFileSync('openssl', ['req', '-new', '-newkey', 'rsa:2048', '-x509', '-nodes', '-days', '1',
    '-subj', `/CN=${host}`, '-addext', `subjectAltName=DNS:${host}`, '-keyout', 'server.key', '-out', 'server.crt'],
  {cwd: dir, stdio: 'ignore'});
  const cert = readFileSync(join(dir, 'server.crt'));
  const mail = [], arrivals = new EventEmitter();
  const smtp = new SMTPServer({
    cert, key: readFileSync(join(dir, 'server.key')), logger: false, disableReverseLookup: true,
    onAuth(auth, connection, done) {
      if (!connection.secure || auth.username !== user || auth.password !== pass) return done(new Error('invalid_auth'));
      done(null, {user: 'test'});
    },
    onData(stream, connection, done) {
      let raw = '';
      stream.setEncoding('utf8');
      stream.on('data', data => { raw += data; });
      stream.on('end', () => {
        if (!connection.secure || connection.user !== 'test' || connection.envelope.rcptTo.length !== 1) {
          return done(new Error('invalid_envelope'));
        }
        const email = connection.envelope.rcptTo[0].address;
        const content = raw.replace(/=\r\n/g, '').replace(/=3D/gi, '=');
        mail.push({email, content});
        arrivals.emit(email);
        done();
      });
    },
  });
  const listener = smtp.listen(0, '127.0.0.1');
  await once(listener, 'listening');
  t.after(() => new Promise(resolve => smtp.close(resolve)));
  const transport = nodemailer.createTransport;
  t.mock.method(nodemailer, 'createTransport', options => {
    assert.equal(options.host, host);
    assert.equal(options.port, 587);
    assert.equal(options.requireTLS, true);
    assert.equal(options.tls.rejectUnauthorized, true);
    // Only redirect the socket to the test server and trust its one-day certificate. Keep SMTP AUTH, STARTTLS and SNI intact.
    return transport({...options, host: '127.0.0.1', port: smtp.server.address().port, tls: {...options.tls, ca: cert}});
  });
  Object.assign(process.env, {NOVA_MAIL_PROVIDER: 'smtp', NOVA_REGISTRATION_FROM: 'noreply@mail.nova.axiomcreative.xyz',
    NOVA_REGISTRATION_SECRET: randomBytes(32).toString('hex'), NOVA_SMTP_HOST: host, NOVA_SMTP_PORT: '587',
    NOVA_SMTP_USER: user, NOVA_SMTP_PASSWORD: pass});
  async function message(email, pattern) {
    const signal = AbortSignal.timeout(3500);
    while (!signal.aborted) {
      const item = mail.find(entry => entry.email === email && pattern.test(entry.content));
      if (item) return item.content;
      await once(arrivals, email, {signal});
    }
    assert.fail('missing SMTP message');
  }
  async function token(email, page) {
    const pattern = new RegExp(`https://nova\\.axiomcreative\\.xyz/${page}#token=([A-Za-z0-9_-]{43})`);
    const content = await message(email, pattern);
    return content.match(pattern)[1];
  }
  return {mail, token, message};
}

test('real gateway + Firebase Auth emulator + SQLite + authenticated TLS mail', {skip: !isolated, timeout: 25000}, async t => {
  const dir = mkdtempSync(join(tmpdir(), 'nova-recovery-'));
  process.env.NOVA_DATABASE = join(dir, 'account.sqlite');
  delete process.env.NOVA_MEDIA_DIR;
  delete process.env.NOVA_NCHAT_OUTBOX;
  const {mail, token, message} = await inbox(t, dir);
  const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
  const {gateway} = require('./nchat.cjs');
  const {db, auth} = sdk('./lib/src/core/firebase.js');
  const users = new Set();
  let active, base;
  async function start() {
    active = gateway({mode: 'active'});
    active.server.listen(0, '127.0.0.1');
    await once(active.server, 'listening');
    base = `http://127.0.0.1:${active.server.address().port}/v2`;
  }
  async function stop() {
    active.stopLive();
    await new Promise(resolve => active.server.close(resolve));
    active = null;
  }
  t.after(async () => {
    if (active) await stop();
    await db.terminate();
    for (const uid of users) await auth.deleteUser(uid);
    rmSync(dir, {recursive: true, force: true});
  });
  await start();
  async function post(path, body, actor, expected = 200) {
    const headers = {'Content-Type': 'application/json'};
    if (actor) {
      headers.Authorization = `Bearer ${actor.idToken}`;
      headers['X-Nova-Session'] = actor.session;
    }
    const response = await fetch(`${base}/${path}`, {method: 'POST', headers, redirect: 'error', body: JSON.stringify(body)});
    const payload = await response.json();
    if (expected) assert.equal(response.status, expected, `${path}: ${payload.error?.message ?? response.status}`);
    return payload.result ?? payload.error;
  }
  async function create(guest = false) {
    const email = emailAddress(), password = randomUUID();
    const {localId: uid, idToken} = await account('signUp', guest ? {} : {email, password});
    users.add(uid);
    await db.doc(`users/${uid}`).create({uid, role: guest ? 'guest' : 'member', anonymous: guest, nickname: 'Nova'});
    return {uid, email, password, idToken, session: session()};
  }
  const register = (actor, action, data = {}, status) => post('registration',
    {owner: actor.uid, action, email: actor.email, ...data}, actor, status);
  const verify = (value, status) => post('auth/email/verify', {token: value}, null, status);
  const forgot = (email, status) => post('auth/password/forgot', {email, locale: 'en'}, null, status);
  const reset = (value, password, status) => post('auth/password/reset', {token: value, password}, null, status);
  const security = (actor, action, data = {}, status) => post('nchatSecurity', {action, owner: actor.uid, ...data}, actor, status);
  const device = {model: 'Phone', platform: 'android', os: 'Android', version: '1'};
  const signIn = (actor, password, status) => account('signInWithPassword', {email: actor.email, password}, status);
  const generic = {sent: true, retryAfter: 60};

  await t.test('guest link proves only the original UID, consumes the OTP and never creates an account', async () => {
    const actor = await create(true), other = await create(true);
    await register(actor, 'send', {locale: 'en'});
    const link = await token(actor.email, 'verify-email');
    const code = (await message(actor.email, /Nova verification code/)).match(/\r\n(\d{6})\r\n/)?.[1];
    assert.ok(code);
    assert.deepEqual(await verify(link), {verified: true});
    assert.equal((await verify(link, 400)).message, 'expired');
    assert.equal((await register(actor, 'verify', {code}, 400)).message, 'expired');
    assert.deepEqual(await register(actor, 'proven'), {verified: true});
    assert.deepEqual(await register(other, 'proven', {email: actor.email}), {verified: false});
    await assert.rejects(auth.getUserByEmail(actor.email), {code: 'auth/user-not-found'});
    const linked = await account('signUp', {idToken: actor.idToken, email: actor.email, password: actor.password});
    assert.equal(linked.localId, actor.uid);
    actor.idToken = linked.idToken;
    await register(actor, 'confirm');
    assert.equal((await auth.getUser(actor.uid)).emailVerified, true);
    await message(actor.email, /Welcome to Nova/);
  });

  await t.test('an existing unverified member confirms on the web and detects it with stale token claims', async () => {
    const actor = await create();
    await register(actor, 'send', {locale: 'id'});
    const link = await token(actor.email, 'verify-email');
    await verify(link);
    assert.equal((await auth.getUser(actor.uid)).emailVerified, true);
    assert.deepEqual(await register(actor, 'proven'), {verified: true});
    assert.equal((await verify(link, 400)).message, 'expired');
  });

  await t.test('generic forgot, durable cooldown, race-safe reset, notification and all-device revocation', async () => {
    const actor = await create();
    const second = {...actor, session: session(), idToken: (await signIn(actor, actor.password)).idToken};
    await security(actor, 'register', device);
    await security(second, 'register', {...device, model: 'Tablet'});
    const missing = emailAddress();
    assert.deepEqual(await forgot(missing), generic);
    assert.deepEqual(await forgot(actor.email), generic);
    const link = await token(actor.email, 'reset-password');
    assert.ok(!mail.some(entry => entry.email === missing));
    const password = randomUUID();
    for (const row of (await db.collection('account_recovery').get()).docs) {
      const serialized = JSON.stringify(row.data());
      assert.ok(!serialized.includes(link) && !serialized.includes(actor.email) && !serialized.includes(actor.password));
      await post('data', {path: row.ref.path}, actor, 403);
    }
    await stop();
    await start();
    for (const email of [missing, actor.email]) {
      const throttled = await forgot(email, 429);
      assert.equal(throttled.message, 'too_many_requests');
      assert.ok(throttled.details.retryAfter > 0 && throttled.details.retryAfter <= 60);
    }
    assert.equal((await reset(link, 'short', 400)).message, 'weak_password');
    assert.equal((await verify(link, 400)).message, 'expired');
    const results = await Promise.all([reset(link, password, null), reset(link, password, null)]);
    assert.deepEqual(results.find(result => result.updated), {updated: true, uid: actor.uid});
    assert.equal(results.filter(result => result.message === 'expired').length, 1);
    assert.equal((await reset(link, randomUUID(), 400)).message, 'expired');
    await message(actor.email, /Your Nova password changed/);
    await signIn(actor, actor.password, 400);
    assert.equal((await signIn(actor, password)).localId, actor.uid);
    for (const previous of [actor, second]) await security(previous, 'register', device, 401);
    const state = (await db.doc(`nchat_security/${actor.uid}`).get()).data();
    assert.equal(state.rows.length, 0);
    assert.ok(state.activity.some(item => item.event === 'password_reset'));
  });

  await t.test('an interrupted device revocation resumes on startup without retaining or resetting the password again', async () => {
    const actor = await create();
    await security(actor, 'register', device);
    await forgot(actor.email);
    const link = await token(actor.email, 'reset-password');
    const password = randomUUID();
    const sql = new DatabaseSync(process.env.NOVA_DATABASE);
    try {
      sql.exec(`CREATE TRIGGER interrupt_revocation BEFORE INSERT ON documents WHEN NEW.parent='nchat_security'
        BEGIN SELECT RAISE(ABORT, 'interrupted_revocation'); END`);
      await reset(link, password, 503);
    } finally {
      sql.exec('DROP TRIGGER IF EXISTS interrupt_revocation');
      sql.close();
    }
    const ref = db.doc(`account_recovery/account_${actor.uid}`);
    const pending = (await ref.get()).data();
    assert.equal(pending.event, 'password_reset');
    assert.ok(!JSON.stringify(pending).includes(password) && !JSON.stringify(pending).includes(link));
    assert.equal((await reset(link, randomUUID(), 400)).message, 'expired');
    const directory = await auth.getUser(actor.uid);
    await stop();
    await ref.update({dueAt: Date.now() - 1});
    const changed = new EventEmitter();
    const done = once(changed, 'recovered', {signal: AbortSignal.timeout(3000)});
    const unsubscribe = db.onChange(paths => { if (paths.includes(ref.path)) changed.emit('recovered'); });
    try {
      await start();
      await done;
    } finally {
      unsubscribe();
    }
    assert.equal((await ref.get()).get('busy'), undefined);
    assert.equal((await auth.getUser(actor.uid)).tokensValidAfterTime, directory.tokensValidAfterTime);
    const state = (await db.doc(`nchat_security/${actor.uid}`).get()).data();
    assert.equal(state.rows.length, 0);
    assert.equal(state.activity.filter(item => item.event === 'password_reset').length, 1);
    assert.equal((await signIn(actor, password)).localId, actor.uid);
  });

  await t.test('expired and reassigned tokens cannot change credentials', async () => {
    for (const scenario of ['expired', 'reassigned', 'disabled']) {
      const actor = await create();
      await forgot(actor.email);
      const link = await token(actor.email, 'reset-password');
      if (scenario === 'expired') await db.doc(`account_recovery/account_${actor.uid}`).update({expiresAt: Date.now() - 1});
      if (scenario === 'reassigned') await auth.updateUser(actor.uid, {email: emailAddress()});
      if (scenario === 'disabled') await auth.updateUser(actor.uid, {disabled: true});
      assert.equal((await reset(link, randomUUID(), 400)).message, 'expired');
    }
  });

  await t.test('Google-only forgot gives instructions; only a fresh Google reauthentication can add a first password', async () => {
    const email = emailAddress(), sub = randomUUID();
    // Firebase Auth Emulator's documented noninteractive IDP fixture, confined to the loopback demo project.
    const signInGoogle = () => account('signInWithIdp', {requestUri: 'http://127.0.0.1/',
      postBody: new URLSearchParams({providerId: 'google.com', id_token: JSON.stringify({sub, email, email_verified: true})}).toString()});
    const {localId: uid, idToken} = await signInGoogle();
    users.add(uid);
    await db.doc(`users/${uid}`).create({uid, role: 'member', anonymous: false, nickname: 'Nova'});
    const {sessionState} = require('./nchat-security.cjs');
    await db.doc(`nchat_security/${uid}`).set(sessionState({googleSubject: createHash('sha256').update(sub).digest('hex')}));
    const actor = {uid, idToken, email, session: session()};
    assert.deepEqual(await forgot(email), generic);
    const notice = await message(email, /accounts\.google\.com\/signin\/recovery/);
    assert.ok(!notice.includes('reset-password#token='));
    assert.equal((await db.doc(`account_recovery/account_${uid}`).get()).exists, false);
    const password = randomUUID();
    await security(actor, 'register', device);
    await post('auth/password/change', {password}, actor, 412);
    const {proof, retryAfterMs} = await security(actor, 'begin', {credentials: true});
    await delay(retryAfterMs);
    actor.idToken = (await signInGoogle()).idToken;
    await security(actor, 'resume', {proof});
    assert.deepEqual(await post('auth/password/change', {password}, actor), {updated: true, uid});
    assert.equal((await signIn(actor, password)).localId, uid);
    assert.ok((await auth.getUser(uid)).providerData.some(entry => entry.providerId === 'google.com' && entry.uid === sub));
  });

  await t.test('password change requires dedicated recent reauthentication and invalidates an outstanding link', async () => {
    const actor = await create();
    const password = randomUUID();
    const change = (subject, status) => post('auth/password/change', {password}, subject, status);
    await change(null, 401);
    await security(actor, 'register', device);
    assert.equal((await change(actor, 412)).message, 'reauth_required');
    await forgot(actor.email);
    const link = await token(actor.email, 'reset-password');
    const {proof, retryAfterMs} = await security(actor, 'begin', {credentials: true});
    await delay(retryAfterMs);
    actor.idToken = (await signIn(actor, actor.password)).idToken;
    await security(actor, 'resume', {proof});
    assert.deepEqual(await change(actor), {updated: true, uid: actor.uid});
    await change(actor, 401);
    assert.equal((await reset(link, randomUUID(), 400)).message, 'expired');
    await signIn(actor, actor.password, 400);
    assert.equal((await signIn(actor, password)).localId, actor.uid);
    assert.ok((await db.doc(`nchat_security/${actor.uid}`).get()).get('activity').some(item => item.event === 'password_change'));
  });
});
