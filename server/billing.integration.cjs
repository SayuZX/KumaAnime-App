'use strict';

const {test} = require('node:test');
const assert = require('node:assert/strict');
const {randomUUID, randomBytes} = require('node:crypto');
const {once} = require('node:events');
const {mkdtempSync, rmSync, writeFileSync} = require('node:fs');
const {createServer} = require('node:http');
const {createRequire} = require('node:module');
const {tmpdir} = require('node:os');
const {join, resolve} = require('node:path');
const {DatabaseSync} = require('node:sqlite');
const {projectRewards} = require('./reward-projection.cjs');
const sdk = createRequire(resolve(__dirname, '../functions/package.json'));

async function listen(server) {
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  return `http://127.0.0.1:${server.address().port}`;
}

const host = process.env.FIREBASE_AUTH_EMULATOR_HOST;
assert.match(host ?? '', /^127\.0\.0\.1:\d+$/);
assert.equal(process.env.GCLOUD_PROJECT, 'demo-nova-nchat');
const root = mkdtempSync(join(tmpdir(), 'nova-premium-'));
process.env.NOVA_DATABASE = join(root, 'nchat.sqlite');
const {db, auth} = sdk('./lib/src/core/firebase.js');

test.after(async () => {
  await db.terminate();
  rmSync(root, {recursive: true, force: true});
});

async function setup(t) {
  const dir = mkdtempSync(join(root, 'ledger-'));
  const {createBillingStore} = await import('../tools/nova-billing-server/store.mjs');
  const {createNovaServer} = await import('../tools/nova-billing-server/server.mjs');
  const {createAxiomClient} = await import('../tools/nova-billing-server/axiomClient.mjs');
  const {startMembership} = require('./nova-membership.cjs');
  const uids = [];
  const dbPath = join(dir, 'billing.sqlite');
  const catalogPath = join(dir, 'catalog.json');
  writeFileSync(catalogPath, JSON.stringify({gateway: 'axiom', currency: 'IDR', checkoutTtlMinutes: 5,
    tiers: [{id: 'weekly', name: 'Weekly', price: 3000, period: 'weekly', durationDays: 7}]}));

  // No merchant or settlement simulator: fail creation and confirm only missing orders.
  const attempts = [];
  const unavailable = createServer((req, res) => {
    if (req.url === '/api/nova-capabilities') {
      res.writeHead(200, {'Content-Type': 'application/json'});
      return res.end(JSON.stringify({success: true, data: {qris: true}}));
    }
    if (req.method === 'POST' && req.url === '/create-qris') {
      attempts.push(req.headers['idempotency-key']);
      req.resume();
      res.writeHead(503).end();
    } else if (req.method === 'GET' && req.url === `/api/nova-orders/${attempts.at(-1)}`) {
      res.writeHead(404, {'Content-Type': 'application/json'});
      res.end(JSON.stringify({success: false, code: 'nova_order_missing'}));
    } else res.writeHead(400).end();
  });
  const axiom = createAxiomClient({origin: await listen(unavailable), apiKey: `axp_${randomBytes(32).toString('base64url')}`});
  const open = () => createBillingStore({dbPath, catalogPath, axiom});
  let store = open();
  const ledger = new DatabaseSync(dbPath);
  const projection = projectRewards(dbPath, dir);
  async function serve() {
    const server = createNovaServer({store, projectId: process.env.GCLOUD_PROJECT, verifyIdToken: async header => {
      const claims = await auth.verifyIdToken(header.slice('Bearer '.length));
      return {uid: claims.uid, anonymous: claims.firebase.sign_in_provider === 'anonymous'};
    }});
    return {server, base: await listen(server)};
  }
  let api = await serve();
  const stop = server => new Promise(resolve => server.close(resolve));
  t.after(async () => {
    await Promise.all([stop(api.server), stop(unavailable)]);
    projection.close();
    ledger.close();
    store.close();
    await Promise.all(uids.map(uid => auth.deleteUser(uid)));
  });
  async function register() {
    const response = await fetch(`http://${host}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo`, {
      method: 'POST', redirect: 'error', headers: {'Content-Type': 'application/json'},
      body: JSON.stringify({email: `${randomUUID()}@example.test`, password: randomUUID(), returnSecureToken: true}),
    });
    assert.equal(response.status, 200);
    const {localId: uid, idToken} = await response.json();
    uids.push(uid);
    await db.doc(`users/${uid}`).create({uid, role: 'member', anonymous: false});
    async function post(action, body = {}, status = 200) {
      const reply = await fetch(`${api.base}/${action}`, {
        method: 'POST', redirect: 'error', body: JSON.stringify(body),
        headers: {'Content-Type': 'application/json', Authorization: `Bearer ${idToken}`},
      });
      const data = await reply.json();
      assert.equal(reply.status, status, `${action}: ${data.reason ?? reply.status}`);
      return data;
    }
    return {uid, post, claims: await auth.verifyIdToken(idToken)};
  }
  async function restart() {
    await stop(api.server);
    store.close();
    store = open();
    api = await serve();
  }
  async function publish() {
    projection.update();
    const stopWorker = await startMembership(join(dir, 'rewards.sqlite'));
    stopWorker();
  }
  return {register, restart, publish, attempts, db, ledger};
}

