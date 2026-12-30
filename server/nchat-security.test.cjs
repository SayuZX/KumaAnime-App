'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {createRequire} = require('node:module');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join, resolve} = require('node:path');
const {once} = require('node:events');
const {createServer, connect} = require('node:net');
const dir = mkdtempSync(join(tmpdir(), 'nchat-security-'));
process.env.NOVA_DATABASE = join(dir, 'test.sqlite');
const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
const {db, auth} = sdk('./lib/src/core/firebase.js');
const {nchatSecurity, checkNChatSession, devicePolicy, bindSession, revokeAccountSessions, recoverAccountDeletions} = require('./nchat-security.cjs');
const {readData} = require('./nova-access.cjs');
const now = Math.floor(Date.now() / 1000);
const claims = (uid, time) => ({uid, auth_time: time, firebase: {sign_in_provider: 'password'}});
const run = (token, action, data = {}) => nchatSecurity.run({auth: {uid: token.uid, token}, data: {owner: token.uid, action, ...data}});
const register = (token, extra) => run(token, 'register', {model: 'Phone', os: 'Android', platform: 'android', version: '1', ...extra});
const verify = async token => run(token, 'resume', await run(token, 'begin'));

test.after(async () => {
  await db.terminate();
  rmSync(dir, {recursive: true, force: true});
});

test('a denied Firebase deletion stays locked without preventing other users from starting sessions', async t => {
  const uid = 'waiting-for-auth-removal';
  const state = db.doc(`nchat_security/${uid}`);
  const profile = db.doc(`users/${uid}`);
  await state.set({deleting: true});
  await profile.set({active: true});
  const progression = db.doc(`nova_progression/${uid}`);
  const receipt = progression.collection('claims').doc('rank_1');
  const ledger = db.doc(`orb_wallets/${uid}/ledger/progression_rank_1`);
  await progression.create({pinned: ['anime']});
  await receipt.create({id: 'rank_1'});
  await ledger.create({amount: 1});
  const history = db.doc('nchat_violations/removed');
  const due = db.doc(`nchat_standing_due/${uid}`);
  await history.create({uid, kind: 'pending', reason: 'private'});
  await due.create({dueAt: Date.now()});
  let denied = true;
  const report = t.mock.method(console, 'error', () => {});
  t.mock.method(auth, 'deleteUser', async id => {
    assert.equal(id, uid);
    if (denied) throw Object.assign(Error(), {code: 'auth/insufficient-permission'});
  });
  await recoverAccountDeletions();
  assert.equal(report.mock.callCount(), 1);
  assert.equal((await state.get()).get('deleting'), true);
  assert.equal((await profile.get()).exists, true);
  assert.equal((await receipt.get()).exists, true);
  await assert.rejects(checkNChatSession(claims(uid, now)), {code: 'unauthenticated'});
  const other = await register(claims('unaffected-login', now));
  assert.equal(other.rows[0].current, true);
  denied = false;
  await recoverAccountDeletions();
  assert.deepEqual((await state.get()).data(), {deleted: true});
  assert.equal((await profile.get()).exists, false);
  assert.equal((await progression.get()).exists, false);
  assert.equal((await receipt.get()).exists, false);
  assert.equal((await ledger.get()).get('amount'), 1);
  assert.equal((await history.get()).exists, false);
  assert.equal((await due.get()).exists, false);
});
test('revoking disconnects the live socket and a refreshed token stays revoked', async t => {
  const old = claims('alice', now - 3600);
  const phone = claims('alice', now - 5);
  const other = claims('bob', old.auth_time);
  const {rows: [first]} = await register(old, {hidden: true, push: 'old'});
  await register(phone);
  await verify(phone);
  const push = db.doc('users/alice/devices/old');
  await push.set({notificationsAllowed: false});
  assert.deepEqual(devicePolicy((await db.doc('nchat_security/alice').get()).data(), [await push.get()]), new Map([['old', true]]));
  const server = createServer();
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const socket = connect(server.address().port, '127.0.0.1');
  const [peer] = await once(server, 'connection');
  t.after(() => { socket.destroy(); peer.destroy(); server.close(); });
  await checkNChatSession(old, peer);
  const disconnected = once(socket, 'close');
  const state = await run(phone, 'revoke', {handle: first.handle});
  assert.equal(peer.destroyed, true);
  await disconnected;
  assert.equal(state.rows.length, 1);
  assert.equal(state.rows[0].current, true);
  assert.equal((await db.doc('users/alice/devices/old').get()).exists, false);
  await assert.rejects(checkNChatSession({...old, iat: now}), {code: 'unauthenticated'});
  await assert.rejects(register(old), {code: 'unauthenticated'});
  await checkNChatSession(phone);
  await checkNChatSession(other);
});

