'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {randomUUID, randomBytes} = require('node:crypto');
const {execFileSync} = require('node:child_process');
const {DatabaseSync} = require('node:sqlite');
const {once} = require('node:events');
const {mkdtempSync, rmSync} = require('node:fs');
const {createRequire} = require('node:module');
const {tmpdir} = require('node:os');
const {join, resolve} = require('node:path');

const project = 'demo-nova-nchat';
const emulator = 'http://127.0.0.1:9099';
const isolated = process.env.GCLOUD_PROJECT === project &&
  process.env.FIREBASE_AUTH_EMULATOR_HOST === '127.0.0.1:9099';

async function account(action, body, status = 200) {
  const response = await fetch(`${emulator}/identitytoolkit.googleapis.com/v1/accounts:${action}?key=demo`, {
    method: 'POST', redirect: 'error', headers: {'Content-Type': 'application/json'}, body: JSON.stringify(body),
  });
  const data = await response.json();
  assert.equal(response.status, status, `${action}: ${data.error?.message ?? response.status}`);
  return data;
}

async function sendLink(email, requestType, params) {
  const sent = await account('sendOobCode', {requestType, ...params});
  assert.equal(sent.email, email);
  const inbox = await fetch(`${emulator}/emulator/v1/projects/${project}/oobCodes`, {redirect: 'error'});
  assert.equal(inbox.status, 200);
  const {oobCodes} = await inbox.json();
  const own = oobCodes.find(code => code.email === email && code.requestType === requestType);
  assert.ok(own?.oobCode, `missing ${requestType} link for test account`);
  return own.oobCode;
}

const signIn = (email, password, status) => account('signInWithPassword', {email, password, returnSecureToken: true}, status);

test('verification and password recovery links are single use and retain the same Firebase identity',
  {skip: !isolated, timeout: 10000}, async t => {
    const email = `${randomUUID()}@example.test`;
    const initial = randomUUID();
    const {idToken, localId} = await account('signUp', {email, password: initial, returnSecureToken: true});
    let current = idToken;
    t.after(() => account('delete', {idToken: current}));
    const lookup = async () => (await account('lookup', {idToken: current})).users[0];
    assert.equal((await lookup()).emailVerified, false);
    const verify = await sendLink(email, 'VERIFY_EMAIL', {idToken});
    assert.equal((await account('update', {oobCode: verify})).localId, localId);
    assert.equal((await lookup()).emailVerified, true);
    assert.equal((await account('update', {oobCode: verify}, 400)).error.message, 'INVALID_OOB_CODE');

    current = (await signIn(email, initial)).idToken;
    const changed = randomUUID();
    const update = await account('update', {idToken: current, password: changed, returnSecureToken: true});
    assert.equal(update.localId, localId);
    current = update.idToken;
    await signIn(email, initial, 400);
    current = (await signIn(email, changed)).idToken;
    const oobCode = await sendLink(email, 'PASSWORD_RESET', {email});
    assert.equal((await account('resetPassword', {oobCode})).email, email);
    const recovered = randomUUID();
    await account('resetPassword', {oobCode, newPassword: recovered});
    const replay = await account('resetPassword', {oobCode, newPassword: randomUUID()}, 400);
    assert.equal(replay.error.message, 'INVALID_OOB_CODE');
    await signIn(email, changed, 400);
    const login = await signIn(email, recovered);
    current = login.idToken;
    assert.equal(login.localId, localId);
    assert.equal((await lookup()).emailVerified, true);
  });