test('AXIOM outage: checkout reservation rolls back atomically, retries once and never grants access', async t => {
  const {register, restart, attempts, ledger} = await setup(t);
  const {post} = await register();
  const other = await register();
  const initial = await post('subscriptionGetState');
  assert.deepEqual(initial.catalog.methods, ['qris']);
  assert.equal(initial.entitlement.active, false);
  const choice = {kind: 'subscription', method: 'qris', expectedGateway: 'axiom',
    expectedPrice: 3000, tierId: 'weekly', requestId: randomUUID()};
  const checkout = (fields = {}, status) => post('subscriptionCheckout', {...choice, ...fields}, status);
  assert.equal((await checkout({expectedPrice: 1}, 409)).reason, 'price_changed');
  ledger.exec(`CREATE TRIGGER reject_audit BEFORE INSERT ON audit_log
    BEGIN SELECT RAISE(ABORT, 'audit unavailable'); END`);
  assert.equal((await checkout({}, 500)).reason, 'backend_unavailable');
  ledger.exec('DROP TRIGGER reject_audit');
  assert.equal(ledger.prepare('SELECT count(*) AS n FROM billing_accounts').get().n, 0);
  assert.deepEqual((await post('subscriptionHistory')).transactions, []);
  assert.deepEqual(attempts, []);
  const {transactionId, status} = await checkout();
  assert.equal(status, 'pending');
  await restart();
  assert.equal((await checkout()).transactionId, transactionId);
  assert.equal((await checkout({requestId: randomUUID()}, 409)).reason, 'payment_in_progress');
  assert.deepEqual(attempts, [transactionId]);
  assert.equal((await other.post('subscriptionInvoice', {transactionId}, 404)).reason, 'transaction_missing');
  assert.deepEqual((await other.post('subscriptionHistory')).transactions, []);
  const invoice = async () => (await post('subscriptionInvoice', {transactionId})).transaction;
  assert.deepEqual((await invoice()).payload, {});
  assert.equal((await post('subscriptionSyncAccess')).active, false);
  t.mock.timers.enable({apis: ['Date'], now: Date.now()});
  t.mock.timers.tick(11 * 60_000);
  const failed = await invoice();
  assert.equal(failed.status, 'failed');
  assert.deepEqual(failed.history.map(event => event.status), ['pending', 'failed']);
  assert.equal(failed.entitlementApplied, false);
  assert.equal((await post('watchGetQuota')).limit, 6);
  assert.equal(ledger.prepare('SELECT count(*) AS n FROM payment_claims').get().n, 0);
  assert.equal(ledger.prepare('SELECT count(*) AS n FROM entitlements').get().n, 0);
  assert.notEqual((await checkout({requestId: randomUUID()})).transactionId, transactionId);
});