test('session actions refuse stale identities, wrong owners, self-revocation and replayed transfer proofs', async () => {
  const old = claims('carol', now - 2000), renewed = claims('carol', now - 2);
  const {rows: [current]} = await register(old);
  await assert.rejects(run(old, 'others'), {code: 'failed-precondition'});
  await assert.rejects(run(old, 'begin', {owner: 'other'}), {code: 'permission-denied'});
  const {proof} = await run(old, 'begin');
  const state = await run(renewed, 'resume', {proof});
  assert.equal(state.rows[0].handle, current.handle);
  assert.equal(state.rows[0].current, true);
  await assert.rejects(checkNChatSession(old), {code: 'unauthenticated'});
  await assert.rejects(run(renewed, 'resume', {proof}), {code: 'permission-denied'});
  await assert.rejects(run(renewed, 'revoke', {handle: current.handle}), {code: 'permission-denied'});
  await assert.rejects(run(renewed, 'rename', {handle: current.handle, name: ' '}), {code: 'invalid-argument'});
  await run(renewed, 'trust', {handle: current.handle, trusted: true});
  await run(renewed, 'rename', {handle: current.handle, name: 'Living room'});
  const {rows: [returning]} = await register(renewed);
  assert.equal(returning.name, 'Living room');
  assert.equal(returning.trusted, true);
  assert.equal(Object.hasOwn(returning, 'proof'), false);
  assert.equal(Object.hasOwn(returning, 'push'), false);
});

test('logout others also revokes unregistered older clients but permits future sign-in', async () => {
  const current = claims('dee', now - 4);
  await register(current);
  await register(claims('dee', now - 3));
  await verify(current);
  const result = await run(current, 'others');
  assert.equal(result.rows.length, 1);
  await checkNChatSession(current);
  await assert.rejects(checkNChatSession(claims('dee', now - 36000)), {code: 'unauthenticated'});
  await checkNChatSession(claims('dee', Math.floor(Date.now() / 1000) + 1));
  await run(current, 'leave');
  await assert.rejects(checkNChatSession(current), {code: 'unauthenticated'});
});

function device(uid, time, letter) {
  const token = claims(uid, time);
  bindSession(token, `${letter.repeat(43)}=`);
  return token;
}

