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
const {db} = sdk('./lib/src/core/firebase.js');
const {nchatSecurity, checkNChatSession, hiddenDevices} = require('./nchat-security.cjs');
const now = Math.floor(Date.now() / 1000);
const claims = (uid, time) => ({uid, auth_time: time, firebase: {sign_in_provider: 'password'}});
const run = (token, action, data = {}) => nchatSecurity.run({auth: {uid: token.uid, token}, data: {owner: token.uid, action, ...data}});
const register = (token, extra) => run(token, 'register', {model: 'Phone', os: 'Android', platform: 'android', version: '1', ...extra});
const verify = async token => run(token, 'resume', await run(token, 'begin'));

test.after(async () => {
  await db.terminate();
  rmSync(dir, {recursive: true, force: true});
});

test('revoking disconnects the live socket and a refreshed token stays revoked', async t => {
  const old = claims('alice', now - 3600);
  const phone = claims('alice', now - 5);
  const other = claims('bob', old.auth_time);
  const {rows: [first]} = await register(old, {hidden: true, push: 'old'});
  await register(phone);
  await verify(phone);
  assert.deepEqual(await hiddenDevices('alice'), new Set(['old']));
  await db.doc('users/alice/devices/old').set({notificationsAllowed: false});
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
