'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {once} = require('node:events');
const {createHash, randomBytes, randomUUID, createCipheriv, createDecipheriv, generateKeyPairSync} = require('node:crypto');
const {DatabaseSync} = require('node:sqlite');
const {mkdtempSync, readFileSync, writeFileSync, existsSync, statSync, rmSync} = require('node:fs');
const {join, resolve} = require('node:path');
const {tmpdir} = require('node:os');
const {createRequire} = require('node:module');
const {setTimeout: delay} = require('node:timers/promises');
const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
const emulator = process.env.FIREBASE_AUTH_EMULATOR_HOST;
const isolated = /^127\.0\.0\.1:\d+$/.test(emulator) && process.env.GCLOUD_PROJECT === 'demo-nova-nchat';
const root = mkdtempSync(join(tmpdir(), 'nchat-media-'));
process.env.NOVA_DATABASE = join(root, 'chat.sqlite');
process.env.NOVA_NCHAT_OUTBOX = '1';
const {db, auth} = sdk('./lib/src/core/firebase.js');
const {gateway} = require('./nchat.cjs');
const {Timestamp} = require('./nova-access-common.cjs');
const hash = bytes => createHash('sha256').update(bytes).digest('hex');
const id = () => randomBytes(16).toString('hex');
const chunkSize = 16384;
const integration = (description, fn) => test(description, {skip: !isolated, timeout: 12000}, fn);

test.after(async () => {
  await db.terminate();
  rmSync(root, {recursive: true, force: true});
});

function device(user) {
  const pair = generateKeyPairSync('x25519');
  const key = Buffer.from(pair.publicKey.export({format: 'jwk'}).x, 'base64url');
  return {...user, device: hash(key), publicKey: key.toString('base64'), proof: randomBytes(32).toString('hex')};
}

async function user(t, role = 'member') {
  const guest = role === 'guest';
  const response = await fetch(`http://${emulator}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo`, {
    method: 'POST', headers: {'Content-Type': 'application/json'}, body: JSON.stringify({returnSecureToken: true,
      ...(!guest && {email: `${randomUUID()}@example.test`, password: randomUUID()})}),
  });
  assert.equal(response.status, 200);
  const {idToken, localId: uid} = await response.json();
  t.after(() => auth.deleteUser(uid));
  await db.doc(`users/${uid}`).create({uid, role, anonymous: guest});
  return device({uid, idToken});
}

async function fixture(t, overrides = {}) {
  const base = join(root, id());
  const options = {DIR: base, RESERVE_BYTES: 0, CHUNK_SIZE: chunkSize, CLEAN_SECONDS: 60, ...overrides};
  for (const [key, value] of Object.entries(options)) process.env[`NOVA_MEDIA_${key}`] = String(value);
  let server, stopLive, endpoint;
  async function stop() {
    if (!server) return;
    stopLive();
    await new Promise(resolve => server.close(resolve));
    server = null;
  }
  async function start() {
    ({server, stopLive} = gateway({mode: 'active'}));
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    endpoint = `http://127.0.0.1:${server.address().port}/v2`;
  }
  await start();
  t.after(async () => {
    await stop();
    for (const key of Object.keys(options)) delete process.env[`NOVA_MEDIA_${key}`];
  });
  async function request(actor, path, data, method = 'POST', headers = {}, expected = 200) {
    const response = await fetch(`${endpoint}/${path}`, {method, headers: {
      ...(actor && {Authorization: `Bearer ${actor.idToken}`, 'X-Nova-Owner': actor.uid,
        'X-Nova-Device': actor.device, 'X-Nova-Proof': actor.proof,
        ...(actor.sessionKey && {'X-Nova-Session': actor.sessionKey})}),
      'Content-Type': method === 'PUT' ? 'application/octet-stream' : 'application/json', ...headers,
    }, body: method === 'POST' ? JSON.stringify(data) : data});
    assert.match(response.headers.get('cache-control'), /no-store/);
    if (method === 'GET' && response.status === 200) {
      const bytes = Buffer.from(await response.arrayBuffer());
      assert.equal(response.headers.get('x-nova-digest'), hash(bytes));
      assert.equal(expected, response.status);
      return bytes;
    }
    const json = await response.json();
    assert.ok(Array.isArray(expected) ? expected.includes(response.status) : response.status === expected,
      `${path}: expected ${expected}, received ${response.status} ${json.error?.code} ${json.error?.message}`);
    return response.status === 200 ? json.result : json.error;
  }
  const post = (actor, action, data = {}, code = 200, headers = {}) => request(actor, `media/${action}`, data, 'POST', headers, code);
  const register = actor => post(actor, 'register', {publicKey: actor.publicKey});
  const put = (actor, key, index, bytes, code = 200, checksum = hash(bytes)) =>
    request(actor, `media/${key}/${index}`, bytes, 'PUT', {'X-Nova-Digest': checksum}, code);
  const get = (actor, key, index, ticket, code = 200) =>
    request(actor, `media/${key}/${index}`, undefined, 'GET', {'X-Nova-Ticket': ticket}, code);
  const send = (actor, plan, code = 200, patch = {}) => request(actor, 'nchatMessage', {
    action: 'send', owner: actor.uid, id: plan.room, clientMessageId: plan.clientMessageId,
    message: {type: plan.type, mediaUrl: `https://media.nchat.invalid/v1/${plan.id}`, fileSize: plan.size,
      ...(plan.viewOnce ? {viewOnce: true, text: ''} : {fileName: 'report.bin', text: 'attachment'}),
      mime: plan.mime, mediaQuality: plan.mediaQuality, ...patch},
  }, 'POST', {}, code);
  async function chat(actors, kind = 'direct', extra = {}) {
    const room = id();
    await db.doc(`chats/${room}`).create({participants: [...new Set(actors.map(a => a.uid))],
      kind, ownerId: actors[0].uid, ...extra});
    return room;
  }
  const file = key => join(base, 'ciphertext', key);
  const sql = () => new DatabaseSync(join(base, 'media.sqlite'));
  return {start, stop, post, register, put, get, send, request, chat, file, sql};
}