test('same-second logins are separate; neither a refreshed nor an unbound token can resurrect a revoked row', async () => {
  const first = device('simultaneous', now, 'a');
  const second = device(first.uid, now, 'b');
  const {rows: [phone]} = await register(first);
  const registry = await register(second, {deviceName:'Tablet'});
  assert.equal(registry.rows.length, 2);
  assert.equal(registry.rows[0].current, false);
  assert.equal(registry.rows[1].current, true);
  assert.notEqual(registry.rows[1].handle, phone.handle);
  const path = `nchat_security/${first.uid}`;
  const read = async token => (await readData(db, token, {path})).docs[0].data;
  await assert.rejects(read(device('other', now, 'a')), {code:'permission-denied'});
  await assert.rejects(read(device(first.uid, now, 'c')), {code:'permission-denied'});
  const proof = await run(first, 'begin');
  await assert.rejects(run(second, 'resume', proof), {code:'permission-denied'});
  await run(first, 'resume', proof);
  const view = await read(first);
  assert.doesNotMatch(JSON.stringify(view), /"(?:key|proof|push|verifiedUntil|time|through|revoked)"/);
  assert.equal(view.rows.find(item => item.current).handle, phone.handle);
  await run(first, 'revoke', {handle: registry.rows[1].handle});
  for (const replay of [second, device(first.uid, now, 'b'), device(first.uid, now, 'c'), claims(first.uid, now)]) {
    await assert.rejects(checkNChatSession(replay), {code:'unauthenticated'});
    await assert.rejects(register(replay), {code:'unauthenticated'});
  }
  assert.equal((await register(first)).rows.length, 1);
  // A refreshed credential may reflect another login's auth_time. An old
  // installation proof must not become usable just because the claim moved.
  await assert.rejects(checkNChatSession(device(first.uid, now + 1, 'b')), {code:'unauthenticated'});
  const relogin = device(first.uid, now + 1, 'd');
  assert.equal((await register(relogin)).rows.length, 2);
  await run(first, 'others');
  await checkNChatSession(first);
  await assert.rejects(checkNChatSession(second), {code:'unauthenticated'});
  await assert.rejects(checkNChatSession(relogin), {code:'unauthenticated'});
});

test('replaying an interrupted password reset cannot disconnect a newer sign-in or duplicate its audit event', async () => {
  const token = device('restarted', now - 10, 'w');
  await register(token);
  const at = Date.now();
  await revokeAccountSessions(token.uid, 'password_reset', at);
  await assert.rejects(checkNChatSession(token), {message: 'session_revoked'});
  const fresh = device(token.uid, Math.floor(at / 1000) + 1, 'q');
  await register(fresh);
  await revokeAccountSessions(token.uid, 'password_reset', at);
  const current = await register(fresh);
  assert.equal(current.rows.length, 1);
  assert.deepEqual(current.activity.map(e => e.event), ['login', 'password_reset', 'login']);
});

test('an expired installation is not renewable and its push registration is removed on the next activity', async () => {
  const stale = device('inactive', now - 31 * 86400, 'a');
  const ref = db.doc(`nchat_security/${stale.uid}`);
  const push = db.doc(`users/${stale.uid}/devices/sleeping`);
  await push.set({notificationsAllowed:false});
  await register(stale, {push: 'sleeping'});
  const rows = (await ref.get()).get('rows');
  rows[0].lastActive = Date.now() - 31 * 86400_000;
  await ref.update({rows});
  await assert.rejects(checkNChatSession(stale), {code:'unauthenticated'});
  await assert.rejects(register(stale), {code:'unauthenticated'});
  const result = await register(device(stale.uid, now, 'b'));
  assert.equal(result.rows.length, 1);
  assert.equal(result.activity[1].event, 'expired');
  assert.equal((await push.get()).exists, false);
});

test('upgrading a legacy login keeps the public handle and rejects its unbound token', async () => {
  const old = claims('upgrade', now);
  const row = (await register(old)).rows[0];
  const signed = device(old.uid, now, 'x');
  const result = await register(signed);
  assert.equal(result.rows[0].handle, row.handle);
  assert.equal(result.rows.length, 1);
  await assert.rejects(checkNChatSession(old), {code:'unauthenticated'});
  await run(signed, 'leave');
  await assert.rejects(checkNChatSession(signed), {code:'unauthenticated'});
});

test('export excludes device credentials and internal profile metadata', async () => {
  const current = claims('erin', now - 5);
  await db.doc('users/erin').set({nickname: 'Erin', serverNotes: 'private'});
  await db.doc('users/erin/devices/one').set({notificationsAllowed: false, fcmToken: 'private'});
  await register(current, {push: 'one'});
  await assert.rejects(run(current, 'export'), {code: 'failed-precondition'});
  await verify(current);
  await run(current, 'begin');
  const data = await run(current, 'export');
  assert.deepEqual(data.profile, {nickname: 'Erin'});
  assert.doesNotMatch(JSON.stringify(data), /private|proof|fcmToken/);
});