test('standing, guarded export and confirmed deletion persist across gateway and SQLite reopen',
  {skip: !isolated, timeout: 15000}, async t => {
    const dir = mkdtempSync(join(tmpdir(), 'nova-account-'));
    const path = join(dir, 'account.sqlite');
    process.env.NOVA_DATABASE = path;
    delete process.env.NOVA_MEDIA_DIR;
    const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
    const {gateway} = require('./nchat.cjs');
    const {db, auth} = sdk('./lib/src/core/firebase.js');
    const {openStore} = require('./nova-store.cjs');
    const {sessionRevoked, bindSession, nchatSecurity} = require('./nchat-security.cjs');
    const WS = sdk('faye-websocket');
    const accounts = new Set();
    let active;
    async function start() {
      active = gateway({mode: 'active'});
      active.server.listen(0, '127.0.0.1');
      await once(active.server, 'listening');
      return `127.0.0.1:${active.server.address().port}`;
    }
    async function stop() {
      active.stopLive();
      await new Promise(resolve => active.server.close(resolve));
      active = null;
    }
    t.after(async () => {
      if (active) await stop();
      await db.terminate();
      rmSync(dir, {recursive: true, force: true});
      for (const uid of accounts) {
        await auth.deleteUser(uid).catch(error => {
          if (error.code !== 'auth/user-not-found') throw error;
        });
      }
    });
    async function create() {
      const email = `${randomUUID()}@example.test`;
      const password = randomUUID();
      const {idToken, localId: uid} = await account('signUp', {email, password, returnSecureToken: true});
      accounts.add(uid);
      await db.doc(`users/${uid}`).create({uid, role: 'member', anonymous: false, nickname: 'Nova'});
      return {uid, email, password, idToken, session: randomBytes(32).toString('base64url') + '='};
    }
    const member = await create();
    const peer = await create();
    const {uid, email, password} = member;
    const user = `users/${uid}`;
    const preferences = {swipeReply: false, hidePreview: true};
    const message = {senderId: uid, text: 'shared'};
    const ledger = {uid, amount: 20};
    const docs = {
      [`${user}/private/profile`]: {note: 'private'},
      [`${user}/nchatSettings/account`]: {values: preferences},
      [`${user}/profileBoard/post/comments/one`]: {body: 'nested'},
      'usernames/member': {uid},
      'usernames/peer': {uid: peer.uid},
      'chats/room/messages/one': message,
      'payment_transactions/one': ledger,
    };
    await db.doc(user).update({username: 'member', standing: 'at_risk'});
    for (const [key, data] of Object.entries(docs)) await db.doc(key).create(data);
    let host = await start();
    const headers = actor => ({Authorization: `Bearer ${actor.idToken}`, 'X-Nova-Session': actor.session});
    async function post(actor, endpoint, data, status = 200) {
      const response = await fetch(`http://${host}/v2/${endpoint}`, {
        method: 'POST', redirect: 'error', headers: {'Content-Type': 'application/json', ...headers(actor)},
        body: JSON.stringify(data),
      });
      const reply = await response.json();
      assert.equal(response.status, status, `${data.action ?? endpoint}: ${reply.error?.message ?? response.status}`);
      return reply.result ?? reply.error;
    }
    const action = (name, data = {}, status, actor = member) =>
      post(actor, 'nchatSecurity', {owner: uid, action: name, ...data}, status);
    const details = {model: 'Phone', platform: 'android', os: 'Android', version: '1'};
    await action('register', details);
    assert.equal((await post(member, 'data', {path: user})).docs[0].data.standing, 'at_risk');
    assert.equal((await post(peer, 'data', {path: user})).docs[0].data.standing, undefined);
    await post(member, 'data', {writes: [{op: 'update', path: user, data: {standing: 'all_good'}}]}, 403);
    assert.equal((await action('export', {}, 412)).message, 'reauth_required');
    assert.equal((await action('delete', {confirm: true}, 412)).message, 'reauth_required');
    const {proof} = await action('begin');
    member.idToken = (await signIn(email, password)).idToken;
    await action('resume', {proof});
    await action('resume', {proof}, 403);
    await action('export', {}, 403, peer);
    await action('delete', {confirm: true}, 403, peer);
    await action('delete', {confirm: false}, 400);
    assert.equal((await auth.getUser(uid)).email, email);
    const exported = await action('export');
    assert.equal(exported.uid, uid);
    assert.equal(exported.email, email);
    assert.deepEqual(exported.profile, {nickname: 'Nova', username: 'member'});
    assert.deepEqual(exported.preferences, preferences);
    assert.equal(exported.activity[0].event, 'login');
    assert.deepEqual(Object.keys(exported).sort(), ['activity', 'email', 'exportedAt', 'preferences', 'profile', 'uid']);

    const ws = new WS.Client(`ws://${host}/v2/live`, null, {headers: headers(member)});
    t.after(() => ws.close());
    await once(ws, 'open');
    const watch = () => once(ws, 'message').then(([event]) => JSON.parse(event.data).result.docs[0].data.standing);
    ws.send(JSON.stringify({id: 1, watch: {path: user}}));
    assert.equal(await watch(), 'at_risk');
    const changed = watch();
    await db.doc(user).update({standing: 'active'});
    assert.equal(await changed, 'active');
    const closed = once(ws, 'close');
    const claims = await auth.verifyIdToken(member.idToken);
    assert.deepEqual(await action('delete', {confirm: true}), {deleted: true});
    await closed;
    // The Auth emulator checks user existence on every verifyIdToken call,
    // even before the gateway consults its short-lived revocation cache.
    assert.equal((await action('register', details, 401)).message, 'invalid_session');
    await assert.rejects(auth.getUser(uid), {code: 'auth/user-not-found'});
    accounts.delete(uid);
    await signIn(email, password, 400);
    await stop();
    host = await start();
    assert.equal((await post(member, 'data', {path: user}, 401)).message, 'invalid_session');
    assert.equal((await post(peer, 'data', {path: user})).docs.length, 0);
    await stop();

    const beforeAuth = await create();
    const beforeCleanup = await create();
    for (const pending of [beforeAuth, beforeCleanup]) {
      await db.doc(`users/${pending.uid}/private/profile`).set({note: 'private'});
      await db.doc(`usernames/${pending.uid}`).set({uid: pending.uid});
    }
    const token = await auth.verifyIdToken(beforeCleanup.idToken);
    bindSession(token, beforeCleanup.session);
    const run = (action, params = {}) => nchatSecurity.run({
      auth: {uid: token.uid, token}, data: {owner: token.uid, action, ...params},
    });
    await run('register', details);
    await run('resume', await run('begin'));
    const sql = new DatabaseSync(path);
    try {
      sql.exec(`CREATE TRIGGER interrupt_cleanup BEFORE DELETE ON documents WHEN OLD.parent='users'
        BEGIN SELECT RAISE(ABORT, 'interrupted_private_cleanup'); END`);
      await assert.rejects(run('delete', {confirm: true}), /interrupted_private_cleanup/);
      sql.exec('DROP TRIGGER interrupt_cleanup');
    } finally {
      sql.close();
    }
    await assert.rejects(auth.getUser(beforeCleanup.uid), {code: 'auth/user-not-found'});
    assert.equal((await db.doc(`users/${beforeCleanup.uid}`).get()).exists, true);
    assert.equal((await db.doc(`nchat_security/${beforeCleanup.uid}`).get()).get('deleting'), true);
    await db.doc(`nchat_security/${beforeAuth.uid}`).set({deleting: true});
    await db.terminate();
    await t.test('a cold startup finishes only confirmed pending deletions, before and after Auth removal', async () => {
      execFileSync(process.execPath, ['-e', `
        const {recoverAccountDeletions} = require('./nchat-security.cjs');
        const {db} = require('../functions/lib/src/core/firebase.js');
        recoverAccountDeletions().then(recoverAccountDeletions).finally(() => db.terminate());
      `], {cwd: __dirname, timeout: 8000});
      for (const pending of [beforeAuth, beforeCleanup]) {
        await assert.rejects(auth.getUser(pending.uid), {code: 'auth/user-not-found'});
        accounts.delete(pending.uid);
      }
      assert.equal((await auth.getUser(peer.uid)).uid, peer.uid);
    });
    const reopened = openStore(path);
    try {
      const read = async key => (await reopened.doc(key).get()).data();
      for (const pending of [beforeAuth, beforeCleanup]) {
        assert.deepEqual(await read(`nchat_security/${pending.uid}`), {deleted: true});
        assert.equal(await read(`users/${pending.uid}`), undefined);
        assert.equal(await read(`users/${pending.uid}/private/profile`), undefined);
        assert.equal(await read(`usernames/${pending.uid}`), undefined);
      }
      const tombstone = await read(`nchat_security/${uid}`);
      assert.deepEqual(tombstone, {deleted: true});
      assert.equal(sessionRevoked(tombstone, claims), true);
      for (const {path: key} of reopened.exportRows()) {
        assert.ok(key !== user && !key.startsWith(`${user}/`), 'private account subtree must be removed');
      }
      assert.equal(await read('usernames/member'), undefined);
      assert.equal((await read('usernames/peer')).uid, peer.uid);
      assert.equal((await read(`users/${peer.uid}`)).uid, peer.uid);
      assert.deepEqual(await read('chats/room/messages/one'), message);
      assert.deepEqual(await read('payment_transactions/one'), ledger);
    } finally {
      await reopened.terminate();
    }
  });