// Transport tests use actual authenticated ciphertext with the same 24-byte
// nonce and 16-byte tag framing; the Flutter suite covers the NaCl wire codec.
function seal(key, plain) {
  const nonce = randomBytes(24);
  const cipher = createCipheriv('aes-256-gcm', key, nonce);
  return Buffer.concat([nonce, cipher.update(plain), cipher.final(), cipher.getAuthTag()]);
}
function open(key, bytes) {
  const cipher = createDecipheriv('aes-256-gcm', key, bytes.subarray(0, 24));
  cipher.setAuthTag(bytes.subarray(-16));
  return Buffer.concat([cipher.update(bytes.subarray(24, -16)), cipher.final()]);
}
function transfer(room, actors, options = {}, original) {
  const receipts = new Map();
  const key = randomBytes(32);
  const size = options.size ?? chunkSize + 87;
  const source = original ?? randomBytes(size);
  const parts = [];
  for (let i=0; i<size; i+=chunkSize) parts.push(seal(key, source.subarray(i, i + chunkSize)));
  const wire = Buffer.concat(parts);
  const devices = actors.map(actor => {
    const raw = randomBytes(32);
    receipts.set(actor.device, raw.toString('hex'));
    return {uid: actor.uid, device: actor.device, receiptHash: hash(raw),
      box: seal(key, Buffer.concat([randomBytes(96), raw])).toString('base64')};
  });
  const plan = {id: id(), room, type: 'file', mime: 'application/octet-stream', mediaQuality: 'original',
    size, chunkSize, clientMessageId: randomUUID(), digest: hash(wire), devices, direct: false, ...options};
  return {plan, parts, wire, source, key, ref: {id: plan.id}, receipt(actor) { return {id: plan.id, receipt: receipts.get(actor.device)}; }};
}
async function prepareUpload(f, sender, upload) {
  const {plan, ref, parts} = upload;
  await f.post(sender, 'begin', plan);
  for (const [index, part] of parts.entries()) await f.put(sender, plan.id, index, part);
  assert.equal((await f.post(sender, 'complete', ref)).state, 'ready');
}
async function publish(f, sender, upload) {
  await prepareUpload(f, sender, upload);
  return f.send(sender, upload.plan);
}

integration('owner, profile and session checks bind key registration and keep backup hints private', async t => {
  const f = await fixture(t);
  const [a,b,guest] = await Promise.all([user(t), user(t), user(t, 'guest')]);
  await f.post(null, 'policy', {}, 401);
  await f.post(guest, 'policy', {}, 403);
  await f.post(a, 'policy', {}, 403, {'X-Nova-Owner': b.uid});
  await f.post(a, 'pending', {}, 403);
  await f.post(a, 'register', {publicKey: b.publicKey}, 400);
  await f.register(a);
  await f.register(a);
  await f.post(a, 'register', {publicKey: a.publicKey}, 403, {'X-Nova-Proof': b.proof});
  await f.post({...b, device: a.device, proof: a.proof}, 'register', {publicKey: a.publicKey}, 403);
  await f.post(a, 'pending', {}, 403, {'X-Nova-Proof': b.proof});
  await f.post(a, 'backupHint', {available: true});
  assert.equal((await f.post(a, 'backupHint')).available, true);
  assert.equal((await f.post(b, 'backupHint')).available, false);
  await f.post(a, 'backupHint', {available: false});
  assert.equal((await f.post(a, 'backupHint')).available, false);
  await f.post(a, 'monitor', {}, 403);
  await db.doc(`users/${a.uid}`).update({role: 'admin'});
  const monitor = await f.post(a, 'monitor');
  assert.ok(monitor.capacityBytes >= monitor.freeBytes && monitor.freeBytes > 0);
  assert.ok(!JSON.stringify(monitor).includes(a.uid));
  await db.doc(`users/${a.uid}`).update({standing: 'suspended'});
  await f.post(a, 'pending', {}, 403);
  await db.doc(`nchat_security/${b.uid}`).set({through: Math.ceil(Date.now() / 1000)});
  await f.post(b, 'register', {publicKey: b.publicKey}, 401);
});

integration('a limited sender cannot continue pending uploads or publish a previously prepared attachment', async t => {
  const f = await fixture(t);
  const [sender, receiver] = await Promise.all([user(t), user(t)]);
  await Promise.all([sender, receiver].map(f.register));
  const room = await f.chat([sender, receiver]);
  const upload = transfer(room, [receiver], {size: 32});
  await f.post(sender, 'begin', upload.plan);
  const profile = db.doc(`users/${sender.uid}`);
  await profile.update({standing: 'limited'});
  await f.post(sender, 'recipients', {room}, 403);
  await f.put(sender, upload.plan.id, 0, upload.parts[0], 403);
  await profile.update({standing: 'all_good'});
  await f.put(sender, upload.plan.id, 0, upload.parts[0]);
  await f.post(sender, 'complete', upload.ref);
  await profile.update({standing: 'limited'});
  await f.send(sender, upload.plan, 403);
  assert.equal((await db.collection(`chats/${room}/messages`).get()).size, 0);
});

