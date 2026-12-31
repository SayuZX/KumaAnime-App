'use strict';

// USB Pixel. Build with integration_test/bunnyqa.init.gradle and run under
// `firebase emulators:exec --only auth --project demo-nova-nchat`.
const assert = require('node:assert/strict');
const {execFile} = require('node:child_process');
const {randomBytes, randomUUID} = require('node:crypto');
const {once} = require('node:events');
const {mkdtempSync, mkdirSync, rmSync, writeFileSync} = require('node:fs');
const {createServer} = require('node:net');
const {tmpdir} = require('node:os');
const {join, resolve} = require('node:path');
const {createInterface} = require('node:readline');
const {promisify} = require('node:util');
const {setTimeout: delay} = require('node:timers/promises');

const run = promisify(execFile);
const host = '127.0.0.1';
const emulator = process.env.FIREBASE_AUTH_EMULATOR_HOST;
assert.match(emulator, /^127\.0\.0\.1:\d+$/);
assert.equal(process.env.GCLOUD_PROJECT, 'demo-nova-nchat');
const serial = process.env.ANDROID_SERIAL;
assert.match(serial, /^[a-zA-Z0-9]+$/);
const user = '0';
const capture = process.argv.includes('--capture');
const pkg = 'app.kumaanime.bunnyqa';
const apk = resolve(__dirname, '../build/bunny-qa/app/outputs/flutter-apk/app-debug.apk');
const frames = resolve(__dirname, '../build/bunny-qa/frames');
const dir = mkdtempSync(join(tmpdir(), 'nova-bunny-'));
process.env.NOVA_DATABASE = join(dir, 'chat.sqlite');
process.env.NOVA_MEDIA_DIR = join(dir, 'media');
process.env.NOVA_STICKER_ROOT = resolve(__dirname, '../assets/stickers');
process.env.NOVA_NCHAT_OUTBOX = '0';
process.env.FIREBASE_CONFIG = JSON.stringify({projectId: process.env.GCLOUD_PROJECT});
const {gateway} = require('./nchat.cjs');
const {auth, db} = require('../functions/lib/src/core/firebase.js');
const {registeredStickers} = require('../functions/lib/src/nchat/greetings.js');
const bunny = registeredStickers.filter(row => row.packId === 'bunny' && row.version === 1).map(row => row.stickerId);
assert.equal(new Set(bunny).size, 4);
const {server, stopLive} = gateway({mode: 'active'});
const bridge = createServer();
const reverses = [];
const users = [];
const live = new Set();
let uploads = 0;
const downloads = new Map();
// Express strips the mounted prefix from req.url during dispatch.
server.prependListener('request', req => {
  if (req.method === 'PUT' && req.url.startsWith('/v2/media/')) uploads++;
  if (process.env.BUNNY_TRACE === '1') console.info('QA request', req.method, req.url.split('?')[0]);
  if (req.method === 'GET' && req.url.startsWith('/v2/stickers/art/')) {
    const name = req.url.split('/').pop();
    downloads.set(name, (downloads.get(name) || 0) + 1);
    console.log('Android: original WebP', name);
  }
});
server.on('upgrade', (_req, socket) => {
  live.add(socket);
  socket.once('close', () => live.delete(socket));
});
let installed = false;
let socket;
const interrupted = new AbortController();
for (const signal of ['SIGINT', 'SIGTERM']) {
  process.once(signal, () => {
    process.exitCode = 1;
    interrupted.abort();
    socket?.destroy();
  });
}

async function adb(...args) {
  return (await run('adb', ['-s', serial, ...args], {timeout: args[0] === 'install' ? 240000 : 60000})).stdout.trim();
}

async function install() {
  const {stdout} = await run('aapt', ['dump', 'badging', apk], {maxBuffer: 8 * 1024 * 1024});
  assert.equal(/^package: name='([^']+)'/m.exec(stdout)?.[1], pkg, 'Wrong APK; refusing install');
  assert.match(stdout, /^application-debuggable/m);
  assert.equal((await run('adb', ['-d', 'get-serialno'])).stdout.trim(), serial, 'Select one USB device');
  assert.equal(await adb('shell', 'getprop', 'ro.product.model'), 'Pixel 8 Pro');
  assert.equal(await adb('shell', 'am', 'get-current-user'), user);
  const packages = (await adb('shell', 'pm', 'list', 'packages', '--user', user, 'app.kumaanime')).split(/\s+/);
  assert.ok(packages.includes('package:app.kumaanime'), 'Expected original app, which will not be touched');
  assert.ok(!packages.includes(`package:${pkg}`), 'Refusing to replace an existing QA install');
  interrupted.signal.throwIfAborted();
  assert.match(await adb('install', '-R', '-t', '--user', user, apk), /Success/);
  installed = true;
}

async function account(nickname) {
  const email = `bunny-${randomUUID()}@example.test`;
  const password = randomUUID();
  const {uid} = await auth.createUser({email, password, emailVerified: true});
  users.push(uid);
  await db.doc(`users/${uid}`).create({uid, nickname, displayName: nickname, role: 'member', anonymous: false, chatPolicyVersion: 2});
  return {uid, email, password, nickname};
}

