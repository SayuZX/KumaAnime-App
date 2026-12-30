'use strict';
const {once} = require('node:events');
const {createServer} = require('node:net');
const {createInterface} = require('node:readline');
const {execFileSync} = require('node:child_process');
const {randomUUID} = require('node:crypto');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const assert = require('node:assert/strict');
const host = process.env.FIREBASE_AUTH_EMULATOR_HOST;
assert.match(host || '', /^127\.0\.0\.1:\d+$/);
assert.equal(process.env.GCLOUD_PROJECT, 'demo-nova-nchat');
const dir = mkdtempSync(join(tmpdir(), 'nchat-mobile-'));
process.env.NOVA_DATABASE = join(dir, 'mobile.sqlite');
const {gateway} = require('./nchat.cjs');
const {db, auth} = require('../functions/lib/src/core/firebase.js');
const {server, stopLive} = gateway({mode: 'active'});
const peers = [],
  accounts = [];
const now = {$op: 'now'};
const devices = process.argv.slice(2);
const adb = (serial, ...args) => execFileSync('adb', ['-s', serial, ...args], {encoding: 'utf8', timeout: 16000});
const bridges = new Map();
const deadline = AbortSignal.timeout(300000);
const login = async (index) => {
  const r = await fetch(`http://${host}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo`, {
    method: 'POST',
    headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({email: `${randomUUID()}@example.test`, password: randomUUID(), returnSecureToken: true}),
  });
  const {idToken, localId: uid} = await r.json();
  assert.ok(uid);
  await db.doc(`users/${uid}`).set({uid, role: 'member', anonymous: false});
  accounts[index] = uid;
  return async (payload) => {
    const response = await fetch(`http://127.0.0.1:${server.address().port}/v2/data`, {
      method: 'POST',
      headers: {'Content-Type': 'application/json', Authorization: `Bearer ${idToken}`},
      body: JSON.stringify(payload),
    });
    const {result, error} = await response.json();
    assert.equal(response.status, 200, error?.message);
    return result;
  };
};
async function attach(serial, index) {
  assert.match(serial, /^emulator-\d+$/);
  const owner = adb(serial, 'shell', 'am', 'get-current-user').trim();
  assert.match(owner, /^[1-9]\d*$/);
  assert.ok(adb(serial, 'shell', 'pm', 'list', 'users').includes('UserInfo{' + owner + ':nova-local-qa:'));
  // Each reverse port binds the peer to its QA profile, independent of launch order.
  const bridge = createServer();
  bridges.set(serial, bridge);
  bridge.listen(0, '127.0.0.1');
  await once(bridge, 'listening');
  adb(serial, 'reverse', 'tcp:38763', `tcp:${bridge.address().port}`);
  adb(serial, 'shell', 'am', 'start', '--user', owner, '-S', '-n', 'app.kumaanime/.MainActivity');
  const [socket] = await once(bridge, 'connection', {signal: deadline});
  bridge.close();
  deadline.addEventListener('abort', () => socket.destroy(), {once:true});
  const input = createInterface({input: socket});
  socket.once('close', () => input.close());
  socket.on('error', error => {
    console.error(`${serial} bridge: ${error.code}`);
    input.close();
  });
  const lines = input[Symbol.asyncIterator]();
  const client = {
    serial, owner,
    send(data) {
      assert.ok(socket.writable && !socket.readableEnded, `${serial} disconnected before ${data.action}`);
      socket.write(JSON.stringify(data) + '\n');
    },
    close() {
      if (socket.writable && !socket.readableEnded) socket.end('{"action":"quit"}\n');
      else socket.destroy();
    },
    post: await login(index),
    async next() {
      // An idle peer is not late while the other device is being tested.
      const timer = setTimeout(() => socket.destroy(), 88000);
      const line = await lines.next().finally(() => clearTimeout(timer));
      assert.ok(!line.done, `${serial} disconnected while awaiting response`);
      const data = JSON.parse(line.value);
      if (data.event === 'failed') throw Error(JSON.stringify(data));
      return data;
    },
  };
  peers[index] = client;
  assert.equal((await client.next()).event, 'ready');
  console.log('peer ready', serial);
}
async function call(video) {
  const [a, b] = accounts;
  const id = randomUUID(),
    room = [a, b].sort().join('_');
  const path = `calls/${id}`;
  if (!video) await db.doc(`chats/${room}`).create({participants: [a, b], kind: 'direct'});
  const write = (index, data, op = 'update', doc = path) => peers[index].post({writes: [{op, path: doc, data}]});
  const get = async (index, doc = path) => (await peers[index].post({path: doc})).docs[0].data;
  async function relay(index, ice) {
    const ref = `${path}/${index === 0 ? 'caller' : 'callee'}Candidates/${randomUUID()}`;
    await write(index, ice, 'set', ref);
    peers[1 - index].send({action: 'candidate', data: await get(1 - index, ref)});
  }
  const pending = [];
  const candidates = [0, 0];
  peers[0].send({action: 'start', caller: true, id, video});
  let offered = false;
  const read = async (index, target) => {
    const peer = peers[index];
    while (true) {
      const data = await peer.next();
      if (data.event === target) return data;
      if (data.event === 'candidate') {
        candidates[index]++;
        if (target === 'ended') continue;
        if (offered) await relay(index, data.data);
        else pending.push(data.data);
      } else if (data.event === 'video') peer.video = true;
      else if (data.event === 'connected') peer.connected = true;
      else throw Error(`unexpected event ${data.event}`);
    }
  };
  for (const p of peers) {
    p.connected = false;
    p.video = false;
  }
  const offer = await read(0, 'offer');
  await write(
    0,
    {
      callerId: a,
      calleeId: b,
      participants: [a, b],
      chatId: room,
      type: video ? 'video' : 'voice',
      status: 'ringing',
      offer: offer.data,
      createdAt: now,
    },
    'set'
  );
  const incoming = await get(1);
  assert.equal(incoming.status, 'ringing');
  await write(1, {calleeSeen: now});
  assert.ok((await get(0)).calleeSeen);
  peers[1].send({action: 'start', caller: false, id, video, sdp: incoming.offer.sdp});
  offered = true;
  for (const candidate of pending) await relay(0, candidate);
  const answer = await read(1, 'answer');
  await write(1, {status: 'ongoing', answer: answer.data, answeredAt: now});
  const live = await get(0);
  assert.equal(live.status, 'ongoing');
  peers[0].send({action: 'answer', sdp: live.answer.sdp});
  const link = async (index) => {
    const p = peers[index];
    if (!p.connected) await read(index, 'connected');
    if (video && !p.video) await read(index, 'video');
    p.send({action: 'check', video});
    return read(index, 'checked');
  };
  let limit;
  const details = await Promise.race([
    Promise.all([link(0), link(1)]),
    new Promise((_, reject) => {
      limit = setTimeout(() => reject(new Error('RTC media and camera cycle timed out; local candidate counts: ' + candidates.join('/'))), 86000);
    }),
  ]).finally(() => clearTimeout(limit));
  for (const peer of details) {
    assert.ok(peer.uploaded > 0 && peer.downloaded > 0);
    if (video) assert.ok(peer.remoteWidth > 0);
    assert.equal(peer.route, 'speaker');
  }
  const first = peers[0];
  adb(first.serial, 'shell', 'input', 'keyevent', 'KEYCODE_HOME');
  first.send({action: 'background', video: video && details[0].pip});
  const background = await read(0, 'background');
  assert.equal(background.connected, true);
  assert.equal(background.visible, true);
  if (video && details[0].pip) assert.equal(background.pip, true);
  adb(first.serial, 'shell', 'am', 'start', '--user', first.owner, '-W', '-n', 'app.kumaanime/.MainActivity');
  if (video && details[0].pip) {
    first.send({action: 'restored'});
    assert.equal((await read(0, 'fullscreen')).connected, true);
  }
  await write(0, {status: 'ended', endedAt: now, endedBy: a});
  assert.equal((await get(1)).status, 'ended');
  await Promise.all(
    peers.map(async (p, i) => {
      p.send({action: 'end'});
      assert.equal((await read(i, 'ended')).cleared, true);
    })
  );
  console.log('RTC', video ? 'video' : 'voice', 'connected both; controls and teardown', details);
}
async function run() {
  assert.equal(devices.length, 2);
  assert.notEqual(devices[0], devices[1]);
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  await attach(devices[0], 0);
  const first = peers[0];
  // Record while the activity is foregrounded. Verify the same microphone
  // can then be acquired for both call types before leaving the activity.
  first.send({action: 'record'});
  const note = await first.next();
  console.log('microphone', note);
  assert.equal(note.event, 'recorded');
  assert.ok(note.removed && note.bytes > 0 && note.duration >= 800);
  await attach(devices[1], 1);
  await call(false);
  await call(true);
  for (const state of ['foreground', 'background']) {
    if (state === 'background') adb(first.serial, 'shell', 'input', 'keyevent', 'KEYCODE_HOME');
    first.send({action: 'notify', id: state});
    const result = await first.next();
    console.log('native', state, result);
    assert.equal(result.event, 'notification');
    assert.equal(result.visible, true, `Notification missing in ${state}`);
    assert.equal(result.cleared, true, `Notification not cleared in ${state}`);
  }
  adb(first.serial, 'shell', 'am', 'start', '--user', first.owner, '-W', '-n', 'app.kumaanime/.MainActivity');
}
run()
  .catch((e) => {
    console.error(e);
    process.exitCode = 1;
  })
  .finally(async () => {
    for (const peer of peers) peer.close();
    for (const [serial, bridge] of bridges) {
      if (bridge.listening) bridge.close();
      adb(serial, 'reverse', '--remove', 'tcp:38763');
      const peer = peers.find(p => p.serial === serial);
      if (peer && adb(serial,'shell','am','get-current-user').trim() === peer.owner &&
          adb(serial,'shell','pm','list','users').includes(`UserInfo{${peer.owner}:nova-local-qa:`)) {
        adb(serial, 'shell', 'am', 'force-stop', '--user', peer.owner, 'app.kumaanime');
      }
    }
    stopLive();
    server.close();
    for (const uid of accounts) if (uid) await auth.deleteUser(uid);
    await db.terminate();
    rmSync(dir, {recursive: true});
  });