integration('revoking one simultaneous login keeps the other hybrid recipient and its download rights', async t => {
  const f = await fixture(t);
  const [sender, phone] = await Promise.all([user(t), user(t)]);
  const second = device(phone);
  const room = await f.chat([sender,phone]);
  const command = (actor,action,data={}) => f.request(actor,'nchatSecurity',{owner:actor.uid,action,...data});
  for (const actor of [phone,second]) {
    actor.sessionKey = randomBytes(32).toString('base64url')+'=';
    await command(actor,'register',{model:'Phone',platform:'android',version:'1',os:'Android'});
  }
  await Promise.all([sender,phone,second].map(f.register));
  const profile = await command(phone,'resume',await command(phone,'begin'));
  const upload = transfer(room,[phone,second],{size:33});
  await publish(f,sender,upload);
  await command(phone,'revoke',{handle:profile.rows.find(row=>!row.current).handle});
  await f.post(second,'grant',upload.ref,401);
  assert.ok((await f.post(phone,'grant',upload.ref)).ticket);
  const roster = await f.post(sender,'recipients',{room});
  assert.deepEqual(roster.devices.map(row=>row.device),[phone.device]);
});

integration('offline delivery resumes after restart, publishes once and waits for all devices before deletion', async t => {
  const f = await fixture(t);
  const [a,b,c,outsider] = await Promise.all([user(t), user(t), user(t), user(t)]);
  const phone = device(b), tablet = device(a);
  const room = await f.chat([a,b,c], 'group', {clanId: id()});
  await Promise.all([a,b,outsider].map(f.register));
  assert.equal((await f.post(a, 'recipients', {room})).missing, 1);
  await f.post(outsider, 'recipients', {room}, 403);
  await Promise.all([c,phone,tablet].map(f.register));
  const recipients = [b,phone,tablet,c];
  const roster = await f.post(a, 'recipients', {room});
  assert.deepEqual(new Set(roster.devices.map(d => d.device)), new Set(recipients.map(d => d.device)));
  const {plan, parts, wire, ref, receipt, key, source} = transfer(room, recipients, {direct: true});
  await f.post(a, 'begin', {...plan, devices: plan.devices.slice(1)}, 412);
  assert.equal((await f.post(a, 'begin', plan)).state, 'uploading');
  await f.post(a, 'begin', {...plan, digest: hash('different')}, 409);
  await f.post(a, 'begin', {...plan, id: id()}, 409);
  await f.send(a, plan, 412);
  await f.post(b, 'grant', ref, 412);
  await f.put(b, plan.id, 0, parts[0], 403);
  await f.put(a, plan.id, 1, parts[1], 412);
  await f.put(a, plan.id, 0, parts[0], 400, hash('wrong chunk'));
  await f.put(a, plan.id, 0, parts[0]);
  await f.put(a, plan.id, 0, randomBytes(parts[0].length), 409);
  await f.post(a, 'complete', ref, 412);
  await f.stop();
  const orphan = f.file(id());
  writeFileSync(orphan, randomBytes(33));
  await f.start();
  const next = await f.post(a, 'begin', plan);
  assert.equal(next.next, 1);
  await f.put(a, plan.id, 0, parts[0]);
  await f.put(a, plan.id, 1, parts[1]);
  assert.equal((await f.post(a, 'complete', ref)).state, 'ready');
  assert.deepEqual(readFileSync(f.file(plan.id)), wire);
  assert.equal(statSync(f.file(plan.id)).mode & 0o077, 0);
  assert.equal(existsSync(orphan), false);
  await f.post(b, 'grant', ref, 412);
  await f.send(b, plan, 403);
  await f.send(a, plan, 403, {fileSize: plan.size + 1});
  await f.send(a, {...plan, clientMessageId: randomUUID()}, 403);
  await f.send(a, plan, 400, {mediaUrl: ` https://media.nchat.invalid/v1/${plan.id}`});
  const [first, replay] = await Promise.all([f.send(a, plan), f.send(a, plan)]);
  assert.equal(first.id, replay.id);
  assert.equal((await db.doc(`chats/${room}`).get()).get('unread')[b.uid], 1);
  const path = `chats/${room}/messages/${first.id}`;
  const record = (await db.doc(path).get()).data();
  assert.equal(record.noForward, true);
  const read = await f.request(b, 'data', {path});
  assert.equal(read.docs[0].data.mime, plan.mime);
  assert.equal(read.docs[0].data.mediaQuality, 'original');
  await f.request(b, 'nchatMessage', {action: 'send', owner: b.uid, id: room, clientMessageId: id(),
    forward: {conversationId: room, messageId: first.id}}, 'POST', {}, 403);
  const pending = (await f.post(b, 'pending')).items[0];
  assert.equal(pending.messageId, first.id);
  assert.equal(pending.fileName, 'report.bin');
  assert.equal((await f.post(outsider, 'pending')).items.length, 0);
  await db.doc(`chats/${room}`).update({participants: [a.uid,b.uid,c.uid,outsider.uid]});
  await f.post(outsider, 'grant', ref, 403);
  await f.post(outsider, 'resend', ref, 403);
  const grant = await f.post(b, 'grant', ref);
  assert.equal(grant.box, plan.devices[0].box);
  assert.equal(grant.senderKey, a.publicKey);
  await f.get(phone, plan.id, 0, grant.ticket, 403);
  await f.post(phone, 'ack', receipt(b), 403);
  for (const actor of recipients) {
    const {ticket} = await f.post(actor, 'grant', ref);
    const chunks = [];
    for (const index of parts.keys()) chunks.push(open(key, await f.get(actor, plan.id, index, ticket)));
    assert.deepEqual(Buffer.concat(chunks), source);
    assert.equal(existsSync(f.file(plan.id)), true);
    await f.post(actor, 'ack', receipt(actor));
    await f.post(actor, 'ack', receipt(actor));
    assert.deepEqual((await f.post(actor, 'pending')).items, []);
  }
  const status = await f.post(a, 'status', ref);
  assert.equal(status.delivered, 4);
  assert.equal(status.total, 4);
  assert.equal(status.messageId, first.id);
  assert.equal(status.state, 'delivered');
  assert.equal(existsSync(f.file(plan.id)), false);
  await f.get(b, plan.id, 0, grant.ticket, 404);
  await f.post(b, 'resend', ref);
  await f.post(b, 'resend', ref);
  const requests = (await f.post(a, 'pending')).resends;
  assert.deepEqual(requests, [{...ref, room, requester: b.uid}]);
  await f.post(a, 'resendDone', requests[0]);
  assert.deepEqual((await f.post(a, 'pending')).resends, []);
});