async function signInPeer(peer) {
  const response = await fetch(`http://${emulator}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo`, {
    method: 'POST', headers: {'Content-Type': 'application/json'}, redirect: 'error',
    body: JSON.stringify({email: peer.email, password: peer.password, returnSecureToken: true}),
  });
  assert.equal(response.status, 200);
  const {localId, idToken} = await response.json();
  assert.equal(localId, peer.uid);
  const proof = randomBytes(32).toString('base64url') + '=';
  async function call(route, data) {
    const reply = await fetch(`http://${host}:${server.address().port}/v2/${route}`, {
      method: 'POST', redirect: 'error', signal: AbortSignal.timeout(10000),
      headers: {'Content-Type': 'application/json', Authorization: `Bearer ${idToken}`, 'X-Nova-Session': proof},
      body: JSON.stringify(route === 'data' ? data : {owner: peer.uid, ...data}),
    });
    const body = await reply.json();
    assert.equal(reply.status, 200, `${route}: ${body.error?.code} ${body.error?.message}`);
    return body.result;
  }
  await call('nchatSecurity', {action: 'register', platform: process.platform, model: 'QA peer', os: process.platform, version: process.version});
  return call;
}

async function connect() {
  bridge.listen(0, host);
  await once(bridge, 'listening');
  for (const [local, remote] of [[38763, bridge.address().port], [38766, server.address().port], [39199, Number(emulator.split(':')[1])]]) {
    await adb('reverse', '--no-rebind', `tcp:${local}`, `tcp:${remote}`);
    reverses.push(local);
  }
  return launch();
}

async function launch() {
  assert.equal(await adb('shell', 'am', 'get-current-user'), user);
  const [[client]] = await Promise.all([
    once(bridge, 'connection', {signal: AbortSignal.any([interrupted.signal, AbortSignal.timeout(60000)])}),
    adb('shell', 'am', 'start', '-W', '--user', user, '-n', `${pkg}/app.kumaanime.MainActivity`).then(result => {
      assert.match(result, /Status: ok/);
      console.log('Isolated Android QA activity started');
    }),
  ]);
  socket = client;
  socket.on('error', () => socket.destroy());
  socket.setTimeout(60000, () => socket.destroy());
  const lines = createInterface({input: socket})[Symbol.asyncIterator]();
  return async (stage, scenario) => {
    const {value, done} = await lines.next();
    assert.ok(!done, `Device disconnected or timed out before ${stage}`);
    const event = JSON.parse(value);
    if (event.failed) {
      console.error(`Live sockets: ${live.size}, stage: ${stage}`);
      if (stage === 'empty') {
        const rooms = await db.collection('chats').get();
        for (const doc of rooms.docs) console.error(doc.get('kind'), 'history count:', (await doc.ref.collection('messages').get()).size);
      }
      throw new Error(`${stage}: ${event.failed}\n${event.at.join('\n')}`);
    }
    assert.equal(event.stage, stage);
    console.log(`Android: ${stage}`);
    if (capture && ['empty', 'queued', 'received'].includes(stage)) {
      const frame = Buffer.from(event.pixels, 'base64');
      assert.equal(frame.subarray(1, 4).toString(), 'PNG');
      mkdirSync(frames, {recursive: true});
      writeFileSync(join(frames, `${scenario}-${stage}.png`), frame);
    }
    return event;
  };
}

const send = (data = {}) => socket.write(`${JSON.stringify(data)}\n`);