test('restore resolves existing prepaid periods across restart and removes expired public rights', async t => {
  const {register, restart, publish, db, ledger} = await setup(t);
  const {readData, commitData} = require('./nova-access.cjs');
  const {uid, claims, post} = await register();
  const other = await register();
  const {createCallRooms} = require('./call-rooms.cjs');
  const rooms = createCallRooms({db, env: {}});
  const premium = () => rooms.run({auth: {uid, token: claims}, data: {owner: uid, action: 'premium'}});
  const profile = db.doc(`users/${uid}`);
  const entitlement = db.doc(`entitlements/${uid}`);
  const visible = db.doc(`avatar_decorations/${uid}`);
  const member = db.doc(`billing_avatar_memberships/${uid}`);
  const view = async () => (await readData(db, other.claims, {path: profile.path})).docs[0].data;
  const select = () => commitData(db, claims, {writes: [{op: 'update', path: profile.path,
    data: {profileSelections: {avatar: 'pearl'}}}]});
  await db.doc('app_config/avatar_decorations').set({membershipSource: 'nova-api'});
  await entitlement.set({avatarDecorationGrants: {star: {kind: 'event'}}});
  await assert.rejects(select(), {code: 'permission-denied'});
  const now = Date.now();
  t.mock.timers.enable({apis: ['Date'], now});
  // Seed a pre-existing entitlement only; no purchase, transaction or paid receipt is fabricated.
  const existing = {uid, tierId: 'weekly', tierName: 'Weekly', activeUntil: now + 60_000,
    entitlement: 'premium', subscriberRole: 'premium', badgeIds: ['PREMIUM'], watchQuotaLimit: 16,
    next: {tierId: 'supporter', tierName: 'Supporter', activeUntil: now + 120_000,
      entitlement: 'supporter', subscriberRole: 'supporter', badgeIds: ['SUPPORTER'], watchQuotaLimit: 9}};
  ledger.prepare('INSERT INTO entitlements VALUES (?, ?, ?, ?)').run(uid, JSON.stringify(existing), existing.activeUntil, now);
  await restart();
  assert.equal((await post('subscriptionSyncAccess')).tierId, 'weekly');
  assert.equal((await post('subscriptionGetState')).entitlement.nextTierName, 'Supporter');
  assert.equal((await post('watchGetQuota')).limit, 16);
  assert.equal((await other.post('subscriptionSyncAccess')).active, false);
  await publish();
  assert.equal((await premium()).active, true);
  await select();
  assert.equal((await visible.get()).get('id'), 'pearl');
  assert.deepEqual((await view()).subscriptionBadgeIds, ['PREMIUM']);
  t.mock.timers.tick(60_000);
  assert.equal((await post('subscriptionSyncAccess')).tierId, 'supporter');
  assert.equal((await post('watchGetQuota')).limit, 9);
  await publish();
  assert.deepEqual((await view()).subscriptionBadgeIds, ['SUPPORTER']);
  await assert.rejects(premium(), {message: 'premium_required'});
  assert.equal((await member.get()).get('next'), null);
  assert.equal((await visible.get()).get('id'), 'pearl');
  t.mock.timers.tick(60_000);
  assert.equal((await post('subscriptionSyncAccess')).active, false);
  await publish();
  assert.equal((await post('watchGetQuota')).limit, 6);
  assert.equal((await view()).subscriptionActive, undefined);
  assert.equal((await visible.get()).get('id'), 'none');
  assert.equal((await db.doc(`avatar_decoration_choices/${uid}`).get()).get('id'), 'pearl');
  await assert.rejects(select(), {code: 'permission-denied'});
  await profile.update({supporterTier: 'premium'});
  await publish();
  assert.equal((await profile.get()).get('supporterTier'), null);
  assert.equal((await profile.get()).get('subscriptionWatchQuotaLimit'), 6);
  assert.deepEqual((await entitlement.get()).get('avatarDecorationGrants'), {star: {kind: 'event'}});
  assert.deepEqual((await post('subscriptionHistory')).transactions, []);
});