integration('one-time keys are claimed once per recipient across devices, tickets and gateway restart', async t => {
  const f = await fixture(t);
  const [a,b,c,outsider] = await Promise.all([user(t),user(t),user(t),user(t)]);
  const phone = device(b), laptop = device(a);
  await Promise.all([a,laptop,b,phone,c,outsider].map(f.register));
  const room = await f.chat([a,b,c], 'group', {clanId: id()});
  const targets = [b,phone,c];
  const upload = transfer(room, targets, {type: 'video', mime: 'video/mp4', viewOnce: true, size: 333});
  const {plan, ref, wire} = upload;
  const request = {...ref, viewOnce: true};
  assert.equal((await f.post(a, 'policy')).viewOnce, true);
  await f.post(a, 'begin', {...plan, type: 'audio'}, 400);
  await f.post(a, 'begin', {...plan, direct: true}, 400);
  await f.post(a, 'begin', {...plan, devices: transfer(room,[...targets,laptop]).plan.devices}, 412);
  assert.equal((await f.post(a, 'begin', plan)).viewOnce, true);
  await f.post(a, 'begin', {...plan, viewOnce: false}, 409);
  await f.put(a, plan.id, 0, wire);
  await f.post(a, 'complete', ref);
  await f.send(a, plan, 400, {viewOnce: false});
  await f.send(a, plan, 400, {albumId: id()});
  await f.send(a, plan, 400, {fileName: 'sensitive.mp4'});
  await f.send(a, plan, 400, {text: 'private caption'});
  await f.send(a, plan, 400, {mediaUrl: 'https://example.test/legacy.mp4'});
  const {id: messageId} = await f.send(a, plan);
  const path = `chats/${room}/messages/${messageId}`;
  async function read(actor) { return (await f.request(actor, 'data', {path})).docs[0].data; }
  const message = await read(b);
  assert.equal(message.viewOnce, true);
  assert.equal(message.noForward, true);
  assert.equal(message.canReshare, undefined);
  assert.deepEqual(message.viewedBy, []);
  await f.request(b, 'nchatMessage', {action: 'send', owner: b.uid, id: room, clientMessageId: id(),
    forward: {conversationId: room, messageId}}, 'POST', {}, 403);
  for (const receiver of targets) {
    assert.deepEqual(await f.post(receiver, 'pending'), {offers: [], items: [], resends: []});
  }
  await f.post(b, 'grant', ref, 403);
  await f.post(laptop, 'grant', request, 403);
  await f.post(b, 'resend', ref, 403);
  await f.post(b, 'ack', upload.receipt(b), 403);
  const grants = await Promise.all(targets.map(actor => f.post(actor, 'grant', request)));
  for (const [i, grant] of grants.entries()) {
    assert.equal(grant.box, undefined);
    assert.equal(grant.digest, undefined);
    assert.equal(grant.viewOnce, true);
    assert.deepEqual(await f.get(targets[i], plan.id, 0, grant.ticket), wire);
  }
  const claim = {...ref, room, messageId, digest: hash(wire)};
  await f.post(a, 'consume', claim, 403);
  await f.post(outsider, 'consume', claim, 403);
  await f.post(b, 'consume', {...claim, digest: hash('truncated')}, 412);
  await f.post(b, 'consume', {...claim, messageId: id()}, 403);
  // The winner is intentionally unspecified. Check each actual HTTP result,
  // including the exact device envelope, not just the durable message count.
  const results = await Promise.all([b,phone].map(actor => f.post(actor, 'consume', claim, [200,404])));
  const winner = results.findIndex(response => response.box);
  assert.notEqual(winner, -1);
  assert.equal(results[winner].box, plan.devices[winner].box);
  assert.equal(results[winner].senderKey, a.publicKey);
  assert.equal(results[1-winner].message, 'media_expired');
  assert.equal(results[1-winner].box, undefined);
  assert.deepEqual((await read(b)).viewedBy, [b.uid]);
  assert.deepEqual((await read(c)).viewedBy, []);
  assert.deepEqual((await read(a)).viewedBy, [b.uid]);
  await f.send(a, plan);
  for (const [i, actor] of [b,phone].entries()) {
    await f.post(actor, 'grant', request, 404);
    await f.post(actor, 'consume', claim, 404);
    await f.get(actor, plan.id, 0, grants[i].ticket, 404);
    assert.equal((await f.post(actor, 'status', ref)).available, false);
  }
  assert.equal(existsSync(f.file(plan.id)), true);
  await f.stop();
  const sql = f.sql();
  try {
    assert.equal(sql.prepare('SELECT count(*) n FROM recipients WHERE id=? AND uid=? AND box IS NOT NULL').get(plan.id,b.uid).n, 0);
    // Simulate power loss after the message transaction, before the separate
    // media registry could acknowledge the account and erase device envelopes.
    for (const target of plan.devices.slice(0,2)) {
      sql.prepare('UPDATE recipients SET acknowledged=0,box=? WHERE id=? AND device=?').run(target.box,plan.id,target.device);
    }
  } finally { sql.close(); }
  await f.start();
  await f.post(phone, 'consume', claim, 404);
  await f.post(b, 'grant', request, 404);
  assert.equal((await f.post(phone, 'status', ref)).available, false);
  assert.equal((await f.post(c, 'consume', claim)).box, plan.devices[2].box);
  assert.deepEqual((await read(a)).viewedBy, [b.uid,c.uid]);
  await f.post(c, 'consume', claim, 404);
  assert.equal((await f.post(a, 'status', ref)).state, 'delivered');
  assert.equal(existsSync(f.file(plan.id)), false);
  await f.post(c, 'resend', ref, 403);
});