async function main() {
  server.listen(0, host);
  await once(server, 'listening');
  const phone = await account('Alya');
  const peer = await account('Nara');
  const call = await signInPeer(peer);
  const {id: group, privateToken} = await call('nchatSpace', {
    action: 'create', kind: 'group', name: 'Bunny Club', visibility: 'invite',
  });
  const direct = [phone.uid, peer.uid].sort().join('_');
  await install();
  interrupted.signal.throwIfAborted();
  const receive = await connect();
  await receive('start');
  send({...phone, peer: peer.uid, nickname: peer.nickname, group, invite: privateToken, capture});
  const observed = new Set();
  let directSticker;
  const history = async room => (await call('data', {
    path: `chats/${room}/messages`, order: [['createdAt', 'desc']], limit: 30,
  })).docs;
  for (const [room, scenario] of [[group, 'online'], [direct, 'offline']]) {
    const empty = await receive('empty', scenario);
    assert.equal(empty.room, room);
    assert.ok(bunny.includes(empty.sticker));
    if (room === direct) directSticker = empty.sticker;
    else if (empty.hd) assert.equal(downloads.get(`${empty.sticker}.webp`), 1);
    observed.add(empty.sticker);
    assert.deepEqual(await history(room), []);
    assert.ok(live.size, 'Missing device subscription');
    if (room === direct) {
      // Disconnect just the device's NChat session; leave Pixel radios, VPN,
      // Firebase, the peer and the QA command channel untouched.
      for (const stream of live) stream.destroy();
    } else {
      // Enforce a real posting restriction on the first online attempt.
      await db.doc(`chats/${room}`).update({slowModeSeconds: 120});
      await db.doc(`chats/${room}/postingTimes/${phone.uid}`).set({at: Date.now()});
    }
    send();
    const {operation} = await receive(room === direct ? 'queued' : 'failed', scenario);
    assert.ok(operation);
    assert.deepEqual(await history(room), []);
    if (room === group) await db.doc(`chats/${room}`).update({slowModeSeconds: 0});
    send();
    const sent = await receive('sent');
    const rows = await history(room);
    assert.equal(rows.length, 1, 'Rapid taps or a retry produced duplicates');
    const [{path, data}] = rows;
    assert.equal(path, `chats/${room}/messages/${sent.id}`);
    assert.equal(data.senderId, phone.uid);
    assert.equal(data.type, 'sticker');
    assert.equal(data.text, '');
    assert.equal(data.mediaUrl, empty.sticker);
    assert.equal(data.stickerId, empty.sticker);
    assert.equal(data.packId, 'bunny');
    assert.deepEqual([data.assetVersion, data.width, data.height, data.format, data.animated], [1, 256, 256, 'webp', true]);
    assert.equal(data.clientMessageId, operation);
    for (const receipt of ['lastDelivered', 'lastRead']) {
      const read = receipt === 'lastRead';
      await call('data', {writes: [{op: 'update', path: `chats/${room}`, data: {
        [`${receipt}.${peer.uid}`]: data.createdAt,
        ...(read && {[`unread.${peer.uid}`]: 0}),
      }}]});
      send();
      assert.equal((await receive(read ? 'read' : 'delivered')).id, sent.id);
    }
    const remaining = bunny.filter(id => !observed.has(id));
    const replies = room === group ? remaining.slice(0, 1) : remaining;
    assert.ok(replies.length);
    send({replies});
    const ids = new Set([sent.id]);
    for (const sticker of replies) {
      assert.equal((await receive('reply')).sticker, sticker);
      const {id} = await call('nchatMessage', {
        action: 'send', id: room, clientMessageId: randomUUID(),
        message: {type: 'sticker', text: '', mediaUrl: sticker},
      });
      ids.add(id);
      send({id});
    }
    await receive('received', scenario);
    if (room === group && empty.hd) {
      assert.equal(downloads.get(`${empty.sticker}.webp`), 1, 'The outbox or ACK downloaded the same asset again');
    }
    for (const id of replies) observed.add(id);
    // Check the phone's read receipt through the peer's public view, not an admin read.
    const until = Date.now() + 10000;
    for (;;) {
      const view = (await call('data', {path: `chats/${room}`})).docs[0].data;
      const cursor = view.lastRead?.[phone.uid]?.$time;
      const last = view.lastMessageAt.$time;
      if (cursor && cursor[0] === last[0] && Math.floor(cursor[1] / 1000) === Math.floor(last[1] / 1000)) break;
      assert.ok(Date.now() < until, 'Phone did not mark the last incoming sticker read');
      await delay(100);
    }
    const final = await history(room);
    assert.equal(final.length, 1 + replies.length);
    assert.deepEqual(new Set(final.map(row => row.path.split('/').at(-1))), ids);
    console.log(`${scenario}: ${empty.sticker} once; ${room === group ? 'failed → manual retry' : 'queued → reconnect'} → sent → delivered → read; animated replies: ${replies.join(', ')}`);
    send();
  }
  await receive('done');
  assert.deepEqual(observed, new Set(bunny));
  await endSession();

  // Reinstall only this run's temporary APK. The peer cannot use the first
  // account's Hive history, image cache or memory to resolve a sticker.
  await uninstall();
  await install();
  const second = await launch();
  await second('start');
  send({...peer, peer: phone.uid, nickname: phone.nickname, group, restore: direct, sticker: directSticker});
  await second('restored');
  assert.equal(uploads, 0, 'Sending a registered sticker uploaded media');
  console.log('Fresh recipient install: animated direct history; no media uploads');
  await endSession();
}

async function endSession() {
  const closed = once(socket, 'close', {signal: AbortSignal.timeout(10000)});
  socket.end('{}\n');
  await closed;
}

async function uninstall() {
  assert.match(await adb('uninstall', '--user', user, pkg), /Success/);
  installed = false;
}

async function cleanup() {
  socket?.destroy();
  if (bridge.listening) bridge.close();
  stopLive();
  server.closeAllConnections();
  for (const stream of live) stream.destroy();
  const jobs = [new Promise(resolve => server.close(resolve)), db.terminate(), ...users.map(uid => auth.deleteUser(uid)),
    ...reverses.map(port => adb('reverse', '--remove', `tcp:${port}`))];
  if (installed) jobs.push(uninstall());
  const results = await Promise.allSettled(jobs);
  rmSync(dir, {recursive: true, force: true});
  for (const result of results) if (result.status === 'rejected') throw result.reason;
}

function failed(error) {
  console.error(error);
  process.exitCode = 1;
}
main().catch(failed).finally(cleanup).catch(failed);