integration('one-time claims honor message removal and ordinary images keep scoped re-encryption rights', async t => {
  const f = await fixture(t);
  const [a,b] = await Promise.all([user(t),user(t)]);
  await Promise.all([a,b].map(f.register));
  const room = await f.chat([a,b]);
  const photo = {size: 400, type: 'image', mime: 'image/jpeg'};
  await db.doc(`users/${a.uid}/nchatSettings/account`).set({values: {forwardPrivacy: 'everyone'}});
  const ordinary = transfer(room, [b], photo);
  const sent = await publish(f, a, ordinary);
  const path = `chats/${room}/messages/${sent.id}`;
  const read = async () => (await f.request(b, 'data', {path})).docs[0].data;
  assert.equal((await read()).canReshare, true);
  assert.equal((await f.post(b, 'pending')).items[0].canReshare, true);
  await f.send(a, ordinary.plan, 400, {viewOnce: true});
  await f.post(b, 'consume', {...ordinary.ref, room, messageId: sent.id, digest: ordinary.plan.digest}, 403);
  await db.doc(`chats/${room}`).update({allowForwarding: false});
  assert.equal((await read()).canReshare, undefined);
  assert.equal((await f.post(b, 'grant', ordinary.ref)).canReshare, undefined);
  const once = transfer(room, [b], {...photo, viewOnce: true});
  const {id: messageId} = await publish(f, a, once);
  const ticket = (await f.post(b, 'grant', {...once.ref, viewOnce: true})).ticket;
  const ciphertext = await f.get(b, once.plan.id, 0, ticket);
  const message = db.doc(`chats/${room}/messages/${messageId}`);
  await message.update({hiddenFor: [b.uid]});
  await f.post(b, 'consume', {...once.ref, room, messageId, digest: hash(ciphertext)}, 403);
  assert.deepEqual((await message.get()).get('viewedBy'), []);
});

integration('re-encrypted visual forwards require source rights, rebuild provenance and publish only the new marker', async t => {
  const f = await fixture(t);
  const [a,b,c] = await Promise.all([user(t),user(t),user(t)]);
  await Promise.all([a,b,c].map(f.register));
  const room = await f.chat([a,b]);
  const destination = await f.chat([b,c]);
  await db.doc(`users/${a.uid}`).update({displayName: 'Original author'});
  const privacy = db.doc(`users/${a.uid}/nchatSettings/account`);
  const video = {size: 1111, type: 'video', mime: 'video/mp4'};
  const original = transfer(room, [b], video);
  await prepareUpload(f, a, original);
  const meta = {fileName: 'original.mp4', duration: 4, width: 640, height: 360, text: 'Original caption'};
  const {id: messageId} = await f.send(a, original.plan, 200, meta);
  const path = `chats/${room}/messages/${messageId}`;
  const source = db.doc(path);
  const rights = async () => (await f.request(b, 'data', {path})).docs[0].data.canReshare;
  assert.equal((await source.get()).get('canReshare'), true);
  assert.equal(await rights(), undefined);
  const locator = {conversationId: room, messageId};
  const mediaForward = {...locator, hideSender: false, hideCaption: true, caption: 'My note', batchId: id()};
  const bytes = await f.get(b, original.plan.id, 0, (await f.post(b, 'grant', original.ref)).ticket);
  const file = open(original.key, bytes);
  const copy = transfer(destination, [c], video, file);
  await prepareUpload(f, b, copy);
  const forward = (code, patch = {}) => f.send(b, copy.plan, code, {mediaForward, ...patch});
  await forward(403);
  assert.deepEqual((await f.post(c, 'pending')).items, []);
  await privacy.set({values: {forwardPrivacy: 'everyone'}});
  assert.equal(await rights(), true);
  await f.request(b, 'nchatMessage', {action: 'send', owner: b.uid, id: destination, clientMessageId: id(),
    forward: locator}, 'POST', {}, 403);
  await source.update({canReshare: false});
  await forward(403);
  await source.update({canReshare: true, hiddenFor: [b.uid]});
  await forward(403);
  await source.update({hiddenFor: [], private: true});
  await forward(403);
  await source.update({private: false});
  for (const patch of [{size: video.size + 1}, {type: 'image', mime: 'image/jpeg'}]) {
    const mismatch = transfer(destination, [c], {...video, ...patch});
    await prepareUpload(f, b, mismatch);
    await f.send(b, mismatch.plan, 403, {mediaForward});
  }
  const {id: forwarded} = await forward(200, {fileName: 'wrong.mp4', text: 'wrong', duration: 88, width: 9, height: 5});
  const row = (await db.doc(`chats/${destination}/messages/${forwarded}`).get()).data();
  assert.equal(row.type, video.type);
  assert.equal(row.fileSize, video.size);
  assert.equal(row.mediaUrl, `https://media.nchat.invalid/v1/${copy.plan.id}`);
  assert.notEqual(row.mediaUrl, (await source.get()).get('mediaUrl'));
  for (const field of ['fileName','duration','width','height']) assert.equal(row[field], meta[field]);
  assert.equal(row.text, '');
  assert.equal(row.forwardCaption, 'My note');
  assert.equal(row.forwardedFrom, a.uid);
  assert.equal(row.forwardedFromName, 'Original author');
  assert.equal(row.senderId, b.uid);
  assert.equal(row.noForward, true);
  assert.equal(row.mediaForward, undefined);
  const received = await f.post(c, 'grant', copy.ref);
  assert.deepEqual(open(copy.key, await f.get(c, copy.plan.id, 0, received.ticket)), original.source);
  await f.post(c, 'grant', original.ref, 403);
  const anonymous = transfer(destination, [c], video, file);
  await prepareUpload(f, b, anonymous);
  const hidden = await f.send(b, anonymous.plan, 200, {mediaForward: {...locator, hideSender: true, hideCaption: false}});
  const second = (await db.doc(`chats/${destination}/messages/${hidden.id}`).get()).data();
  assert.equal(second.hideSender, true);
  assert.equal(second.forwardedFrom, undefined);
  assert.equal(second.text, meta.text);
});

integration('only the online peer may signal or confirm direct media; decline supports authenticated VPS fallback', async t => {
  const f = await fixture(t);
  const [a,b,c] = await Promise.all([user(t), user(t), user(t)]);
  const room = await f.chat([a,b]);
  await Promise.all([a,b,c].map(f.register));
  const upload = transfer(room, [b], {direct: true, size: 55});
  const {plan, ref, receipt} = upload;
  assert.equal((await f.post(a, 'begin', plan)).state, 'direct');
  const offer = (await f.post(b, 'pending')).offers[0];
  assert.equal(offer.id, plan.id);
  const grant = await f.post(b, 'grant', ref);
  assert.equal(grant.ticket, '');
  assert.equal(grant.messageId, offer.messageId);
  await f.get(b, plan.id, 0, 'invalid', 404);
  await f.send(a, plan, 412);
  const signal = {type: 'offer', sdp: 'v=0\r\n'};
  const initial = await f.post(a, 'signal', {...ref, signal});
  assert.deepEqual(await f.post(a, 'signal', {...ref, signal}), initial);
  await f.post(b, 'signal', {...ref, signal}, 403);
  await f.post(c, 'signals', {...ref, after: 0}, 403);
  assert.deepEqual((await f.post(a, 'signals', {...ref, after: 0})).items, []);
  assert.deepEqual((await f.post(b, 'signals', {...ref, after: 0})).items, [{seq: initial.seq, signal}]);
  assert.deepEqual((await f.post(b, 'signals', {...ref, after: initial.seq})).items, []);
  await f.post(b, 'signal', {...ref, signal: {type: 'answer', sdp: 'v=0\r\n'}});
  await f.post(b, 'signal', {...ref, signal: {type: 'ice', candidate: 'candidate:local', sdpMid: '0', sdpMLineIndex: 0}});
  await f.post(b, 'ack', {...ref, receipt: hash('wrong')}, 403);
  await f.post(c, 'ack', receipt(b), 403);
  assert.equal((await f.post(b, 'ack', receipt(b))).state, 'ready');
  assert.equal((await f.post(a, 'status', ref)).delivered, 1);
  assert.equal((await f.post(a, 'fallback', ref)).state, 'ready');
  await f.post(b, 'signals', {...ref, after: 0}, 412);
  const message = await f.send(a, plan);
  assert.equal(message.id, grant.messageId);
  assert.equal((await f.post(a, 'status', ref)).state, 'delivered');
  assert.equal(existsSync(f.file(plan.id)), false);
  const second = transfer(room, [b], {direct: true, size: 44});
  await f.post(a, 'begin', second.plan);
  await f.post(b, 'signal', {...second.ref, signal: {type: 'decline'}});
  assert.equal((await f.post(a, 'signals', {...second.ref, after: 0})).items[0].signal.type, 'decline');
  assert.equal((await f.post(a, 'fallback', second.ref)).state, 'uploading');
  await f.post(b, 'ack', second.receipt(b), 412);
  await f.post(b, 'grant', second.ref, 412);
  await publish(f, a, second);
  assert.equal((await f.post(b, 'grant', second.ref)).state, 'published');
});

integration('download tickets do not bypass blocks, privacy, sender rights, hides, deletion or revoked sessions', async t => {
  const f = await fixture(t, {TICKET_SECONDS: 1});
  const [a,b] = await Promise.all([user(t), user(t)]);
  await Promise.all([a,b].map(f.register));
  const room = await f.chat([a,b]);
  const chat = db.doc(`chats/${room}`);
  await chat.update({mutedMembers: [a.uid]});
  await f.post(a, 'recipients', {room}, 403);
  await chat.update({mutedMembers: []});
  const upload = transfer(room, [b], {size: 32});
  const {plan, ref} = upload;
  const sent = await publish(f, a, upload);
  const ticket = (await f.post(b, 'grant', ref)).ticket;
  const block = db.doc(`users/${a.uid}/blocks/${b.uid}`);
  await block.set({createdAt: Timestamp.now()});
  await f.get(b, plan.id, 0, ticket, 403);
  await f.post(a, 'recipients', {room}, 403);
  assert.deepEqual((await f.post(b, 'pending')).items, []);
  await block.delete();
  const privacy = db.doc(`users/${b.uid}/nchatSettings/account`);
  await privacy.set({values: {messagePrivacy: 'nobody'}});
  await f.post(b, 'grant', ref, 403);
  await privacy.delete();
  const message = chat.collection('messages').doc(sent.id);
  await message.update({hiddenFor: [b.uid]});
  await f.post(b, 'grant', ref, 403);
  await message.update({hiddenFor: []});
  await chat.update({clearedAt: {[b.uid]: Timestamp.now()}});
  await f.post(b, 'ack', upload.receipt(b), 403);
  await f.post(b, 'resend', ref, 403);
  await chat.update({clearedAt: {}});
  await delay(1010);
  assert.equal((await f.get(b, plan.id, 0, ticket, 403)).message, 'media_ticket_expired');
  const renewed = (await f.post(b, 'grant', ref)).ticket;
  assert.deepEqual(await f.get(b, plan.id, 0, renewed), upload.wire);
  await f.request(a, 'nchatMessage', {action: 'delete', id: room, owner: a.uid, ids: [sent.id]});
  await f.get(b, plan.id, 0, renewed, 403);
  await f.send(a, plan, 403);
  await db.doc(`nchat_security/${b.uid}`).set({through: Math.ceil(Date.now() / 1000)});
  await f.get(b, plan.id, 0, renewed, 401);
  const roster = await f.post(a, 'recipients', {room});
  assert.equal(roster.missing, 1);
  assert.deepEqual(roster.devices, []);
});

integration('a rejoin cannot restore snapshot access; the worker prunes revoked devices after other ACKs', async t => {
  const f = await fixture(t);
  const [a,b,c] = await Promise.all([user(t), user(t), user(t)]);
  await Promise.all([a,b,c].map(f.register));
  const room = await f.chat([a,b,c], 'community', {visibility: 'public', publicSlug: 'reading', name: 'Reading'});
  const upload = transfer(room, [b,c]);
  await publish(f, a, upload);
  const ticket = (await f.post(b, 'grant', upload.ref)).ticket;
  await f.post(c, 'ack', upload.receipt(c));
  await f.request(b, 'nchatSpace', {action: 'leave', id: room, owner: b.uid});
  await f.get(b, upload.plan.id, 0, ticket, 403);
  await f.request(b, 'nchatSpace', {action: 'join', id: room, owner: b.uid});
  await f.get(b, upload.plan.id, 0, ticket, 403);
  await f.post(b, 'resend', upload.ref, 403);
  await f.stop();
  await f.start();
  const status = await f.post(a, 'status', upload.ref);
  assert.equal(status.state, 'delivered');
  assert.equal(status.total, 1);
  assert.equal(existsSync(f.file(upload.plan.id)), false);
});

integration('ciphertext corruption is detected on complete and GET; partial uploads and cancelled files cannot leak', async t => {
  const f = await fixture(t);
  const [a,b] = await Promise.all([user(t), user(t)]);
  await Promise.all([a,b].map(f.register));
  const room = await f.chat([a,b]);
  const upload = transfer(room, [b], {size: 33});
  await f.post(a, 'begin', upload.plan);
  await f.put(a, upload.plan.id, 0, randomBytes(upload.wire.length));
  assert.equal((await f.post(a, 'complete', upload.ref, 412)).message, 'media_integrity');
  assert.equal((await f.post(a, 'status', upload.ref)).next, 0);
  await publish(f, a, upload);
  const ticket = (await f.post(b, 'grant', upload.ref)).ticket;
  writeFileSync(f.file(upload.plan.id), randomBytes(upload.wire.length));
  assert.equal((await f.get(b, upload.plan.id, 0, ticket, 412)).message, 'media_integrity');
  await f.post(a, 'cancel', upload.ref, 412);
  const partial = transfer(room, [b]);
  await f.post(a, 'begin', partial.plan);
  await f.put(a, partial.plan.id, 0, partial.parts[0]);
  await f.post(b, 'cancel', partial.ref, 403);
  await f.post(a, 'cancel', partial.ref);
  assert.equal((await f.post(a, 'cancel', partial.ref)).state, 'cancelled');
  assert.equal(existsSync(f.file(partial.plan.id)), false);
  await f.put(a, partial.plan.id, 1, partial.parts[1], 412);
  assert.equal((await f.post(a, 'begin', partial.plan)).state, 'cancelled');
  await f.post(a, 'begin', {...partial.plan, id: '../../etc'}, 400);
});

integration('disk, account and global reservations survive restarts and are released only on cleanup', async t => {
  const f = await fixture(t, {USER_BYTES: 6000, QUOTA_BYTES: 8000, MAX_BYTES: 6000});
  const [a,b] = await Promise.all([user(t), user(t)]);
  await Promise.all([a,b].map(f.register));
  const room = await f.chat([a,b]);
  await f.post(a, 'begin', transfer(room,[b],{size:6001}).plan, 400);
  const one = transfer(room,[b],{size:4400});
  const two = transfer(room,[a],{size:4400});
  await f.post(a, 'begin', one.plan);
  await f.put(a, one.plan.id, 0, one.parts[0]);
  await f.stop();
  await f.start();
  await f.post(a, 'begin', transfer(room,[b],{size:1700}).plan, 429);
  await f.post(b, 'begin', two.plan, 429);
  await f.post(a, 'cancel', one.ref);
  await f.post(b, 'begin', two.plan);
  await f.stop();
  process.env.NOVA_MEDIA_RESERVE_BYTES = String(Number.MAX_SAFE_INTEGER);
  await f.start();
  assert.equal((await f.post(a, 'begin', transfer(room,[b],{size:32}).plan, 429)).message, 'media_disk_pressure');
});

integration('expired and abandoned transfers are collected on restart; crash after publication remains idempotent', async t => {
  const f = await fixture(t);
  const [a,b] = await Promise.all([user(t), user(t)]);
  await Promise.all([a,b].map(f.register));
  const room = await f.chat([a,b]);
  const abandoned = transfer(room,[b]);
  const expired = transfer(room,[b]);
  const ready = transfer(room,[b]);
  await f.post(a, 'begin', abandoned.plan);
  await f.put(a, abandoned.plan.id, 0, abandoned.parts[0]);
  await publish(f, a, expired);
  const sent = await publish(f, a, ready);
  await f.stop();
  const sql = f.sql();
  try {
    sql.prepare('UPDATE transfers SET deadline=? WHERE id IN (?,?)').run(Date.now()-1, expired.plan.id, abandoned.plan.id);
    sql.prepare("UPDATE transfers SET state='ready',publishing=1,published=0 WHERE id=?").run(ready.plan.id);
  } finally { sql.close(); }
  await f.start();
  assert.equal((await f.post(a, 'status', abandoned.ref)).state, 'expired');
  assert.equal((await f.post(b, 'grant', expired.ref, 404)).message, 'media_expired');
  assert.equal(existsSync(f.file(abandoned.plan.id)), false);
  assert.equal(existsSync(f.file(expired.plan.id)), false);
  assert.equal((await f.post(a, 'begin', expired.plan)).state, 'expired');
  await f.post(b, 'begin', abandoned.plan, 403);
  await f.post(a, 'begin', {...abandoned.plan, digest: hash('different')}, 409);
  const extra = device(b);
  await f.register(extra);
  await f.post(a, 'begin', abandoned.plan, 412);
  const chat = db.doc(`chats/${room}`);
  await chat.update({mutedMembers: [a.uid]});
  await f.post(a, 'begin', abandoned.plan, 403);
  await chat.update({mutedMembers: []});
  await f.stop();
  const reset = f.sql();
  try { reset.prepare('DELETE FROM devices WHERE device=?').run(extra.device); }
  finally { reset.close(); }
  await f.start();
  assert.deepEqual(await f.post(a, 'begin', abandoned.plan), {state: 'uploading', next: 0});
  await publish(f, a, abandoned);
  assert.deepEqual(readFileSync(f.file(abandoned.plan.id)), abandoned.wire);
  assert.equal((await f.post(a, 'status', ready.ref)).messageId, sent.id);
  assert.equal((await f.send(a, ready.plan)).id, sent.id);
  assert.equal((await f.post(b, 'grant', ready.ref)).state, 'published');
  await f.post(b, 'resend', expired.ref);
  assert.equal((await f.post(a, 'pending')).resends[0].id, expired.plan.id);
});

integration('albums and ordinary links preserve metadata without accepting forged locators or a conflicting operation', async t => {
  const f = await fixture(t);
  const [a,b] = await Promise.all([user(t),user(t)]);
  await Promise.all([a,b].map(f.register));
  const room = await f.chat([a,b], 'channel');
  const photo = transfer(room, [b], {size: 513, type: 'image', mediaQuality: 'hd', mime: 'image/jpeg'});
  const {plan, parts, ref} = photo;
  await f.post(a, 'begin', plan);
  await f.put(a, plan.id, 0, parts[0]);
  await f.post(a, 'complete', ref);
  await f.send(a, plan, 400, {albumId: '../bad'});
  await f.send(a, plan, 400, {mediaQuality: 'original'});
  await f.send(a, plan, 400, {mime: 'video/mp4'});
  await f.send(a, plan, 400, {mediaUrl: 'https://MEDIA.NCHAT.INVALID/v1/' + plan.id});
  const albumId = id();
  const {id: messageId} = await f.send(a, plan, 200, {albumId, width: 720, height: 1024});
  const pending = (await f.post(b, 'pending')).items[0];
  assert.equal(pending.albumId, albumId);
  assert.equal(pending.width, 720);
  assert.equal(pending.height, 1024);
  assert.equal(pending.mime, plan.mime);
  assert.equal(pending.mediaQuality, 'hd');
  assert.equal(pending.messageId, messageId);
  await f.post(b, 'recipients', {room}, 403);
  const next = transfer(room, [b], {size: 33});
  await f.post(a, 'begin', next.plan);
  await f.put(a, next.plan.id, 0, next.wire);
  await f.post(a, 'complete', next.ref);
  const legacy = await f.request(a, 'nchatMessage', {id: room, owner: a.uid, action: 'send',
    clientMessageId: next.plan.clientMessageId, message: {type: 'image', text: '', mediaUrl: 'https://example.test/legacy.jpg'}});
  await f.send(a, next.plan, 409);
  const row = (await db.doc(`chats/${room}/messages/${legacy.id}`).get()).data();
  assert.equal(row.mediaUrl, 'https://example.test/legacy.jpg');
  await f.post(b, 'grant', next.ref, 412);
});

integration('per-account bandwidth throttling does not advance offsets or throttle a different sender', async t => {
  const f = await fixture(t, {USER_BANDWIDTH: 1});
  const [a,b] = await Promise.all([user(t),user(t)]);
  await Promise.all([a,b].map(f.register));
  const room = await f.chat([a,b]);
  const first = transfer(room, [b]);
  const second = transfer(room, [a]);
  await f.post(a, 'begin', first.plan);
  await f.post(b, 'begin', second.plan);
  await f.put(a, first.plan.id, 0, first.parts[0]);
  assert.equal((await f.put(a, first.plan.id, 1, first.parts[1], 429)).message, 'media_bandwidth');
  assert.equal((await f.post(a, 'status', first.ref)).next, 1);
  assert.equal((await f.put(b, second.plan.id, 0, second.parts[0])).next, 1);
});
